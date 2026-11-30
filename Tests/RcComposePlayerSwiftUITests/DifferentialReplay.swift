import Foundation

/// Replays the fixture's sequences and collects every step where the players differ.
@MainActor
enum DifferentialReplay {
  /// Enough reports to act on; `RC_NAMED_VALUE_DIFFERENTIAL_ALL=1` prints every one.
  static var reportedDivergences: Int {
    ProcessInfo.processInfo.environment["RC_NAMED_VALUE_DIFFERENTIAL_ALL"] == "1"
      ? .max : defaultReportedDivergences
  }
  private static let defaultReportedDivergences = 10

  /// One divergent step: its report, and the rule that explains it, if any.
  struct Divergence {
    let report: String
    let rule: DifferentialRule?
  }

  /// The fixture's divergences, replayed once for both tests.
  static func divergencesInFixture() throws -> [Divergence] { try replayedFixture.get() }

  private static let replayedFixture = Result {
    let fixture = try DifferentialFixture.load()
    return try fixture.sequences.flatMap { try replay($0, fixture: fixture) }
  }

  /// One divergence per step where the native fallback answers differently or `variablesDiffering`
  /// finds a variable the step made or left different.
  private static func replay(_ sequence: DifferentialSequence, fixture: DifferentialFixture)
    throws -> [Divergence]
  {
    let player = try NativeDifferentialPlayer(fixture: fixture)
    var current = DifferentialValues(
      kotlinValues: fixture.initialValues, swiftValues: try player.observedValues())
    var divergences: [Divergence] = []
    if !current.differing.isEmpty {
      let report = "sequence \(sequence.sequenceNumber): the opened document already differs\n"
      divergences.append(Divergence(report: report + current.describe(fixture), rule: nil))
    }
    var writes = DifferentialWriteTracker()
    for (index, step) in sequence.steps.enumerated() {
      let before = current
      let target = player.targetVariableIndex(of: step.op)
      let targetWrites = writes.history(of: target)
      let (swiftAccepted, swiftValues) = try apply(step, at: index, of: sequence, to: player)
      current = DifferentialValues(
        kotlinValues: before.kotlinValues(after: step.changes), swiftValues: swiftValues)

      let setsTargetOutright = step.setsTargetOutright(
        clicks: fixture.clicks, kotlinLastStoredWrite: targetWrites.kotlinLastStoredWrite)
      // A host write or clear that does not set its target (refused, equal to Kotlin's last, or a
      // clear of nothing) changes it on neither player.
      let isHostCall = step.op.kind.isHostWrite || step.op.kind == .clear
      let differingByThisStep = variablesDiffering(
        target: target, targetSetOutright: setsTargetOutright,
        targetLeftAlone: isHostCall && !setsTargetOutright, before: before,
        after: current)
      if swiftAccepted != step.kotlinAccepted || !differingByThisStep.isEmpty {
        let context = DifferentialStepContext(
          step: step, swiftAccepted: swiftAccepted, targetVariableIndex: target,
          differingByThisStep: differingByThisStep, before: before, after: current,
          targetWrites: targetWrites, fixture: fixture)
        divergences.append(
          Divergence(
            report: context.report(
              sequenceNumber: sequence.sequenceNumber, stepsSoFar: sequence.steps[...index]),
            rule: DifferentialRule.allCases.first { $0.explains(context) }))
      }
      writes.record(
        step.op, variableIndex: target, kotlinAccepted: step.kotlinAccepted,
        swiftAccepted: swiftAccepted)
    }
    return divergences
  }

  /// The native controller's answer to the step and the values it then shows; any failure names
  /// the sequence and step.
  private static func apply(
    _ step: DifferentialStep, at index: Int, of sequence: DifferentialSequence,
    to player: NativeDifferentialPlayer
  ) throws -> (answer: Bool?, values: [String]) {
    do {
      return (try player.perform(step.op), try player.observedValues())
    } catch {
      let reason = (error as? NativeDifferentialPlayer.ReplayFailure)?.reason ?? "\(error)"
      throw NativeDifferentialPlayer.ReplayFailure(
        reason: "sequence \(sequence.sequenceNumber), step \(index): \(reason)")
    }
  }

  /// The variables that differ after the step and did not before, plus those that still differ
  /// and that the step should have set (`targetSetOutright`) or left alone (`targetLeftAlone`) but
  /// moved. An expression click on its own differing target is not compared: no reference exists.
  private static func variablesDiffering(
    target: Int?, targetSetOutright: Bool, targetLeftAlone: Bool, before: DifferentialValues,
    after: DifferentialValues
  ) -> [Int] {
    let previouslyDiffering = Set(before.differing)
    let newlyDiffering = after.differing.filter { !previouslyDiffering.contains($0) }
    let stillDiffering = after.differing.filter { previouslyDiffering.contains($0) }
    let reportedAgain = stillDiffering.filter { variable in
      let moved = before.moved(variable, to: after)
      let targetDiffersAgain = targetSetOutright || (targetLeftAlone && moved)
      return variable == target ? targetDiffersAgain : moved
    }
    return newlyDiffering + reportedAgain
  }
}

/// Both players' observed variables at one instant, in the fixture's order.
struct DifferentialValues {
  let kotlinValues: [String]
  let swiftValues: [String]

  /// The indices of the variables the two players spell differently.
  let differing: [Int]

  init(kotlinValues: [String], swiftValues: [String]) {
    self.kotlinValues = kotlinValues
    self.swiftValues = swiftValues
    differing = kotlinValues.indices.filter {
      !DifferentialSpelling.same(kotlinValues[$0], swiftValues[$0])
    }
  }

  /// Whether either player shows `variable` differently in `later`.
  func moved(_ variable: Int, to later: DifferentialValues) -> Bool {
    !DifferentialSpelling.same(kotlinValues[variable], later.kotlinValues[variable])
      || !DifferentialSpelling.same(swiftValues[variable], later.swiftValues[variable])
  }

  /// The Kotlin values once each change the Kotlin player recorded for a step is applied.
  func kotlinValues(after changes: [DifferentialStep.Change]) -> [String] {
    var values = kotlinValues
    for change in changes { values[change.variableIndex] = change.newValue }
    return values
  }

  func describe(_ fixture: DifferentialFixture, variableIndices: [Int]? = nil) -> String {
    (variableIndices ?? differing).map {
      "  \(fixture.variables[$0].name): Kotlin \(kotlinValues[$0]), Swift \(swiftValues[$0])"
    }.joined(separator: "\n")
  }
}

/// Per variable, whether Kotlin stored a host write the native controller refused since its last
/// accepted one, and the last write each controller stored, which its equal-write check reads.
private struct DifferentialWriteTracker {
  private var nativeRefusedKotlinStoredIndices: Set<Int> = []
  private var nativeLastAcceptedWriteByIndex: [Int: String] = [:]
  private var kotlinLastStoredWriteByIndex: [Int: String] = [:]

  /// What the tracker knows about `variableIndex`; nothing for a step without a target.
  func history(of variableIndex: Int?) -> DifferentialWriteHistory {
    guard let variableIndex else { return DifferentialWriteHistory() }

    return DifferentialWriteHistory(
      nativeRefusedAKotlinStoredWrite: nativeRefusedKotlinStoredIndices.contains(variableIndex),
      nativeLastAcceptedWrite: nativeLastAcceptedWriteByIndex[variableIndex],
      kotlinLastStoredWrite: kotlinLastStoredWriteByIndex[variableIndex])
  }

  mutating func record(
    _ op: DifferentialOp, variableIndex: Int?, kotlinAccepted: Bool?, swiftAccepted: Bool?
  ) {
    guard let variableIndex, let swiftAccepted else { return }

    if kotlinAccepted == true {
      kotlinLastStoredWriteByIndex[variableIndex] = op.comparableWrittenValue
    }
    switch (kotlinAccepted, swiftAccepted) {
    case (true, false):
      nativeRefusedKotlinStoredIndices.insert(variableIndex)
    case (_, true):
      nativeRefusedKotlinStoredIndices.remove(variableIndex)
      nativeLastAcceptedWriteByIndex[variableIndex] = op.comparableWrittenValue
    default:
      break
    }
  }
}

/// One variable's host writes so far, as a rule reads them.
struct DifferentialWriteHistory {
  /// Whether, since the native controller last accepted a write, Kotlin stored one it refused.
  var nativeRefusedAKotlinStoredWrite = false
  /// The last write the native controller accepted, as `comparableWrittenValue` spells it.
  var nativeLastAcceptedWrite: String?
  /// The last write the Kotlin controller stored, which its equal-write check compares against.
  var kotlinLastStoredWrite: String?
}
