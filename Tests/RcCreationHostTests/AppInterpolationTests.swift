import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// An app's own `DefaultStringInterpolation` overloads of standard Swift types apply wherever
/// main applied them. They live in this target so they do not reach the other creation tests.
@Suite struct AppInterpolationTests {
  private static let status = RemoteVariable("status", default: "Idle")

  /// A Swift value with an app overload, interpolated alone, and the texts main showed and wrote.
  struct AppValueCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let shown: RemoteText
    let write: RemoteAction
    let shownText: String
    let writtenText: String
  }

  @Test(arguments: [
    AppValueCase(
      testDescription: "a Double", shown: RemoteText("[\(AppValues.ratio)]"),
      write: .set(status, to: "[\(AppValues.ratio)]"), shownText: "[\(AppValues.ratio)]",
      writtenText: "[\(AppValues.ratio)]"),
    AppValueCase(
      testDescription: "a Character", shown: RemoteText("[\(AppValues.character)]"),
      write: .set(status, to: "[\(AppValues.character)]"),
      shownText: "[\(AppValues.character)]", writtenText: "[\(AppValues.character)]"),
    AppValueCase(
      testDescription: "a UInt16", shown: RemoteText("[\(AppValues.small)]"),
      write: .set(status, to: "[\(AppValues.small)]"),
      // A `RemoteText` takes an integer through `RemoteString`'s own `BinaryInteger` overload.
      shownText: "[" + String(AppValues.small) + "]", writtenText: "[\(AppValues.small)]"),
  ])
  func anAppsInterpolationOfAStandardTypeApplies(_ value: AppValueCase) throws {
    let session = try open(value.shown, tap: value.write)
    let textBeforeTap = try rows(session).first?.text?.value
    _ = try session.click(
      componentID: try #require(try rows(session).last).componentID, timeSeconds: 0)

    #expect(value.writtenText.contains(AppText.prefix))
    #expect(textBeforeTap == value.shownText)
    #expect(try rows(session).dropFirst().first?.text?.value == value.writtenText)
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

/// Swift values of the standard types the app overloads below.
private enum AppValues {
  static let ratio = 1.75
  static let character: Character = "X"
  static let small: UInt16 = 6
}

/// The text the app's own overloads write, each starting with `prefix`.
private enum AppText {
  static let prefix = "app "
  static let double = prefix + "Double"
  static let character = prefix + "Character"
  static let uint16 = prefix + "UInt16"
}

extension DefaultStringInterpolation {
  mutating func appendInterpolation(_ value: Double) { appendLiteral(AppText.double) }
  mutating func appendInterpolation(_ value: Character) { appendLiteral(AppText.character) }
  mutating func appendInterpolation(_ value: UInt16) { appendLiteral(AppText.uint16) }
}
