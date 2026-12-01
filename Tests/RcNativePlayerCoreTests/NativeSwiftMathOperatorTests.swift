import Testing

@testable import RcNativePlayerCore

/// `FRACT`, `MIN`, `MAX`, `CLAMP`, `A_MIN` and `A_MAX` as AndroidX's `AnimatedFloatExpression`
/// computes them with Java's `(int)` cast and `Math.min` / `Math.max` (AnimatedFloatExpression.java
/// :903, :907, :987, :1022, :1037, :1163 at androidx 4cd983e9), where Java orders -0 below 0.
struct NativeSwiftMathOperatorTests {
  /// Each `FRACT` operand and `v - (int) v`: AndroidX `AnimatedFloatExpressionTest:385-386`'s 1.2
  /// and -1.2, and a negative fraction with no integer part.
  static let fractResults: [(value: Float, expected: Float)] = [
    (1.2, 1.2 - 1), (-1.2, -1.2 - -1), (-0.25, -0.25),
  ]

  @Test func fractKeepsTheOperandsSign() throws {
    let fract = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.fract)

    for (value, expected) in Self.fractResults {
      let actual = try NativeSwiftFloatExpression.evaluate(
        [value.bitPattern, fract], values: [:], opcode: 0, offset: 0)

      #expect(actual == expected, "fract(\(value))")
    }
  }

  @Test func fractPastInt32SubtractsTheSaturatedInteger() throws {
    let pastInt32: Float = 3e9
    let fract = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.fract)

    let actual = try NativeSwiftFloatExpression.evaluate(
      [pastInt32.bitPattern, fract], values: [:], opcode: 0, offset: 0)

    #expect(actual == pastInt32 - Float(Int32.max))
  }

  @Test func minAndMaxOrderNegativeZeroBelowZero() throws {
    let cases: [(first: Float, second: Float, operation: Int, expected: Float)] = [
      (0, -0.0, NativeSwiftFloatOperator.min, -0.0), (-0.0, 0, NativeSwiftFloatOperator.min, -0.0),
      (0, -0.0, NativeSwiftFloatOperator.max, 0), (-0.0, 0, NativeSwiftFloatOperator.max, 0),
    ]

    for (first, second, operation, expected) in cases {
      let words = [
        first.bitPattern, second.bitPattern, NativeSwiftFloatExpression.operatorWord(operation),
      ]

      let actual = try NativeSwiftFloatExpression.evaluate(
        words, values: [:], opcode: 0, offset: 0)

      #expect(
        actual.bitPattern == expected.bitPattern,
        "operator \(operation) of \(first), \(second): \(actual)")
    }
  }

  @Test func clampOrdersNegativeZeroBelowZero() throws {
    let positiveZeroValue: Float = 0
    let upperBound: Float = 1
    let negativeZeroLowerBound: Float = -0.0
    let clamp = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.clamp)

    let actual = try NativeSwiftFloatExpression.evaluate(
      [
        positiveZeroValue.bitPattern, upperBound.bitPattern, negativeZeroLowerBound.bitPattern,
        clamp,
      ],
      values: [:], opcode: 0, offset: 0)

    #expect(actual.bitPattern == positiveZeroValue.bitPattern, "\(actual)")
  }

  @Test func arrayMaxAndMinFoldNegativeZeroBelowZero() throws {
    let arrayID = NativeSwiftIDRegion.array | 1
    let listWord = UInt32(truncatingIfNeeded: Writer.nanReference(arrayID))
    let cases: [(list: [Float], operation: Int, expected: Float)] = [
      ([-0.0, 0], NativeSwiftFloatOperator.arrayMax, 0),
      ([0, -0.0], NativeSwiftFloatOperator.arrayMin, -0.0),
      ([], NativeSwiftFloatOperator.arrayMax, 0),
      ([3, -1, 2], NativeSwiftFloatOperator.arrayMin, -1),
    ]

    for (list, operation, expected) in cases {
      let words = [listWord, NativeSwiftFloatExpression.operatorWord(operation)]

      let actual = try NativeSwiftFloatExpression.evaluate(
        words, values: [:], arrays: [arrayID: list], opcode: 0, offset: 0)

      #expect(
        actual.bitPattern == expected.bitPattern, "operator \(operation) over \(list): \(actual)")
    }
  }
}
