import RcNumerics
import Testing

@testable import RcNativePlayerCore

/// `ROUND` against Java's `Math.round(float)`, case for case with the Kotlin player's
/// `RcRoundingTest`.
struct NativeSwiftRoundingTests {
  /// Kotlin `MATH_ROUND_RESULTS` (Java SE `Math.round`): ties up, NaN 0, saturation past Int32,
  /// two inputs a float `+ 0.5` gets wrong, and AndroidX `AnimatedFloatExpressionTest`'s 4.45, 1.2.
  static let mathRoundResults: [(value: Float, expected: Int32)] = [
    (0.499_999_97, 0), (8_388_609, 8_388_609), (0.5, 1), (-0.5, 0), (-2.5, -2), (2.5, 3),
    (.nan, 0), (.infinity, .max), (-.infinity, .min), (3e9, .max), (-3e9, .min), (4.45, 4),
    (1.2, 1),
  ]

  @Test func roundHalfUpRoundsAsMathRoundFloat() {
    for (value, expected) in Self.mathRoundResults {
      #expect(RcFloatConversion.roundHalfUp(value) == expected, "\(value)")
    }
  }

  @Test func theExpressionRoundOperatorRoundsAsMathRoundFloat() throws {
    let round = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.round)
    // A NaN literal reads as a NaN-boxed id here, so the operator sees only the other values.
    let operands = Self.mathRoundResults.filter { !$0.value.isNaN }

    for (value, expected) in operands {
      let actual = try NativeSwiftFloatExpression.evaluate(
        [value.bitPattern, round], values: [:], opcode: 0, offset: 0)

      #expect(actual == Float(expected), "\(value)")
    }
  }

  @Test func textFromFloatRoundsTheScaledFractionAsMathRoundFloat() {
    // StringUtils.java:91 rounds the scaled fraction with `Math.round(float)`; 0.049999997 scaled
    // to one place is 0.49999997, just below the half.
    let justBelowAHalfAtOnePlace: Float = 0.049_999_997

    let text = NativeSwiftTextFormatter.format(
      justBelowAHalfAtOnePlace, digitsBefore: 2, digitsAfter: 1, flags: 0)

    #expect(text == " 0.0", "'\(text)'")
  }

  @Test func legacyTextFromFloatRoundsTheScaledFractionAsMathRoundFloat() {
    // StringUtils.java:60-116: the rounded fraction 0 leaves no digit, padded with a space.
    let justBelowAHalfAtOnePlace: Float = 0.049_999_997

    let text = NativeSwiftTextFormatter.format(
      justBelowAHalfAtOnePlace, digitsBefore: 2, digitsAfter: 1,
      flags: NativeSwiftTextFormatter.Flag.legacyMode)

    #expect(text == " 0. ", "'\(text)'")
  }
}
