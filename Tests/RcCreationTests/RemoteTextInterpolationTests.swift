import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// String interpolation into a ``RemoteString``: which values have a text form, and the text
/// each one shows, read back through the native player.
@Suite struct RemoteTextInterpolationTests {
  /// A user state enum, a remote type that has no text form.
  enum Phase: RemoteStateValue { case idle, busy }

  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// The text of the first component in the document's root stack.
  private func shownText(in session: NativeSwiftDocumentSession) throws -> String? {
    let stack = try #require(components(try session.snapshot().root).first)
    return components(stack).first?.text?.value
  }

  private func tapSquare(in session: NativeSwiftDocumentSession) throws {
    let stack = try #require(components(try session.snapshot().root).first)
    let square = try #require(components(stack).last)
    _ = try session.click(componentID: square.componentID, timeSeconds: 0)
  }

  /// A text showing `shown` above a square that runs `actions` when tapped.
  private static func textSetterDocument(showing shown: RemoteString, actions: [RemoteAction])
    -> RemoteDocument
  {
    RemoteDocument(width: documentSide, height: documentSide) {
      RemoteVStack {
        RemoteText(shown)
        RemoteColor.blue.frame(width: squareWidth, height: squareHeight).onTapGesture(actions)
      }
    }
  }

  /// A document whose text is `text` and that has no tap.
  private static func textDocument(_ text: RemoteString) -> RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide) {
      RemoteVStack { RemoteText(text) }
    }
  }

  /// Any size that fits the text and the square; the tests tap the square by its id.
  private static let documentSide = 100.0
  private static let squareWidth: RemoteFloat = 40
  private static let squareHeight: RemoteFloat = 20

  private static let status = RemoteVariable("status", default: "Idle")

  /// An interpolation, and the text Swift's own `String` makes of the same interpolation.
  struct SwiftTextCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: RemoteString
    let swiftText: String

    init(_ testDescription: String, text: RemoteString, swiftText: String) {
      (self.testDescription, self.text, self.swiftText) = (testDescription, text, swiftText)
    }
  }

  /// One remote value with no text form, interpolated straight into a setter and a text, so each
  /// call picks its overload from the literal, as an author's code does.
  struct NoTextCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let shown: RemoteText

    static let colorVariable = RemoteVariable("accent", default: RemoteColorValue.blue)
    static let visibilityVariable = RemoteVariable("shown", default: RemoteVisibility.gone)
    static let stateVariable = RemoteVariable("phase", default: Phase.idle)
    static let color = RemoteColor.blue
    static let binding = RemoteBinding(RemoteVariable("isOn", default: false))

    static let all = [
      NoTextCase(
        testDescription: "a colour variable", write: .set(status, to: "Shown \(colorVariable)"),
        shown: RemoteText("Shown \(colorVariable)")),
      NoTextCase(
        testDescription: "a visibility variable",
        write: .set(status, to: "Shown \(visibilityVariable)"),
        shown: RemoteText("Shown \(visibilityVariable)")),
      NoTextCase(
        testDescription: "a state-enum variable", write: .set(status, to: "Shown \(stateVariable)"),
        shown: RemoteText("Shown \(stateVariable)")),
      NoTextCase(
        testDescription: "a RemoteColor", write: .set(status, to: "Shown \(color)"),
        shown: RemoteText("Shown \(color)")),
      NoTextCase(
        testDescription: "a RemoteBinding", write: .set(status, to: "Shown \(binding)"),
        shown: RemoteText("Shown \(binding)")),
    ]
  }

  private func expectInterpolationWithoutText(_ document: RemoteDocument) {
    #expect {
      try document.encode()
    } throws: { error in
      if case RemoteEncodingError.interpolationWithoutText = error { true } else { false }
    }
  }

  /// A remote value with no text form fails encoding in a tap's text setter, instead of the
  /// `String` overload storing Swift's description of the value.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoASetterFailsToEncode(_ value: NoTextCase) {
    let document = Self.textSetterDocument(
      showing: RemoteString(Self.status), actions: [value.write])

    expectInterpolationWithoutText(document)
  }

  /// The same holds for a text the document shows.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoARemoteTextFailsToEncode(_ value: NoTextCase) {
    let document = RemoteDocument(width: Self.documentSide, height: Self.documentSide) {
      RemoteVStack { value.shown }
    }

    expectInterpolationWithoutText(document)
  }

  /// Untyped literals are not rounded to a Float or an Int: 16_777_217 is 2^24 + 1, the first
  /// integer a Float cannot hold.
  @Test func untypedLiteralsKeepSwiftsOutputAfterATap() throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Self.status),
        actions: [.set(Self.status, to: "Value \(1.5) \(16_777_217)")]))

    try tapSquare(in: session)

    #expect(try shownText(in: session) == "Value \(1.5) \(16_777_217)")
  }

  private static func interpolatedFloat<Number: BinaryFloatingPoint>(_ value: Number)
    -> RemoteString
  {
    "\(value)"
  }

  private static func interpolatedString<Text: StringProtocol>(_ value: Text) -> RemoteString {
    "\(value)"
  }

  /// A standard Swift value prints as Swift prints it, also through generic code.
  @Test(arguments: [
    SwiftTextCase(
      "a generic BinaryFloatingPoint", text: interpolatedFloat(Float(0.1)),
      swiftText: "\(Float(0.1))"),
    SwiftTextCase(
      "a Substring", text: "\(Substring("sub"))", swiftText: "\(Substring("sub"))"),
    SwiftTextCase(
      "a generic StringProtocol", text: interpolatedString(Substring("generic")),
      swiftText: "\(Substring("generic"))"),
  ])
  func standardSwiftValuesPrintAsSwiftPrintsThem(_ value: SwiftTextCase) throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Self.status), actions: [.set(Self.status, to: value.text)]))

    try tapSquare(in: session)

    #expect(try shownText(in: session) == value.swiftText)
  }

  /// A remote Int has a text form, read when the player runs.
  @Test func aRemoteIntInAnInterpolationShowsItsDefault() throws {
    let count = RemoteVariable("count", default: 3)
    let session = try open(Self.textDocument("\(count)"))

    #expect(try shownText(in: session) == "\(count.defaultValue)")
  }

  /// A `Double` variable takes its own overload, not the one that throws for variables without
  /// text: its default, a whole number, shows with no decimals.
  @Test func aRemoteDoubleInAnInterpolationShowsItsDefault() throws {
    let level = RemoteVariable("level", default: 3.0)
    let session = try open(Self.textDocument("\(level)"))

    #expect(try shownText(in: session) == "\(Int(level.defaultValue))")
  }

  /// A `String` variable shows its default.
  @Test func aRemoteStringInAnInterpolationShowsItsDefault() throws {
    let session = try open(Self.textDocument("Status \(Self.status)"))

    #expect(try shownText(in: session) == "Status \(Self.status.defaultValue)")
  }

  /// A remote Bool has a text form, read when the player runs.
  @Test func aRemoteBoolInAnInterpolationShowsItsDefault() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let session = try open(Self.textDocument("\(isOn)"))

    #expect(try shownText(in: session) == "\(isOn.defaultValue)")
  }
}
