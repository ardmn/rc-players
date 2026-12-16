/// The text a tap computes for a `String` variable: `.set(status, toText: "Count \(count)")`
/// writes the count when the tap runs. It interpolates remote values and nested texts only: a
/// typed Swift value does not compile, and literal arithmetic such as `\(1.5 + 0.25)` is a
/// ``RemoteFloat`` shown without decimals (`1`), as in a ``RemoteText``.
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

    /// A nested literal, itself a play-time text.
    public mutating func appendInterpolation(_ text: RemoteSetterText) {
      remoteText.appendInterpolation(text.text)
    }

    public mutating func appendInterpolation(_ variable: RemoteVariable<String>) {
      remoteText.appendInterpolation(variable)
    }

    /// An `Int` variable's live value, as its digits.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Int>) {
      remoteText.appendInterpolation(variable)
    }

    /// A `Double` variable's live value, with no decimals as in a ``RemoteString``.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Double>) {
      remoteText.appendInterpolation(variable)
    }

    /// A `Bool` variable's live value, as `true` or `false`.
    public mutating func appendInterpolation(_ variable: RemoteVariable<Bool>) {
      appendInterpolation(RemoteBool(variable))
    }

    /// A ``RemoteBindingValue`` read when the tap runs; a `RemoteBool` as `true` or `false`.
    /// Generic, so a Swift literal stays a Swift value.
    public mutating func appendInterpolation(_ value: some RemoteBindingValue) {
      remoteText.appendInterpolation(value.remoteText)
    }
  }
}
