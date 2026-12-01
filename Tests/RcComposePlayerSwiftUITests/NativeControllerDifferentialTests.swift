import Foundation
import Testing

/// The native fallback replays the Kotlin player's named-value sequences (written by
/// `RcNamedValueDifferentialTest`) and must match every step.
@MainActor
@Suite struct NativeControllerDifferentialTests {
  @Test func theNativeControllerMatchesTheKotlinPlayerOnEveryStep() throws {
    let divergences = try DifferentialReplay.divergencesInFixture()

    #expect(
      divergences.isEmpty,
      """
      \(divergences.count) divergences from the Kotlin player:

      \(divergences.prefix(DifferentialReplay.reportedDivergences).joined(separator: "\n\n"))
      """)
  }
}
