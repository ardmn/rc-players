import Testing

@testable import RcNativePlayerCore

/// The expression `ROUND` operator against `Math.round(float)`, case for case with the Kotlin
/// player's `RcRoundingTest`.
struct NativeSwiftRoundingTests {
  /// The Kotlin player's `theExpressionRoundOperatorRoundsAsMathRoundFloat`.
  @Test func theExpressionRoundOperatorRoundsAsMathRoundFloat() throws {
    // Kotlin `MATH_ROUND_RESULTS` (Java SE `Math.round`): ties up, NaN 0, saturation past Int32,
    // two inputs a float `+ 0.5` gets wrong, and AndroidX `AnimatedFloatExpressionTest`'s 4.45, 1.2.
    let mathRoundResults: [(value: Float, expected: Float)] = [
      (0.499_999_97, 0), (8_388_609, 8_388_609), (0.5, 1), (-0.5, 0), (-2.5, -2), (2.5, 3),
      (.nan, 0), (.infinity, Float(Int32.max)), (-.infinity, Float(Int32.min)),
      (3e9, Float(Int32.max)), (-3e9, Float(Int32.min)), (4.45, 4), (1.2, 1),
    ]
    let round = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.round)

    for (value, expected) in mathRoundResults {
      let actual = try NativeSwiftFloatExpression.evaluate(
        [value.bitPattern, round], values: [:], opcode: 0, offset: 0)

      #expect(actual == expected, "\(value)")
    }
  }
}
