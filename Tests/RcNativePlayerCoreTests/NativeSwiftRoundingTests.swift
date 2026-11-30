import Testing

@testable import RcNativePlayerCore

/// The expression `ROUND` operator against AndroidX's own tests of it, as Kotlin's `RcRoundingTest`
/// checks them.
struct NativeSwiftRoundingTests {
  /// AndroidX's `round` inputs and their `Math.round(float)` results.
  static let androidxRoundCases: [(value: Float, expected: Float)] = [(4.45, 4), (1.2, 1)]

  /// Kotlin `RcRoundingTest.MATH_ROUND_RESULTS`: `Math.round(float)` per the Java SE docs. Ties go
  /// up, NaN is 0, past `Int32` saturates; 0.49999997 and 8388609 are where a float `+ 0.5` errs.
  static let mathRoundResults: [(value: Float, expected: Float)] = [
    (0.499_999_97, 0), (8_388_609, 8_388_609), (0.5, 1), (-0.5, 0), (-2.5, -2), (2.5, 3),
    (.nan, 0), (.infinity, Float(Int32.max)), (-.infinity, Float(Int32.min)),
    (3e9, Float(Int32.max)), (-3e9, Float(Int32.min)),
  ]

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

  /// The Kotlin player's `theExpressionRoundOperatorRoundsAsMathRoundFloat`, case for case.
  @Test func theExpressionRoundOperatorRoundsAsMathRoundFloat() throws {
    let round = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.round)
    for (value, expected) in Self.mathRoundResults {
      let actual = try NativeSwiftFloatExpression.evaluate(
        [value.bitPattern, round], values: [:], opcode: 0, offset: 0)

      #expect(actual == expected, "\(value)")
    }
  }
}
