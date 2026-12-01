import Testing

@testable import RcNativePlayerCore

/// `FRACT`, `MIN`, `MAX`, `CLAMP`, `A_MIN` and `A_MAX` as AndroidX's `AnimatedFloatExpression`
/// computes them with Java's `(int)` cast and `Math.min` / `Math.max` (AnimatedFloatExpression.java
/// :892, :896, :976, :1011, :1026, :1152), where Java orders -0 below 0.
struct NativeSwiftJavaMathOperatorTests {
  /// Each `FRACT` operand and `v - (int) v`. 1.2 and -1.2 are AndroidX
  /// `AnimatedFloatExpressionTest.testAdvanceOperators`' cases; 3e9 is past `Int32`, where the
  /// cast saturates.
  static let fractResults: [(value: Float, expected: Float)] = [
    (1.2, 1.2 - 1), (-1.2, -1.2 - -1), (3e9, 3e9 - Float(Int32.max)), (-0.25, -0.25),
  ]

  @Test func fractKeepsTheOperandsSignAsJavasIntCastDoes() throws {
    let fract = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.fract)

    for (value, expected) in Self.fractResults {
      let actual = try NativeSwiftFloatExpression.evaluate(
        [value.bitPattern, fract], values: [:], opcode: 0, offset: 0)

      #expect(actual == expected, "fract(\(value))")
    }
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
