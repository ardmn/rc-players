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
