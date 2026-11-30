@_spi(RemoteComposeController) import RcNativePlayerCore

/// How both suites spell an observed value; the Kotlin side's `DifferentialSpelling` must agree.
enum DifferentialSpelling {
  static let none = "-"
  static let nan = "nan"
  static let stringIndexPrefix = "#"
  static let unknownStringPrefix = "?"
  private static let hexRadix = 16

  /// Its bits in hex, `nan` for any NaN.
  static func float(_ float: Float?) -> String {
    guard let float else { return none }

    return float.isNaN ? nan : String(float.bitPattern, radix: hexRadix)
  }

  static func integer(_ integer: Int?, floatView: Float?) -> String {
    "\(integer.map(String.init) ?? none)/\(float(floatView))"
  }

  static func string(index: Int) -> String { "\(stringIndexPrefix)\(index)" }

  /// By code units, as Kotlin's `indexOf` compares: Swift's `==` equates composed and decomposed
  /// forms.
  static func string(_ text: String?, in strings: [String]) -> String {
    guard let text else { return none }

    return strings.firstIndex { NativeSwiftKotlinEquality.sameCodeUnits($0, text) }
      .map(string(index:))
      ?? "\(unknownStringPrefix)\(text)"
  }

  static func color(_ argb: UInt32) -> String { String(argb, radix: hexRadix) }

  static func long(_ long: Int64?) -> String { long.map(String.init) ?? none }

  /// Each float as `float` spells it, comma-separated in brackets.
  static func floatArray(_ floats: [Float]?) -> String {
    floats.map { "[\($0.map { float($0) }.joined(separator: ","))]" } ?? none
  }

  /// Two spellings compared as Kotlin compares strings, by code units: Swift's `==` equates
  /// canonically equivalent text.
  static func same(_ lhs: String, _ rhs: String) -> Bool {
    NativeSwiftKotlinEquality.sameCodeUnits(lhs, rhs)
  }
}
