import Foundation
import Testing

@testable import RcNativePlayerCore

/// Values the Swift core shares with the Kotlin player but keeps its own copy of, since it links no
/// Kotlin: each test reads the Kotlin declaration from source and fails when the two drift, as
/// `NativeSwiftFloatListLimitParityTests` does for the float-list limit.
@Suite struct NativeSwiftSharedValueParityTests {
  private static let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  private static let kotlinTextSizing =
    "rc-player/compose/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/compose/"
    + "RcTextSizing.kt"
  private static let kotlinFontWeight =
    "rc-player/runtime/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/runtime/"
    + "RcFontWeight.kt"
  private static let kotlinLoopBudget =
    "rc-player/runtime/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/runtime/"
    + "RcLoopBudget.kt"
  private static let kotlinFloatAnimation =
    "rc-player/runtime/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/runtime/"
    + "RcFloatAnimation.kt"
  private static let kotlinStateData =
    "rc-player/runtime/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/runtime/"
    + "RcStateData.kt"
  private static let kotlinHostNames =
    "rc-player/protocol/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/protocol/RcHostNames.kt"
  /// A Kotlin number literal: digits, `_` separators and a point, with an optional `f` suffix.
  private static let kotlinNumberLiteral = #"([\d_.]+)f?"#
  /// A Kotlin string literal with no escapes or templates.
  private static let kotlinStringLiteral = #""([^"\\$]*)""#

  /// The literal of the one Kotlin `const val name` declared in the file at `path`, matched by
  /// `literalPattern`, whose first group is returned; nil unless exactly one declaration matches.
  private static func kotlinLiteral(
    _ name: String, in path: String, literalPattern: String
  ) throws -> String? {
    let source = try String(
      contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8)
    let regex = try NSRegularExpression(
      pattern: #"^\s*(?:private |internal |public )?const val "# + name + #"(?:: \w+)? = "#
        + literalPattern + "$",
      options: .anchorsMatchLines)
    let range = NSRange(source.startIndex..., in: source)
    let matches = regex.matches(in: source, range: range)
    guard matches.count == 1, let literal = Range(matches[0].range(at: 1), in: source) else {
      return nil
    }
    return String(source[literal])
  }

  /// The number literal of the Kotlin `const val name` in the file at `path`.
  private static func kotlinConstant(_ name: String, in path: String) throws -> Double? {
    let literal = try kotlinLiteral(name, in: path, literalPattern: kotlinNumberLiteral)
    return literal.flatMap { Double($0.replacingOccurrences(of: "_", with: "")) }
  }

  /// The string literal of the Kotlin `const val name` in the file at `path`.
  private static func kotlinStringConstant(_ name: String, in path: String) throws -> String? {
    try kotlinLiteral(name, in: path, literalPattern: kotlinStringLiteral)
  }

  /// The loop budget, the same number on both players; AndroidX spends it per paint, Kotlin per
  /// drawing pass, and Swift per document: known divergences.
  @Test func theLoopBudgetMatchesTheKotlinPlayer() throws {
    let kotlin = try Self.kotlinConstant("MAX_OP_COUNT", in: Self.kotlinLoopBudget)
    #expect(kotlin == Double(NativeSwiftDocumentDecoder.maxOpCount))
  }

  @Test func theStateDataBoundMatchesTheKotlinPlayer() throws {
    let kotlin = try Self.kotlinConstant("MAX_STATE_DATA", in: Self.kotlinStateData)
    #expect(kotlin == Double(NativeSwiftStateData.maxStateData))
  }

  @Test func theTextSizeBoundsMatchTheKotlinPlayer() throws {
    let unset = try Self.kotlinConstant("RC_DEFAULT_TEXT_SIZE_PX", in: Self.kotlinTextSizing)
    #expect(unset == Double(NativeSwiftTextSnapshot.androidDefaultSize))
    let largest = try Self.kotlinConstant("RC_MAX_TEXT_SIZE_PX", in: Self.kotlinTextSizing)
    #expect(largest == Double(NativeSwiftTextSnapshot.maximumSize))
  }

  @Test func theAutosizeDefaultsMatchTheKotlinPlayer() throws {
    let minimum = try Self.kotlinConstant("RC_AUTOSIZE_DEFAULT_MIN_PX", in: Self.kotlinTextSizing)
    #expect(minimum == Double(NativeSwiftTextAutosize.defaultMinimumFontSize))
    let maximum = try Self.kotlinConstant("RC_AUTOSIZE_DEFAULT_MAX_PX", in: Self.kotlinTextSizing)
    #expect(maximum == Double(NativeSwiftTextAutosize.defaultMaximumFontSize))
  }

  @Test func theNormalWeightMatchesTheKotlinPlayer() throws {
    let kotlin = try Self.kotlinConstant("RC_NORMAL_TEXT_WEIGHT", in: Self.kotlinFontWeight)
    #expect(kotlin == Double(NativeSwiftTextSnapshot.normalWeight))
  }

  @Test func theFontWeightRangeMatchesTheKotlinPlayer() throws {
    let lightest = try Self.kotlinConstant("RC_MIN_FONT_WEIGHT", in: Self.kotlinFontWeight)
    #expect(lightest == Double(NativeSwiftTextSnapshot.weightRange.lowerBound))
    let heaviest = try Self.kotlinConstant("RC_MAX_FONT_WEIGHT", in: Self.kotlinFontWeight)
    #expect(heaviest == Double(NativeSwiftTextSnapshot.weightRange.upperBound))
  }

  @Test func theSpringSubstepCapMatchesTheKotlinPlayer() throws {
    let kotlin = try Self.kotlinConstant("MAX_SPRING_SUBSTEPS", in: Self.kotlinFloatAnimation)
    #expect(kotlin == Double(NativeSwiftFloatAnimationRuntime.maximumSpringSubsteps))
  }

  @Test func theUserDomainMatchesTheKotlinPlayer() throws {
    let kotlin = try Self.kotlinStringConstant("USER_NAMESPACE", in: Self.kotlinHostNames)
    #expect(kotlin == NativeSwiftNamedVariableDomain.user)
  }
}
