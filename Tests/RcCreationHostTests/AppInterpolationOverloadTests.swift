import RcCreation
import Testing

/// A currency an app formats with its own interpolation.
private enum Currency { case euros }

// An app's own interpolation overloads, file-private so the rest of the module keeps Swift's.
extension DefaultStringInterpolation {
  fileprivate mutating func appendInterpolation(_ currency: Currency) { appendLiteral("€") }
  fileprivate mutating func appendInterpolation(_ real: Double) { appendLiteral("custom double") }
  fileprivate mutating func appendInterpolation(_ letter: Character) {
    appendLiteral("custom char")
  }
  fileprivate mutating func appendInterpolation(_ small: UInt16) { appendLiteral("U16") }
}

/// An app's own `DefaultStringInterpolation` overloads format text as on main.
@Suite struct AppInterpolationOverloadTests {
  private static let status = RemoteVariable("st", default: "idle")
  private static let real = 1.75
  private static let letter: Character = "X"
  private static let small: UInt16 = 6

  /// The encoded document that shows `text`.
  private static func shownDocument(_ text: RemoteText) throws -> [UInt8] {
    try RemoteDocument(width: 100, height: 100) { text }.encode()
  }

  @Test func anEnumOverloadFormatsTheSetterAndTheText() throws {
    let formatted = "prefix € end"

    #expect(
      RemoteAction.set(Self.status, to: "prefix \(Currency.euros) end")
        == .set(Self.status, to: formatted))
    #expect(
      try Self.shownDocument(RemoteText("prefix \(Currency.euros) end"))
        == Self.shownDocument(RemoteText(formatted)))
  }

  @Test func aDoubleOverloadFormatsTheSetterAndTheText() throws {
    let formatted = "prefix custom double end"

    #expect(
      RemoteAction.set(Self.status, to: "prefix \(Self.real) end")
        == .set(Self.status, to: formatted))
    #expect(
      try Self.shownDocument(RemoteText("prefix \(Self.real) end"))
        == Self.shownDocument(RemoteText(formatted)))
  }

  @Test func aCharacterOverloadFormatsTheSetterAndTheText() throws {
    let formatted = "prefix custom char end"

    #expect(
      RemoteAction.set(Self.status, to: "prefix \(Self.letter) end")
        == .set(Self.status, to: formatted))
    #expect(
      try Self.shownDocument(RemoteText("prefix \(Self.letter) end"))
        == Self.shownDocument(RemoteText(formatted)))
  }

  /// `RemoteText` reads an integer itself, so only the setter takes the app's `UInt16` overload.
  @Test func aUInt16OverloadFormatsOnlyTheSetter() throws {
    #expect(
      RemoteAction.set(Self.status, to: "prefix \(Self.small) end")
        == .set(Self.status, to: "prefix U16 end"))
    #expect(
      try Self.shownDocument(RemoteText("prefix \(Self.small) end"))
        == Self.shownDocument(RemoteText("prefix 6 end")))
  }
}
