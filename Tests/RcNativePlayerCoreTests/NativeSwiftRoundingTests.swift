import Testing

@testable import RcNativePlayerCore

/// The expression `ROUND` operator against AndroidX's own tests of it, as Kotlin's `RcRoundingTest`
/// checks them.
struct NativeSwiftRoundingTests {
  /// AndroidX's `round` inputs and their `Math.round(float)` results.
  static let androidxRoundCases: [(value: Float, expected: Float)] = [(4.45, 4), (1.2, 1)]

  /// Ported from AndroidX remote-core `AnimatedFloatExpressionTest` (`allOperatorsTest`, line 99,
  /// and `testAdvanceOperators`, line 379): `round(4.45)` is 4 and `1.2 ROUND` is 1.
  @Test func androidxAnimatedFloatExpressionTestRoundCases() throws {
    let round = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.round)
    for (value, expected) in Self.androidxRoundCases {
      let words = [value.bitPattern, round]

      let actual = try NativeSwiftFloatExpression.evaluate(
        words, values: [:], opcode: 0, offset: 0)

      #expect(actual == expected, "\(value)")
    }
  }
}
