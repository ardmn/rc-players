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

  /// One divergence per step where the native fallback answers differently, a variable newly
  /// differs, or the step sets its target outright and the players still differ on it.
  private static func replay(_ sequence: DifferentialSequence, fixture: DifferentialFixture)
    throws -> [Divergence]
  {
    let player = try NativeDifferentialPlayer(fixture: fixture)
    var current = DifferentialValues(
      kotlinValues: fixture.initial, swiftValues: try player.observedValues())
    var divergences: [Divergence] = []
    if !current.differing.isEmpty {
      let report = "sequence \(sequence.sequenceNumber): the opened document already differs\n"
      divergences.append(Divergence(report: report + current.describe(fixture), rule: nil))
    }
    var refusals = DifferentialRefusalTracker()
    for (index, step) in sequence.steps.enumerated() {
      let before = current
      let target = player.targetVariableIndex(of: step.op)
      let swiftAccepted = try apply(step, at: index, of: sequence, to: player)
      current = DifferentialValues(
        kotlinValues: before.kotlinValues(after: step.changes),
        swiftValues: try player.observedValues())

      let differingByThisStep = variablesDiffering(
        by: step, target: target, before: before, after: current, clicks: fixture.clicks)
      if swiftAccepted != step.kotlinAccepted || !differingByThisStep.isEmpty {
        let context = DifferentialStepContext(
          step: step, swiftAccepted: swiftAccepted, targetVariableIndex: target,
          differingByThisStep: differingByThisStep, before: before, after: current,
          targetRefusals: refusals.state(of: target), fixture: fixture)
        divergences.append(
          Divergence(
            report: context.report(sequenceNumber: sequence.sequenceNumber, stepsSoFar: sequence.steps[...index]),
            rule: DifferentialRule.allCases.first { $0.explains(context) }))
      }
      refusals.record(
        step.op, variableIndex: target, kotlinAccepted: step.kotlinAccepted,
        swiftAccepted: swiftAccepted)
    }
    return divergences
  }

  /// The native controller's answer to the step, with the sequence number and step on a replay failure.
  private static func apply(
    _ step: DifferentialStep, at index: Int, of sequence: DifferentialSequence,
    to player: NativeDifferentialPlayer
  ) throws -> Bool? {
    do {
      return try player.apply(step.op)
    } catch let failure as NativeDifferentialPlayer.ReplayFailure {
      throw NativeDifferentialPlayer.ReplayFailure(
        reason: "sequence \(sequence.sequenceNumber), step \(index): \(failure.reason)")
    }
  }

  /// The variables that differ after the step and did not before, plus the step's target when the
  /// step set it outright and the players still differ on it.
  private static func variablesDiffering(
    by step: DifferentialStep, target: Int?, before: DifferentialValues,
    after: DifferentialValues, clicks: [Int: DifferentialFixture.Click]
  ) -> [Int] {
    let previouslyDiffering = Set(before.differing)
    var differing = after.differing.filter { !previouslyDiffering.contains($0) }
    if let target, previouslyDiffering.contains(target), after.differing.contains(target),
      step.setsTargetOutright(clicks: clicks)
    {
      differing.append(target)
    }
    return differing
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
    differing = kotlinValues.indices.filter { kotlinValues[$0] != swiftValues[$0] }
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

/// Per variable, whether its last host write was stored by Kotlin and refused natively, and the
/// last write the native controller accepted, which its equal-write check compares against.
private struct DifferentialRefusalTracker {
  private var nativeRefusedKotlinStoredIndices: Set<Int> = []
  private var nativeLastAcceptedWriteByIndex: [Int: String] = [:]

  /// What the tracker knows about `variableIndex`; nothing for a step without a target.
  func state(of variableIndex: Int?) -> DifferentialRefusalState {
    guard let variableIndex else { return DifferentialRefusalState() }

    return DifferentialRefusalState(
      lastWriteNativeRefusedKotlinStored: nativeRefusedKotlinStoredIndices.contains(variableIndex),
      nativeLastAcceptedWrite: nativeLastAcceptedWriteByIndex[variableIndex])
  }

  mutating func record(
    _ op: DifferentialOp, variableIndex: Int?, kotlinAccepted: Bool?, swiftAccepted: Bool?
  ) {
    guard let variableIndex, let swiftAccepted else { return }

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

/// One variable's refusal history, as a rule reads it.
struct DifferentialRefusalState {
  /// Whether its last host write was stored by the Kotlin controller and refused natively.
  var lastWriteNativeRefusedKotlinStored = false
  /// The last write the native controller accepted, as `comparableWrittenValue` spells it.
  var nativeLastAcceptedWrite: String?
}
