import Foundation
import Testing

/// The native fallback replays the Kotlin player's named-value sequences (written by
/// `RcNamedValueDifferentialTest`) and must match every step, unless a `DifferentialRule` explains it.
@MainActor
@Suite struct NativeControllerDifferentialTests {
  @Test func theNativeFallbackMatchesTheKotlinPlayer() throws {
    let fixture = try DifferentialFixture.load()

    let divergences = try fixture.sequences.flatMap { try Self.replay($0, fixture: fixture) }

    let unexplained = divergences.filter { $0.rule == nil }.map(\.report)
    let explainedCounts = Dictionary(grouping: divergences.compactMap(\.rule)) { $0 }
      .mapValues(\.count)
    let unusedRules = DifferentialRule.allCases.filter { explainedCounts[$0] == nil }
    let summary = DifferentialRule.allCases.map { "\($0) ×\(explainedCounts[$0, default: 0])" }
    print("named-value differential: \(fixture.sequences.count) sequences, explained: \(summary)")
    #expect(unusedRules.isEmpty, "rules no divergence needs any more: \(unusedRules)")
    #expect(
      unexplained.isEmpty,
      """
      \(unexplained.count) divergences from the Kotlin player no rule explains \
      (explained: \(summary)):

      \(unexplained.prefix(Self.reportedDivergences).joined(separator: "\n\n"))
      """)
  }

  /// Enough reports to act on; `RC_NAMED_VALUE_DIFFERENTIAL_ALL=1` prints every one.
  private static var reportedDivergences: Int {
    ProcessInfo.processInfo.environment["RC_NAMED_VALUE_DIFFERENTIAL_ALL"] == "1" ? .max : 10
  }

  /// One divergent step: its report, and the rule that explains it, if any.
  private struct Divergence {
    let report: String
    let rule: DifferentialRule?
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
    var refusalTracker = DifferentialRefusalTracker()
    for (index, step) in sequence.steps.enumerated() {
      let before = current
      let target = player.targetVariable(of: step.op)
      let swiftAccepted = try player.apply(step.op)
      current = DifferentialValues(
        kotlinValues: before.kotlinValues.applying(step.changes),
        swiftValues: try player.observedValues())
      let newlyDiffering = current.differing.filter { !before.differing.contains($0) }
      defer {
        refusalTracker.record(
          target: target, kotlinAccepted: step.accepted, swiftAccepted: swiftAccepted)
      }
      guard swiftAccepted != step.accepted || !newlyDiffering.isEmpty else { continue }

      let context = DifferentialStepContext(
        step: step, swiftAccepted: swiftAccepted, targetVariable: target,
        newlyDiffering: newlyDiffering, before: before, after: current,
        targetLastWriteRefusedHere: target.map(refusalTracker.isRefusedHere) ?? false,
        fixture: fixture)
      divergences.append(
        Divergence(
          report: context.report(seed: sequence.seed, stepsSoFar: sequence.steps[...index]),
          rule: DifferentialRule.allCases.first { $0.explains(context) }))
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

  func describe(_ fixture: DifferentialFixture, variables: [Int]? = nil) -> String {
    (variables ?? differing).map {
      "  \(fixture.variables[$0].name): Kotlin \(kotlinValues[$0]), Swift \(swiftValues[$0])"
    }.joined(separator: "\n")
  }
}

extension Array where Element == String {
  /// These values with each change the Kotlin player recorded for a step.
  fileprivate func applying(_ changes: [DifferentialStep.Change]) -> [String] {
    var values = self
    for change in changes { values[change.variable] = change.newValue }
    return values
  }
}

/// The variables whose last host write the Kotlin controller stored and the native one refused,
/// so the two controllers hold different last values for them.
private struct DifferentialRefusalTracker {
  private var refusedHereStoredOnKotlin: Set<Int> = []

  func isRefusedHere(_ variable: Int) -> Bool { refusedHereStoredOnKotlin.contains(variable) }

  mutating func record(target: Int?, kotlinAccepted: Bool?, swiftAccepted: Bool?) {
    guard let target, let swiftAccepted else { return }

    switch (kotlinAccepted, swiftAccepted) {
    case (true, false): refusedHereStoredOnKotlin.insert(target)
    case (_, true): refusedHereStoredOnKotlin.remove(target)
    default: break
    }
  }
}
