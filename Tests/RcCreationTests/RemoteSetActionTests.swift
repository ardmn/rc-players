import Foundation
import Testing

@testable import RcCreation
@_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// Actions that write variables and bindings, read back through the native player.
@Suite struct RemoteSetActionTests {
  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// A tap on one view writes a visibility variable that another view reads; there it combines
  /// with that view's other visibility modifiers as #1168 combines them: gone while any removes
  /// it, else hidden while any hides it.
  @Test(arguments: [
    VisibilityCase("alone", written: .invisible, expected: NativeSwiftVisibility.invisible),
    VisibilityCase(
      "with hidden()", written: .visible, alsoVisibility: .invisible,
      expected: NativeSwiftVisibility.invisible),
    VisibilityCase(
      "with a condition that does not hold", written: .visible, visibleIf: false,
      expected: NativeSwiftVisibility.gone),
    VisibilityCase(
      "with a condition that holds", written: .visible, expected: NativeSwiftVisibility.visible),
  ])
  func setVisibilityCombinesWithTheViewsOtherVisibilityModifiers(_ visibility: VisibilityCase)
    throws
  {
    let shown = RemoteVariable("shown", default: RemoteVisibility.gone)
    let buttonShown = RemoteVariable("buttonShown", default: RemoteVisibility.visible)
    let document = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteVStack {
        RemoteColor.green.frame(width: Self.setterWidth, height: Self.setterHeight)
          .visibility(shown).visibility(visibility.alsoVisibility)
          .visible(if: RemoteBool(visibility.visibleIf))
        RemoteColor.blue.frame(width: Self.setterWidth, height: Self.setterHeight)
          .visibility(buttonShown)
          .onTapGesture(.set(shown, to: visibility.written))
      }
    }
    let session = try open(document)
    let stack = try #require(components(try session.snapshot().root).first)
    let button = try #require(components(stack).last)

    _ = try session.click(componentID: button.componentID, timeSeconds: 0)

    let shownStack = try #require(components(try session.snapshot().root).first)
    #expect(components(shownStack).first?.visibility == visibility.expected)
  }

  /// A visibility a tap writes, the view's other visibility modifiers, and the player's result.
  struct VisibilityCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let written: RemoteVisibility
    /// A second, constant visibility modifier; `.visible` changes nothing.
    let alsoVisibility: RemoteVisibility
    /// The condition of a `visible(if:)` modifier; `true` changes nothing.
    let visibleIf: Bool
    let expected: Int

    init(
      _ testDescription: String, written: RemoteVisibility,
      alsoVisibility: RemoteVisibility = .visible, visibleIf: Bool = true, expected: Int
    ) {
      (self.testDescription, self.written) = (testDescription, written)
      (self.alsoVisibility, self.visibleIf, self.expected) = (alsoVisibility, visibleIf, expected)
    }
  }

  /// Every way to write a variable, by value type: a constant through the variable, and an
  /// expression or a Swift string through a ``RemoteBinding``.
  @Test(arguments: [
    TapCase(
      "a constant Double", actions: [.set(Tapped.level, to: Tapped.writtenLevel)],
      shown: "\(Tapped.level, decimals: 1)", expectedText: "\(Tapped.writtenLevel)"),
    TapCase(
      "a constant Int", actions: [.set(Tapped.count, to: Tapped.writtenCount)],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.writtenCount)"),
    TapCase(
      "a constant Bool", actions: [.set(Tapped.selected, to: true)],
      shown: integerText(Tapped.selected), expectedText: Tapped.trueText),
    TapCase(
      "a Bool binding",
      actions: [.set(RemoteBinding(Tapped.selected), to: !RemoteBool(Tapped.selected))],
      shown: integerText(Tapped.selected), expectedText: Tapped.trueText),
    TapCase(
      "a Bool binding's toggle", actions: [.toggle(RemoteBinding(Tapped.selected))],
      shown: integerText(Tapped.selected), expectedText: Tapped.trueText),
    TapCase(
      "an Int binding",
      actions: [.set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.count) + 1)],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.count.defaultValue + 1)"),
    TapCase(
      "a Float binding",
      actions: [.set(RemoteBinding(Tapped.level), to: RemoteFloat(Tapped.level) * 2)],
      shown: "\(Tapped.level, decimals: 1)", expectedText: "\(Tapped.level.defaultValue * 2)"),
    TapCase(
      "a String binding",
      actions: [.set(RemoteBinding(Tapped.status), to: Tapped.writtenStatus)],
      expectedText: Tapped.writtenStatus),
  ])
  func setWritesEachValueType(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
  }

  /// A binding's toggle and its `Int`, `Float` and `String` setters are its variable's own
  /// actions, so they are written, compared and printed as the variable's.
  @Test func aBindingsActionIsItsVariablesAction() {
    let increment = RemoteInt(Tapped.count) + 1
    let doubled = RemoteFloat(Tapped.level) * 2

    #expect(.toggle(RemoteBinding(Tapped.selected)) == RemoteAction.toggle(Tapped.selected))
    #expect(
      .set(RemoteBinding(Tapped.count), to: increment)
        == RemoteAction.set(Tapped.count, to: increment))
    #expect(
      .set(RemoteBinding(Tapped.level), to: doubled) == RemoteAction.set(Tapped.level, to: doubled))
    #expect(
      .set(RemoteBinding(Tapped.status), to: Tapped.writtenStatus)
        == RemoteAction.set(Tapped.status, to: Tapped.writtenStatus))
  }

  /// The `Bool` binding setter writes the flag's integer, as `setIntTo`. Main has no `RemoteBool`
  /// setter on a variable, so it differs from the constant `setBool` action but writes its bytes.
  @Test func aBoolBindingsSetterWritesTheFlagsInteger() throws {
    let binding = RemoteBinding(Tapped.selected)
    let flagInteger = RemoteBool(Tapped.selected).int

    let action = RemoteAction.set(binding, to: RemoteBool(true))
    let constant = RemoteAction.set(Tapped.selected, to: true)

    #expect(action == RemoteAction(kind: .setIntTo(flagInteger.node, RemoteBool(true).int)))
    #expect(action != constant)
    #expect(
      try Self.textSetterDocument(showing: "", actions: [action]).encodedData()
        == Self.textSetterDocument(showing: "", actions: [constant]).encodedData())
  }

  /// A binding reads its host variable, for each value type.
  @Test func aBindingReadsItsVariable() throws {
    let level = RemoteString(RemoteBinding(Tapped.level).wrappedValue, decimals: 1)
    let shown: RemoteString =
      "\(RemoteBinding(Tapped.count).wrappedValue) \(level) \(RemoteBinding(Tapped.status).wrappedValue) \(RemoteBinding(Tapped.selected).wrappedValue.int)"

    let session = try open(Self.textSetterDocument(showing: shown, actions: []))

    #expect(
      try setterText(in: session)
        == "\(Tapped.count.defaultValue) \(Tapped.level.defaultValue) \(Tapped.status.defaultValue) \(Tapped.falseText)"
    )
  }

  /// A child view given a host variable's binding writes it through `$isOn` and reads it back,
  /// as a SwiftUI view does with a `Binding`.
  @Test func bindingPropertyWritesAndReadsTheVariableItWasGiven() throws {
    let wifi = RemoteVariable("wifi", default: false)
    let session = try open(
      RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
        BoundSwitch(isOn: RemoteBinding(wifi))
      })

    try tapSetter(in: session)
    #expect(try setterText(in: session) == Tapped.trueText)
    #expect(session.setInteger(0, for: wifi.name))
    #expect(try setterText(in: session) == Tapped.falseText)
  }

  /// Variables the parameterized taps write and show, with the values they write.
  private enum Tapped {
    static let status = RemoteVariable("status", default: "Idle")
    static let count = RemoteVariable("count", default: 3)
    static let level = RemoteVariable("level", default: 0.5)
    static let selected = RemoteVariable("selected", default: false)
    static let writtenStatus = "after"
    static let writtenCount = 7
    static let writtenLevel = 1.5
    /// A `Bool` as its integer view shows it.
    static let trueText = "1"
    static let falseText = "0"
  }

  /// A `Bool` variable's integer view, 0 or 1, as text.
  private static func integerText(_ variable: RemoteVariable<Bool>) -> RemoteString {
    "\(RemoteBool(variable).int)"
  }

  /// Taps, the text shown, and the text expected after the tap.
  struct TapCase: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let actions: [RemoteAction]
    let shown: RemoteString
    let expectedText: String

    init(
      _ testDescription: String, actions: [RemoteAction],
      shown: RemoteString = RemoteString(Tapped.status), expectedText: String
    ) {
      self.testDescription = testDescription
      self.actions = actions
      self.shown = shown
      self.expectedText = expectedText
    }
  }

  /// A switch row that shows and flips the `Bool` it is bound to.
  private struct BoundSwitch: RemoteView {
    @RemoteBinding var isOn: RemoteBool

    var body: some RemoteView {
      RemoteVStack {
        RemoteText("\(isOn.int)")
        RemoteColor.blue.frame(width: setterWidth, height: setterHeight)
          .onTapGesture(.toggle($isOn))
      }
    }
  }

  /// A text showing `shown` above a square that runs `actions` when tapped.
  private static func textSetterDocument(showing shown: RemoteString, actions: [RemoteAction])
    -> RemoteDocument
  {
    let square = RemoteColor.blue.frame(width: setterWidth, height: setterHeight)
      .onTapGesture(actions)
    return RemoteDocument(width: setterDocumentSide, height: setterDocumentSide) {
      RemoteVStack {
        RemoteText(shown)
        square
      }
    }
  }

  /// Any size that fits the text and the square; the tests tap the square by its id.
  private static let setterDocumentSide = 100.0
  private static let setterWidth: RemoteFloat = 40
  private static let setterHeight: RemoteFloat = 20

  /// The text and the square of a ``textSetterDocument(showing:actions:)``.
  private func setterRows(_ session: NativeSwiftDocumentSession) throws
    -> [NativeSwiftNodeSnapshot]
  {
    components(try #require(components(try session.snapshot().root).first))
  }

  private func tapSetter(in session: NativeSwiftDocumentSession) throws {
    let square = try #require(try setterRows(session).last)
    _ = try session.click(componentID: square.componentID, timeSeconds: 0)
  }

  private func setterText(in session: NativeSwiftDocumentSession) throws -> String? {
    try setterRows(session).first?.text?.value
  }
}
