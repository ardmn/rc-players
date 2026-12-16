import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// An app's own `DefaultStringInterpolation` overloads of standard Swift types print those
/// values in a `RemoteText` and a text setter, as Swift prints them in the app's own `String`.
/// They live in this target so they do not reach the other creation tests.
@Suite struct AppInterpolationTests {
  private static let status = RemoteVariable("status", default: "Idle")
  private static let character: Character = "X"
  private static let small: UInt16 = 6
  private static let ratio = 1.75

  @Test func anAppsInterpolationOfADoubleCharacterAndUInt16Applies() throws {
    let swiftText: String = "\(Self.ratio) \(Self.character) \(Self.small)"

    let shown = try open(
      RemoteText("\(Self.ratio) \(Self.character) \(Self.small)"),
      tap: .set(Self.status, to: "\(Self.ratio) \(Self.character) \(Self.small)"))
    let textBeforeTap = try rows(shown).first?.text?.value
    _ = try shown.click(componentID: try #require(try rows(shown).last).componentID, timeSeconds: 0)

    #expect(swiftText == "\(AppText.double) \(AppText.character) \(AppText.uint16)")
    #expect(textBeforeTap == swiftText)
    #expect(try rows(shown).dropFirst().first?.text?.value == swiftText)
  }

  /// A document with `text`, the status text and a square that runs `tap`.
  private func open(_ text: RemoteText, tap: RemoteAction) throws -> NativeSwiftDocumentSession {
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteVStack {
        text
        RemoteText(RemoteString(Self.status))
        RemoteColor.blue.frame(width: 10, height: 10).onTapGesture(tap)
      }
    }
    return try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  private func rows(_ session: NativeSwiftDocumentSession) throws -> [NativeSwiftNodeSnapshot] {
    func leaves(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      node.children.flatMap { child in child.kind == .content ? leaves(child) : [child] }
    }
    return leaves(try #require(leaves(try session.snapshot().root).first))
  }
}

/// The text the app's own overloads below write.
private enum AppText {
  static let double = "app double"
  static let character = "app character"
  static let uint16 = "app UInt16"
}

extension DefaultStringInterpolation {
  mutating func appendInterpolation(_ value: Double) { appendLiteral(AppText.double) }
  mutating func appendInterpolation(_ value: Character) { appendLiteral(AppText.character) }
  mutating func appendInterpolation(_ value: UInt16) { appendLiteral(AppText.uint16) }
}
