import Foundation
import Testing

/// The native fallback replays the Kotlin player's named-value sequences (written by
/// `RcNamedValueDifferentialTest`) and must match every step, unless a `DifferentialRule` explains it.
@MainActor
@Suite struct NativeControllerDifferentialTests {
  @Test func everyDivergenceFromTheKotlinPlayerIsExplainedByARule() throws {
    let divergences = try DifferentialReplay.divergencesInFixture()

    let unexplained = divergences.filter { $0.rule == nil }.map(\.report)

    #expect(
      unexplained.isEmpty,
      """
      \(unexplained.count) divergences from the Kotlin player no rule explains:

      \(unexplained.prefix(DifferentialReplay.reportedDivergences).joined(separator: "\n\n"))
      """)
  }

  @Test func everyRuleStillExplainsADivergence() throws {
    let divergences = try DifferentialReplay.divergencesInFixture()

    let usedRules = Set(divergences.compactMap(\.rule))

    #expect(Set(DifferentialRule.allCases).subtracting(usedRules).isEmpty)
  }
}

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

  static func divergencesInFixture() throws -> [Divergence] {
    let fixture = try DifferentialFixture.load()
    return try fixture.sequences.flatMap { try replay($0, fixture: fixture) }
  }

  /// One divergence per step where the native fallback answers differently or a variable newly
  /// differs. A variable that already differs carries the earlier divergence on, uncounted.
  private static func replay(_ sequence: DifferentialSequence, fixture: DifferentialFixture)
    throws -> [Divergence]
  {
    let player = try NativeDifferentialPlayer(fixture: fixture)
    var current = DifferentialValues(
      kotlinValues: fixture.initial, swiftValues: try player.observedValues())
    var divergences: [Divergence] = []
    if !current.differing.isEmpty {
      let report = "seed \(sequence.seed): the opened document already differs\n"
      divergences.append(Divergence(report: report + current.describe(fixture), rule: nil))
    }
    var refusals = DifferentialRefusalTracker()
    for (index, step) in sequence.steps.enumerated() {
      let before = current
      let targetVariableIndex = player.targetVariableIndex(of: step.op)
      let swiftAccepted = try player.apply(step.op)
      current = DifferentialValues(
        kotlinValues: before.kotlinValues.applying(step.changes),
        swiftValues: try player.observedValues())
      let previouslyDiffering = Set(before.differing)
      let newlyDiffering = current.differing.filter { !previouslyDiffering.contains($0) }
      let diverged = swiftAccepted != step.accepted || !newlyDiffering.isEmpty
      if diverged {
        let context = DifferentialStepContext(
          step: step, swiftAccepted: swiftAccepted, targetVariableIndex: targetVariableIndex,
          newlyDiffering: newlyDiffering, before: before, after: current,
          targetLastWriteNativeRefusedKotlinStored: targetVariableIndex.map(
            refusals.nativeRefusedKotlinStored) ?? false,
          targetNativeLastAcceptedWrite: targetVariableIndex.flatMap(
            refusals.nativeLastAcceptedWrite),
          fixture: fixture)
        divergences.append(
          Divergence(
            report: context.report(seed: sequence.seed, stepsSoFar: sequence.steps[...index]),
            rule: DifferentialRule.allCases.first { $0.explains(context) }))
      }
      refusals.record(
        step.op, variableIndex: targetVariableIndex, kotlinAccepted: step.accepted,
        swiftAccepted: swiftAccepted)
    }
    return divergences
  }
}

/// Both players' observed variables at one instant, in the fixture's order.
struct DifferentialValues {
  let kotlinValues: [String]
  let swiftValues: [String]

  /// The indices of the variables the two players spell differently.
  var differing: [Int] { kotlinValues.indices.filter { kotlinValues[$0] != swiftValues[$0] } }

  func describe(_ fixture: DifferentialFixture, variableIndices: [Int]? = nil) -> String {
    (variableIndices ?? differing).map {
      "  \(fixture.variables[$0].name): Kotlin \(kotlinValues[$0]), Swift \(swiftValues[$0])"
    }.joined(separator: "\n")
  }
}

extension Array where Element == String {
  /// These values with each change the Kotlin player recorded for a step.
  fileprivate func applying(_ changes: [DifferentialStep.Change]) -> [String] {
    var values = self
    for change in changes { values[change.variableIndex] = change.newValue }
    return values
  }
}

/// Per variable, whether its last host write was stored by Kotlin and refused natively, and the
/// last write the native controller accepted, which its equal-write check compares against.
private struct DifferentialRefusalTracker {
  private var nativeRefusedKotlinStoredIndices: Set<Int> = []
  private var nativeLastAcceptedWriteByIndex: [Int: String] = [:]

  func nativeRefusedKotlinStored(_ variableIndex: Int) -> Bool {
    nativeRefusedKotlinStoredIndices.contains(variableIndex)
  }

  func nativeLastAcceptedWrite(_ variableIndex: Int) -> String? {
    nativeLastAcceptedWriteByIndex[variableIndex]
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
      nativeLastAcceptedWriteByIndex[variableIndex] = op.writtenValueKey
    default:
      break
    }
  }
}
