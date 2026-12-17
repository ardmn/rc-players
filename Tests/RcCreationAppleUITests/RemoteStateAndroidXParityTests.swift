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

  /// `Math.min` and `Math.max` on Java floats order -0 below 0, `Math.signum` keeps the zero and
  /// `%` keeps the dividend's sign (AnimatedFloatExpression.java:899, 903, 907, 923); each result
  /// is compared bit for bit, NaN as any NaN.
  @Test(arguments: [
    FloatParity(.minimum, 0.0, -0.0, androidX: -0.0),
    FloatParity(.maximum, 0.0, -0.0, androidX: 0.0),
    FloatParity(.minimum, -0.0, 0.0, androidX: -0.0),
    FloatParity(.maximum, -0.0, 0.0, androidX: 0.0),
    FloatParity(.sign, -0.0, androidX: -0.0),
    FloatParity(.modulo, 7.5, 2, androidX: 1.5),
    FloatParity(.modulo, -7.5, 2, androidX: -1.5),
    FloatParity(.modulo, 7.5, -2, androidX: 1.5),
    FloatParity(.modulo, 5, 0, androidX: .nan),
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

  /// NaN from 0 / 0 passes through `Math.min`, `Math.max` and `Math.signum`, and its integer
  /// view is 0, so no comparison with it holds (AnimatedFloatExpression.java:903, 907, 923).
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

  static let cases: [NumberParity] = [
    // Both digit counts at 0 and 16, the ends of the accepted range (JVM `Endpoints.java`).
    NumberParity(7.5, decimals: 0, integerDigits: 0, zeroPadded: true, androidX: ""),
    NumberParity(
      7.5, decimals: 16, integerDigits: 0, zeroPadded: true, androidX: ".5000000000000000"),
    NumberParity(
      7.5, decimals: 0, integerDigits: 16, zeroPadded: true, androidX: "0000000000000007"),
    NumberParity(
      7.5, decimals: 16, integerDigits: 16, zeroPadded: true,
      androidX: "0000000000000007.5000000000000000"),
    NumberParity(0.0, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(0.0, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(0.0, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.00"),
    NumberParity(0.0, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.0000"),
    NumberParity(0.0, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.000000"),
    NumberParity(1.0, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "1"),
    NumberParity(1.0, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "1.0"),
    NumberParity(1.0, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "1.00"),
    NumberParity(1.0, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "1.0000"),
    NumberParity(1.0, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "1.000000"),
    NumberParity(-1.0, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "-1"),
    NumberParity(-1.0, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "-1.0"),
    NumberParity(-1.0, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "-1.00"),
    NumberParity(-1.0, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "-1.0000"),
    NumberParity(-1.0, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "-1.000000"),
    NumberParity(0.5, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(0.5, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.5"),
    NumberParity(0.5, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.50"),
    NumberParity(0.5, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.5000"),
    NumberParity(0.5, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.500000"),
    NumberParity(2.675, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "2"),
    NumberParity(2.675, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "2.7"),
    NumberParity(2.675, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "2.67"),
    NumberParity(2.675, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "2.6750"),
    NumberParity(2.675, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "2.675000"),
    NumberParity(3.14159, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "3"),
    NumberParity(3.14159, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "3.1"),
    NumberParity(3.14159, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "3.14"),
    NumberParity(3.14159, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "3.1416"),
    NumberParity(3.14159, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "3.141590"),
    NumberParity(-0.004, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "-0"),
    NumberParity(-0.004, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "-0.0"),
    NumberParity(-0.004, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "-0.00"),
    NumberParity(-0.004, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "-0.0040"),
    NumberParity(-0.004, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "-0.004000"),
    NumberParity(1234.5677, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "1234"),
    NumberParity(1234.5677, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "1234.6"),
    NumberParity(1234.5677, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "1234.57"),
    NumberParity(
      1234.5677, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "1234.5677"),
    NumberParity(
      1234.5677, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "1234.567750"),
    NumberParity(5.0e-4, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(5.0e-4, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(5.0e-4, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.00"),
    NumberParity(5.0e-4, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.0E-4"),
    NumberParity(5.0e-4, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.0E-400"),
    NumberParity(99.999, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "99"),
    NumberParity(99.999, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "99.0"),
    NumberParity(99.999, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "99.00"),
    NumberParity(99.999, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "99.9990"),
    NumberParity(99.999, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "99.999001"),
    NumberParity(
      1.23456792e8, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "123456792"),
    NumberParity(
      1.23456792e8, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "123456792.0"),
    NumberParity(
      1.23456792e8, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "123456792.00"),
    NumberParity(
      1.23456792e8, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "123456792.0000"),
    NumberParity(
      1.23456792e8, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "123456792.000000"),
    NumberParity(-42.25, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "-42"),
    NumberParity(-42.25, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "-42.3"),
    NumberParity(-42.25, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "-42.25"),
    NumberParity(-42.25, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "-42.2500"),
    NumberParity(-42.25, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "-42.250000"),
    NumberParity(0.049999997, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(0.049999997, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(0.049999997, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.05"),
    NumberParity(0.049999997, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.0500"),
    NumberParity(
      0.049999997, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.050000"),
    NumberParity(0.95, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(0.95, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(0.95, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.95"),
    NumberParity(0.95, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.9500"),
    NumberParity(0.95, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.950000"),
    NumberParity(9.995, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "9"),
    NumberParity(9.995, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "9.0"),
    NumberParity(9.995, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "9.99"),
    NumberParity(9.995, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "9.9950"),
    NumberParity(9.995, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "9.995000"),
    NumberParity(12345.678, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "12345"),
    NumberParity(12345.678, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "12345.7"),
    NumberParity(12345.678, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "12345.68"),
    NumberParity(
      12345.678, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "12345.6777"),
    NumberParity(
      12345.678, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "12345.677700"),
    NumberParity(1.0e-7, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(1.0e-7, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(1.0e-7, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.00"),
    NumberParity(1.0e-7, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.0000"),
    NumberParity(1.0e-7, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.000000"),
    NumberParity(3.0e9, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "000000000"),
    NumberParity(3.0e9, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "000000000.0"),
    NumberParity(3.0e9, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "000000000.00"),
    NumberParity(
      3.0e9, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "000000000.0000"),
    NumberParity(
      3.0e9, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "000000000.000000"),
    NumberParity(-0.0, decimals: 0, integerDigits: 9, zeroPadded: false, androidX: "0"),
    NumberParity(-0.0, decimals: 1, integerDigits: 9, zeroPadded: false, androidX: "0.0"),
    NumberParity(-0.0, decimals: 2, integerDigits: 9, zeroPadded: false, androidX: "0.00"),
    NumberParity(-0.0, decimals: 4, integerDigits: 9, zeroPadded: false, androidX: "0.0000"),
    NumberParity(-0.0, decimals: 6, integerDigits: 9, zeroPadded: false, androidX: "0.000000"),
    NumberParity(7.0, decimals: 0, integerDigits: 2, zeroPadded: true, androidX: "07"),
    NumberParity(1234.5, decimals: 1, integerDigits: 2, zeroPadded: false, androidX: "34.5"),
    NumberParity(-3.5, decimals: 2, integerDigits: 4, zeroPadded: true, androidX: "-0003.50"),
    NumberParity(0.049999997, decimals: 1, integerDigits: 2, zeroPadded: false, androidX: "0.0"),
  ]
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
    let (left, right) = (RemoteFloat.Node.constant(lhs), RemoteFloat.Node.constant(rhs))
    return switch operation {
    case .absolute, .sign: RemoteFloat(node: .unary(operation, left))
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
