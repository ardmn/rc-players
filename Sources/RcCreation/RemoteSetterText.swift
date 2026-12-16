/// The text a tap writes to a `String` variable: `.set(status, to: "Count \(count)")` writes the
/// count when the tap runs. It takes no Swift value, so a literal with one stays a Swift `String`.
public struct RemoteSetterText: ExpressibleByStringInterpolation, Sendable {
  let text: RemoteString

  public init(stringLiteral value: String) { text = RemoteString(value) }

  public init(stringInterpolation: StringInterpolation) {
    text = RemoteString(stringInterpolation: stringInterpolation.remoteText)
  }

  public struct StringInterpolation: StringInterpolationProtocol {
    var remoteText: RemoteString.StringInterpolation

    public init(literalCapacity: Int, interpolationCount: Int) {
      remoteText = RemoteString.StringInterpolation(
        literalCapacity: literalCapacity, interpolationCount: interpolationCount)
    }

    public mutating func appendLiteral(_ literal: String) { remoteText.appendLiteral(literal) }

    public mutating func appendInterpolation(_ text: RemoteString) {
      remoteText.appendInterpolation(text)
    }

    public mutating func appendInterpolation(_ variable: RemoteVariable<String>) {
      remoteText.appendInterpolation(variable)
    }

    /// An `Int` variable's live value, as its digits.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Int>) {
      remoteText.appendInterpolation(variable)
    }

    /// A `Bool` variable's live value, as `true` or `false`.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Bool>) {
      remoteText.appendInterpolation(variable)
    }

    /// A `Double` variable's live value, formatted as ``RemoteString/init(_:decimals:integerDigits:)``.
    public mutating func appendInterpolation(
      _ variable: RemoteVariable<Double>, decimals: Int = 0, integerDigits: Int = 9
    ) {
      remoteText.appendInterpolation(variable, decimals: decimals, integerDigits: integerDigits)
    }

    /// A number with the decimals given; the label keeps a Swift literal off this overload.
    public mutating func appendInterpolation(
      _ number: RemoteFloat, decimals: Int, integerDigits: Int = 9, zeroPadded: Bool = false
    ) {
      remoteText.appendInterpolation(
        number, decimals: decimals, integerDigits: integerDigits, zeroPadded: zeroPadded)
    }

    /// A `RemoteInt`, `RemoteFloat`, `RemoteBool` or `RemoteString` expression. Generic, so a
    /// Swift literal stays a Swift value instead of becoming one of these.
    public mutating func appendInterpolation(_ value: some RemoteBindingValue) {
      remoteText.appendInterpolation(value)
    }

    /// Any other RcCreation value, which has no text: writing it throws
    /// ``RemoteEncodingError/interpolationWithoutText(_:)``.
    public mutating func appendInterpolation(_ value: some RemoteValueWithoutSwiftText) {
      remoteText.appendInterpolation(value)
    }
  }
}
