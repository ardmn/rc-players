import Testing

@testable import RcCreation

/// A state's initial value folds as AndroidX computes it. Expected values are AndroidX's output on
/// the JVM: androidx 4cd983e9, StringUtils.java:131-263, IntegerExpressionEvaluator.java:185-250.
@Suite struct RemoteStateAndroidXParityTests {
  @Test(arguments: NumberParity.cases)
  func numberTextMatchesAndroidX(_ row: NumberParity) throws {
    let text = RemoteString(
      RemoteFloat(row.number), decimals: row.decimals, integerDigits: row.integerDigits,
      zeroPadded: row.zeroPadded)

    let folded = try RemoteWriter(displayScale: 1).valueAtLoad(text.node)

    #expect(folded == row.androidX)
  }

  /// `Math.min` and `Math.max` on Java floats order -0 below 0 and `%` keeps the dividend's sign
  /// (AnimatedFloatExpression.java:899, 903, 907, STEP at 1107); each result is compared bit for
  /// bit, NaN as any NaN.
  @Test(arguments: [
    FloatParity(.minimum, 0.0, -0.0, androidX: -0.0),
    FloatParity(.maximum, 0.0, -0.0, androidX: 0.0),
    FloatParity(.minimum, -0.0, 0.0, androidX: -0.0),
    FloatParity(.maximum, -0.0, 0.0, androidX: 0.0),
    FloatParity(.modulo, 7.5, 2, androidX: 1.5),
    FloatParity(.modulo, -7.5, 2, androidX: -1.5),
    FloatParity(.modulo, 7.5, -2, androidX: 1.5),
    FloatParity(.modulo, 5, 0, androidX: .nan),
    FloatParity(.step, 2, 1, androidX: 1),
    FloatParity(.step, 1, 1, androidX: 0),
    FloatParity(.step, 0, 1, androidX: 0),
  ])
  func floatOperationMatchesAndroidX(_ row: FloatParity) throws {
    let folded = try #require(try RemoteWriter(displayScale: 1).valueAtLoad(row.expression.node))

    #expect(folded.isNaN ? row.androidX.isNaN : folded.bitPattern == row.androidX.bitPattern)
  }

  /// AndroidX stores a loaded -0 as 0: its store starts at 0 and writes only an unequal value
  /// (RemoteComposeState.java:294-305), so 1 / a -0 variable is +inf (u6 repro on `CoreDocument`).
  @Test func storedNegativeZeroReadsAsZero() throws {
    let negativeZero = RemoteFloat(RemoteVariable("zero", default: -0.0))
    let sign = RemoteInt(truncating: (1 / negativeZero).clamped(to: -1...1))

    let folded = try RemoteWriter(displayScale: 1).valueAtLoad(sign.node)

    #expect(folded == 1)
  }

  /// NaN from 0 / 0 passes through `Math.min` and `Math.max`, and its integer view is 0. A
  /// comparison is STEP, `x > edge ? 1 : 0` (AnimatedFloatExpression.java:167, evaluated at 1107
  /// at be1fd5a015b8), which is 0 for a NaN.
  @Test(arguments: NaNParity.cases)
  func notANumberMatchesAndroidX(_ row: NaNParity) throws {
    let folded = try RemoteWriter(displayScale: 1).valueAtLoad(
      row.expression(NaNParity.notANumber).node)

    #expect(folded.map(Int.init) == row.androidX)
  }

  @Test(arguments: IntegerParity.cases)
  func integerArithmeticMatchesAndroidX(_ row: IntegerParity) throws {
    let folded = try RemoteWriter(displayScale: 1).valueAtLoad(row.expression.node)

    #expect(folded.map(Int.init) == row.androidX)
  }
}

/// A number, the format a text gives it, and AndroidX's text for it.
struct NumberParity: Sendable, CustomTestStringConvertible {
  let number: Float
  let decimals: Int
  let integerDigits: Int
  let zeroPadded: Bool
  let androidX: String

  init(_ number: Float, decimals: Int, integerDigits: Int, zeroPadded: Bool, androidX: String) {
    (self.number, self.decimals, self.integerDigits) = (number, decimals, integerDigits)
    (self.zeroPadded, self.androidX) = (zeroPadded, androidX)
  }

  var testDescription: String { "\(number), \(decimals) decimals, \(integerDigits) digits" }

  static let cases: [NumberParity] =
    [
      // Both digit counts at 0 and 16, the ends of the accepted range (JVM `Endpoints.java`).
      NumberParity(7.5, decimals: 0, integerDigits: 0, zeroPadded: true, androidX: ""),
      NumberParity(
        7.5, decimals: 16, integerDigits: 0, zeroPadded: true, androidX: ".5000000000000000"),
      NumberParity(
        7.5, decimals: 0, integerDigits: 16, zeroPadded: true, androidX: "0000000000000007"),
      NumberParity(
        7.5, decimals: 16, integerDigits: 16, zeroPadded: true,
        androidX: "0000000000000007.5000000000000000"),
      NumberParity(7.0, decimals: 0, integerDigits: 2, zeroPadded: true, androidX: "07"),
      NumberParity(
        FormatterInput.integerPartCutToTwoDigits, decimals: 1, integerDigits: 2, zeroPadded: false,
        androidX: "34.5"),
      NumberParity(-3.5, decimals: 2, integerDigits: 4, zeroPadded: true, androidX: "-0003.50"),
      NumberParity(
        FormatterInput.justBelowTieAtOneDecimal, decimals: 1, integerDigits: 2, zeroPadded: false,
        androidX: "0.0"),
    ]
    + sweep(0.0, androidX: ["0", "0.0", "0.00", "0.0000", "0.000000"])
    + sweep(1.0, androidX: ["1", "1.0", "1.00", "1.0000", "1.000000"])
    + sweep(-1.0, androidX: ["-1", "-1.0", "-1.00", "-1.0000", "-1.000000"])
    + sweep(0.5, androidX: ["0", "0.5", "0.50", "0.5000", "0.500000"])
    + sweep(
      FormatterInput.belowTieAtTwoDecimals, androidX: ["2", "2.7", "2.67", "2.6750", "2.675000"])
    + sweep(
      FormatterInput.moreDigitsThanShown, androidX: ["3", "3.1", "3.14", "3.1416", "3.141590"])
    + sweep(
      FormatterInput.negativeRoundingToZero,
      androidX: ["-0", "-0.0", "-0.00", "-0.0040", "-0.004000"])
    + sweep(
      FormatterInput.fractionAfterFourDigits,
      androidX: ["1234", "1234.6", "1234.57", "1234.5677", "1234.567750"])
    + sweep(
      FormatterInput.belowOneThousandth, androidX: ["0", "0.0", "0.00", "0.0E-4", "0.0E-400"])
    + sweep(
      FormatterInput.justBelowHundred, androidX: ["99", "99.0", "99.00", "99.9990", "99.999001"])
    + sweep(
      FormatterInput.beyondFloatPrecision,
      androidX: ["123456792", "123456792.0", "123456792.00", "123456792.0000", "123456792.000000"])
    + sweep(
      FormatterInput.negativeTieAtOneDecimal,
      androidX: ["-42", "-42.3", "-42.25", "-42.2500", "-42.250000"])
    + sweep(
      FormatterInput.justBelowTieAtOneDecimal, androidX: ["0", "0.0", "0.05", "0.0500", "0.050000"])
    + sweep(FormatterInput.tieAtOneDecimal, androidX: ["0", "0.0", "0.95", "0.9500", "0.950000"])
    + sweep(FormatterInput.tieAtTwoDecimals, androidX: ["9", "9.0", "9.99", "9.9950", "9.995000"])
    + sweep(
      FormatterInput.fiveDigitIntegerPart,
      androidX: ["12345", "12345.7", "12345.68", "12345.6777", "12345.677700"])
    + sweep(
      FormatterInput.farBelowOneThousandth, androidX: ["0", "0.0", "0.00", "0.0000", "0.000000"])
    + sweep(
      FormatterInput.beyondInt32,
      androidX: ["000000000", "000000000.0", "000000000.00", "000000000.0000", "000000000.000000"])
    + sweep(-0.0, androidX: ["0", "0.0", "0.00", "0.0000", "0.000000"])

  /// The decimals each swept number is formatted with, at ``sweptIntegerDigits``.
  static let sweptDecimals = [0, 1, 2, 4, 6]
  /// Integer digits wide enough for every swept number but ``FormatterInput/beyondInt32``.
  static let sweptIntegerDigits = 9

  /// `number` formatted with each of ``sweptDecimals``, unpadded, and AndroidX's text for each.
  static func sweep(_ number: Float, androidX: [String]) -> [NumberParity] {
    zip(sweptDecimals, androidX).map { decimals, text in
      NumberParity(
        number, decimals: decimals, integerDigits: sweptIntegerDigits, zeroPadded: false,
        androidX: text)
    }
  }

}

/// An integer operation over two host variables, so nothing folds before the writer, and
/// AndroidX's result.
struct IntegerParity: Sendable, CustomTestStringConvertible {
  let operation: RemoteInt.Operator
  let lhs: Int
  let rhs: Int
  let androidX: Int

  init(_ operation: RemoteInt.Operator, _ lhs: Int, _ rhs: Int = 0, androidX: Int) {
    (self.operation, self.lhs, self.rhs, self.androidX) = (operation, lhs, rhs, androidX)
  }

  var testDescription: String { "\(operation) \(lhs) \(rhs)" }

  /// The operation on variables defaulting to `lhs` and `rhs`; a unary one reads `lhs`.
  var expression: RemoteInt {
    let left = RemoteInt(RemoteVariable("lhs", default: lhs))
    let right = RemoteInt(RemoteVariable("rhs", default: rhs))
    return switch operation {
    case .absolute, .sign: RemoteInt(node: .unary(operation, left.node))
    default: RemoteInt(node: .binary(operation, left.node, right.node))
    }
  }

  /// A shift of -1 that keeps the low 4 bits (32 - 4).
  private static let leavesFourBits = 28
  /// Java masks a shift count to 5 bits, so 33 shifts by 1; 16 >>> 1 is 8.
  private static let countOneAboveWidth = 33
  private static let shiftedBitValue = 16

  static let cases: [IntegerParity] = [
    IntegerParity(.add, Int(Int32.max), 7, androidX: -2_147_483_642),
    IntegerParity(.subtract, Int(Int32.min), 1, androidX: Int(Int32.max)),
    IntegerParity(.multiply, Int(Int32.max), 7, androidX: 2_147_483_641),
    IntegerParity(.divide, Int(Int32.min), -1, androidX: Int(Int32.min)),
    IntegerParity(.divide, Int(Int32.min), 0, androidX: 0),
    IntegerParity(.divide, Int(Int32.min), 3, androidX: -715_827_882),
    IntegerParity(.divide, 7, -3, androidX: -2),
    IntegerParity(.remainder, Int(Int32.min), -1, androidX: 0),
    IntegerParity(.remainder, Int(Int32.min), 0, androidX: 0),
    IntegerParity(.remainder, Int(Int32.min), 3, androidX: -2),
    IntegerParity(.remainder, 7, -3, androidX: 1),
    IntegerParity(.minimum, 7, -3, androidX: -3),
    IntegerParity(.maximum, 7, -3, androidX: 7),
    IntegerParity(.absolute, Int(Int32.min), androidX: Int(Int32.min)),
    IntegerParity(.absolute, -3, androidX: 3),
    IntegerParity(.sign, Int(Int32.min), androidX: -1),
    IntegerParity(.sign, 0, androidX: 0),
    IntegerParity(.sign, 7, androidX: 1),
    // Bit operators, IntegerExpressionEvaluator.java:201-215 at be1fd5a015b8: 0b1100 and 0b1010.
    IntegerParity(.and, 0b1100, 0b1010, androidX: 0b1000),
    IntegerParity(.or, 0b1100, 0b1010, androidX: 0b1110),
    IntegerParity(.xor, 0b1100, 0b1010, androidX: 0b0110),
    IntegerParity(.unsignedShiftRight, -1, leavesFourBits, androidX: 0b1111),
    IntegerParity(.unsignedShiftRight, shiftedBitValue, countOneAboveWidth, androidX: 8),
  ]
}

/// A float operation on literals, and AndroidX's result.
struct FloatParity: Sendable, CustomTestStringConvertible {
  let operation: RemoteFloat.Operator
  let lhs: Float
  let rhs: Float
  let androidX: Float

  init(_ operation: RemoteFloat.Operator, _ lhs: Float, _ rhs: Float = 0, androidX: Float) {
    (self.operation, self.lhs, self.rhs, self.androidX) = (operation, lhs, rhs, androidX)
  }

  var testDescription: String { "\(operation) \(lhs) \(rhs)" }

  /// The operation on literals in the expression, which AndroidX does not store; a unary one
  /// reads `lhs`.
  var expression: RemoteFloat {
    let left = RemoteFloat.Node.constant(BitExactFloat(lhs))
    let right = RemoteFloat.Node.constant(BitExactFloat(rhs))
    return switch operation {
    case .absolute: RemoteFloat(node: .unary(operation, left))
    default: RemoteFloat(node: .binary(operation, left, right))
    }
  }
}

/// An integer over NaN and AndroidX's value for it, from `NaNCompare.java` on the JVM.
struct NaNParity: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let expression: @Sendable (RemoteFloat) -> RemoteInt
  let androidX: Int

  /// 0 / 0 over a variable, so nothing folds it before the state does.
  static let notANumber: RemoteFloat = {
    let zero = RemoteFloat(RemoteVariable("zero", default: 0.0))
    return zero / zero
  }()

  static let cases: [NaNParity] = [
    NaNParity(testDescription: "NaN < 1", expression: { ($0 < 1).int }, androidX: 0),
    NaNParity(testDescription: "NaN > 1", expression: { ($0 > 1).int }, androidX: 0),
    NaNParity(
      testDescription: "min(7, NaN)", expression: { RemoteInt(truncating: .min(7, $0)) },
      androidX: 0),
    NaNParity(
      testDescription: "max(7, NaN)", expression: { RemoteInt(truncating: .max(7, $0)) },
      androidX: 0),
  ]
}

/// Numbers the formatter tests share, each at an edge of how AndroidX's `StringUtils` formats.
enum FormatterInput {
  /// Stored as 2.67499995, so two decimals round down to "2.67".
  static let belowTieAtTwoDecimals: Float = 2.675
  /// More fraction digits than any swept format shows.
  static let moreDigitsThanShown: Float = 3.14159
  /// A negative that rounds to "-0".
  static let negativeRoundingToZero: Float = -0.004
  /// Stored as 1234.5677490234375: a fraction past a float's precision at four integer digits.
  static let fractionAfterFourDigits: Float = 1234.5678
  /// Below 0.001, which AndroidX writes with an exponent ("0.0E-4").
  static let belowOneThousandth: Float = 0.0005
  /// Rounds up to 100 at two decimals or fewer.
  static let justBelowHundred: Float = 99.999
  /// Past a float's 24-bit significand: stored as 123456792.
  static let beyondFloatPrecision: Float = 123_456_789
  /// A negative value exactly at a tie at one decimal.
  static let negativeTieAtOneDecimal: Float = -42.25
  /// The float just below 0.05, a tie at one decimal.
  static let justBelowTieAtOneDecimal: Float = 0.049_999_997
  /// A tie at one decimal as written, stored just below it (0.949999988).
  static let tieAtOneDecimal: Float = 0.95
  /// A tie at two decimals as written, stored just below it (9.99499988).
  static let tieAtTwoDecimals: Float = 9.995
  /// Five integer digits: stored as 12345.677734375.
  static let fiveDigitIntegerPart: Float = 12345.678
  /// Far below 0.001: zero at every swept format.
  static let farBelowOneThousandth: Float = 1.0e-7
  /// Past Int32 and past the nine integer digits swept.
  static let beyondInt32: Float = 3.0e9
  /// An integer part longer than the two digits it is cut to.
  static let integerPartCutToTwoDigits: Float = 1234.5
}
