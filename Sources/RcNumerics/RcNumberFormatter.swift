/// AndroidX's `StringUtils.floatToString`, as `TEXT_FROM_FLOAT` formats a number: padding before
/// and after the point, grouping, separators, rounding and sign options, and the legacy mode.
///
/// A port of the CMP player's `RcTextFormatter`, which a compatibility test holds to AndroidX's own
/// Java utility; the arithmetic is kept in `Float` because the reference's is.
public enum RcNumberFormatter {
  /// `TEXT_FROM_FLOAT`'s flag bits: every one AndroidX defines.
  public enum Flag {
    public static let padAfterSpace = 0
    public static let padAfterNone = 1
    public static let padAfterZero = 3
    public static let padBeforeSpace = 0
    public static let padBeforeNone = 4
    public static let padBeforeZero = 12
    public static let groupingNone = 0
    public static let groupingBy3 = 1 << 4
    public static let groupingBy4 = 2 << 4
    public static let groupingBy32 = 3 << 4
    public static let separatorCommaPeriod = 0
    public static let separatorPeriodComma = 1 << 6
    public static let separatorSpaceComma = 2 << 6
    public static let separatorUnderscorePeriod = 3 << 6
    public static let optionsNegativeParentheses = 1 << 8
    public static let optionsRounding = 2 << 8
    public static let legacyMode = 1 << 10
    public static let fullFormat = 1 << 12

    /// The two-bit fields the values above occupy.
    static let padAfterMask = 3
    static let padBeforeMask = 3 << 2
    static let groupingMask = 3 << 4
    static let separatorMask = 3 << 6
    static let optionsMask = 3 << 8
  }

  public static func format(
    _ input: Float, digitsBefore: Int, digitsAfter: Int, flags: Int
  ) -> String {
    if flags & Flag.fullFormat != 0 { return javaFloatString(input) }
    let post: Character? =
      switch flags & Flag.padAfterMask {
      case Flag.padAfterNone: nil
      case Flag.padAfterZero: "0"
      default: " "
      }
    let pre: Character? =
      switch flags & Flag.padBeforeMask {
      case Flag.padBeforeNone: nil
      case Flag.padBeforeZero: "0"
      default: " "
      }
    if flags & Flag.legacyMode != 0 {
      return legacy(input, before: digitsBefore, after: digitsAfter, pre: pre, post: post)
    }
    return modern(
      input, before: digitsBefore, requestedAfter: digitsAfter, pre: pre, post: post,
      separator: flags & Flag.separatorMask, grouping: flags & Flag.groupingMask,
      options: flags & Flag.optionsMask)
  }

  private static func legacy(
    _ input: Float, before: Int, after: Int, pre: Character?, post: Character?
  ) -> String {
    var value = input
    let negative = value < 0
    if negative { value = -value }
    let integer = pad(String(javaInt(value)), to: before, with: pre)
    if after == 0 { return (negative ? "-" : "") + integer }
    var text = fractionDigits(value, digits: after, keep: after)
    while text.last == "0" { text.removeLast() }
    if let post, text.count < after { text += String(repeating: post, count: after - text.count) }
    return (negative ? "-" : "") + integer + "." + text
  }

  private static func modern(
    _ input: Float, before: Int, requestedAfter: Int, pre: Character?, post: Character?,
    separator: Int, grouping: Int, options: Int
  ) -> String {
    let separators: (group: Character, decimal: Character) =
      switch separator {
      case Flag.separatorPeriodComma: (".", ",")
      case Flag.separatorSpaceComma: (" ", ",")
      case Flag.separatorUnderscorePeriod: ("_", ".")
      default: (",", ".")  // Flag.separatorCommaPeriod
      }
    var value = input
    let negative = value < 0
    if negative { value = -value }
    let raw = characters(
      value, before: before, after: requestedAfter, rounding: options & Flag.optionsRounding != 0)
    let grouped = group(
      String(raw.prefix { $0 != "." }), grouping: grouping, separator: separators.group)
    let integerLength = grouped.count
    let integer = pad(grouped, to: before, with: pre)
    let trimAfter =
      integerLength + requestedAfter > 9 ? max(1, 9 - integerLength) : requestedAfter
    let after = post == nil ? trimAfter : requestedAfter
    let parentheses = options & Flag.optionsNegativeParentheses != 0
    if after == 0 { return sign(integer, negative: negative, parentheses: parentheses) }
    var text = fractionDigits(value, digits: trimAfter, keep: after)
    while text.count > 1, text.last == "0" { text.removeLast() }
    if let post, text.count < after { text += String(repeating: post, count: after - text.count) }
    return sign(
      integer + String(separators.decimal) + text, negative: negative, parentheses: parentheses)
  }

  /// The reference rounds the fraction to `digits` places in Float arithmetic, prints the Float
  /// and keeps up to `keep` characters after its "0.". A negative count repeats nothing, as
  /// Kotlin's `repeat` does; where the reference's `substring` would then throw, this keeps none.
  private static func fractionDigits(_ value: Float, digits: Int, keep: Int) -> String {
    var fraction = value.truncatingRemainder(dividingBy: 1)
    for _ in 0..<max(digits, 0) { fraction *= 10 }
    fraction = Float(RcFloatConversion.roundHalfUp(fraction))
    for _ in 0..<max(digits, 0) { fraction *= 0.1 }
    let text = Array(javaFloatString(fraction))
    let end = min(text.count, keep + 2)
    guard end > 2 else { return "" }
    return String(text[2..<end])
  }

  private static func pad(_ text: String, to width: Int, with character: Character?) -> String {
    if text.count < width, let character {
      return String(repeating: character, count: width - text.count) + text
    }
    if text.count > width { return String(text.suffix(max(width, 0))) }
    return text
  }

  private static func group(_ value: String, grouping: Int, separator: Character) -> String {
    guard grouping != Flag.groupingNone else { return value }
    var result = Array(value)
    let step = grouping == Flag.groupingBy4 ? 4 : grouping == Flag.groupingBy32 ? 2 : 3
    var index = value.count - (grouping == Flag.groupingBy4 ? 4 : 3)
    while index > 0 {
      result.insert(separator, at: index)
      index -= step
    }
    return String(result)
  }

  private static func sign(_ value: String, negative: Bool, parentheses: Bool) -> String {
    !negative ? value : parentheses ? "(\(value))" : "-\(value)"
  }

  private static func characters(_ value: Float, before: Int, after: Int, rounding: Bool) -> String {
    var adjusted = value
    // Kotlin's Long arithmetic wraps; a document asking for 19 or more places must not trap here.
    var power: Int64 = 1
    for _ in 0..<max(after, 0) { power = power &* 10 }
    if rounding {
      var factor: Float = 0.5
      for _ in 0..<max(after, 0) { factor /= 10 }
      adjusted += factor
    }
    let integer = javaLong(adjusted)
    let integerText = String(String(integer).suffix(max(min(before, String(integer).count), 0)))
    var fractional = javaLong((adjusted - Float(integer)) * Float(power))
    var fractionLength = 0
    if after > 0 {
      if fractional == 0 {
        fractionLength = 1
      } else {
        var trimmed = fractional
        while trimmed > 0, trimmed % 10 == 0 { trimmed /= 10 }
        while trimmed > 0 {
          trimmed /= 10
          fractionLength += 1
        }
      }
    }
    let count = min(after, fractionLength)
    var digits = [Character](repeating: "0", count: max(count, 0))
    for index in stride(from: count - 1, through: 0, by: -1) {
      // `'0' + remainder`, as the reference writes it: a wrapped, negative power gives a negative
      // remainder and so a character below '0', never a trap.
      digits[index] = Character(UnicodeScalar(UInt8(48 + Int(fractional % 10))))
      fractional /= 10
    }
    return integerText + "." + String(digits)
  }

  /// Java's float-to-int conversion: truncating, saturating, NaN to 0.
  private static func javaInt(_ value: Float) -> Int {
    guard !value.isNaN else { return 0 }
    return Int(max(min(value, Float(Int32.max)), Float(Int32.min)).rounded(.towardZero))
  }

  private static func javaLong(_ value: Float) -> Int64 {
    guard !value.isNaN else { return 0 }
    if value >= Float(Int64.max) { return Int64.max }
    if value <= Float(Int64.min) { return Int64.min }
    return Int64(value.rounded(.towardZero))
  }

  /// Java's `Float.toString`: the shortest round-tripping digits (which Swift's `description` also
  /// finds), spelled as Java does. Fixed notation for magnitudes in [1e-3, 1e7), always with a
  /// fractional digit; otherwise one leading digit and an unsigned-if-positive `E` exponent.
  static func javaFloatString(_ value: Float) -> String {
    if value.isNaN { return "NaN" }
    if value.isInfinite { return value < 0 ? "-Infinity" : "Infinity" }
    if value == 0 { return value.sign == .minus ? "-0.0" : "0.0" }
    var text = "\(value.magnitude)"
    var exponent = 0
    if let marker = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      exponent = Int(text[text.index(after: marker)...]) ?? 0
      text = String(text[..<marker])
    }
    let point = text.firstIndex(of: ".").map { text.distance(from: text.startIndex, to: $0) }
    var digits = Array(text.filter { $0 != "." })
    // The decimal exponent of the digit string read as 0.d1d2d3...
    var decimalExponent = (point ?? digits.count) + exponent
    while digits.count > 1, digits.first == "0" {
      digits.removeFirst()
      decimalExponent -= 1
    }
    while digits.count > 1, digits.last == "0" { digits.removeLast() }
    let sign = value < 0 ? "-" : ""
    let magnitude = value.magnitude
    if magnitude >= 1e-3, magnitude < 1e7 {
      if decimalExponent <= 0 {
        return sign + "0." + String(repeating: "0", count: -decimalExponent) + String(digits)
      }
      let integerCount = min(decimalExponent, digits.count)
      let integer =
        String(digits[..<integerCount])
        + String(repeating: "0", count: decimalExponent - integerCount)
      let fraction = integerCount < digits.count ? String(digits[integerCount...]) : "0"
      return sign + integer + "." + fraction
    }
    let fraction = digits.count > 1 ? String(digits[1...]) : "0"
    return sign + String(digits[0]) + "." + fraction + "E" + String(decimalExponent - 1)
  }
}
