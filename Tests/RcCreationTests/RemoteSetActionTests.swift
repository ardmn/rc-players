import Foundation
import RcWireOperations
import Testing

@testable import RcCreation
@_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// Actions that write variables and bindings, and the text a setter or a view interpolates,
/// read back through the native player.
@Suite struct RemoteSetActionTests {
  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// A tap writes the visibility its action names.
  @Test func setVisibilityShowsAGoneView() throws {
    let shown = RemoteVariable("shown", default: RemoteVisibility.gone)
    let document = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteVStack {
        RemoteColor.green.frame(width: Self.setterWidth, height: Self.setterHeight).visibility(
          shown)
        RemoteColor.blue.frame(width: Self.setterWidth, height: Self.setterHeight)
          .onTapGesture(.set(shown, to: .visible))
      }
    }
    let session = try open(document)
    let stack = try #require(components(try session.snapshot().root).first)
    let button = try #require(components(stack).last)

    _ = try session.click(componentID: button.componentID, timeSeconds: 0)

    let shownStack = try #require(components(try session.snapshot().root).first)
    #expect(components(shownStack).first?.visibility == NativeSwiftVisibility.visible)
  }

  /// A tap writes a Swift `String` the author holds to a text variable.
  @Test func setWritesATypedStringToATextVariable() throws {
    let status = RemoteVariable("status", default: "Idle")
    let running: String = "Running"
    let session = try open(
      Self.textSetterDocument(showing: RemoteString(status), actions: [.set(status, to: running)]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == running)
  }

  /// An interpolated remote value is read when the action runs, not printed as Swift text.
  @Test func setWritesInterpolatedRemoteValuesAtPlayTime() throws {
    let status = RemoteVariable("status", default: "Idle")
    let count = RemoteVariable("count", default: 3)
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(status), actions: [.set(status, to: "Count \(count)")]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "Count 3")
  }

  /// Every way to write a variable, by value type: a constant through the variable, an
  /// expression through a ``RemoteBinding``.
  @Test(arguments: [
    TapCase(
      "a constant Double", actions: [.set(Tapped.level, to: Tapped.writtenLevel)],
      shown: "\(Tapped.level, decimals: 1)", expectedText: "\(Tapped.writtenLevel)"),
    TapCase(
      "a constant Int", actions: [.set(Tapped.count, to: Tapped.writtenCount)],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.writtenCount)"),
    TapCase(
      "a constant Bool", actions: [.set(Tapped.selected, to: true)],
      shown: selectedText, expectedText: "\(true)"),
    TapCase(
      "a Bool binding",
      actions: [.set(RemoteBinding(Tapped.selected), to: !RemoteBool(Tapped.selected))],
      shown: selectedText, expectedText: "\(!Tapped.selected.defaultValue)"),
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
      actions: [.set(RemoteBinding(Tapped.status), to: "Count \(Tapped.count)")],
      expectedText: "Count \(Tapped.count.defaultValue)"),
  ])
  func setWritesEachValueType(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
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
    #expect(try setterText(in: session) == "On")
    #expect(session.setInteger(0, for: wifi.name))
    #expect(try setterText(in: session) == "Off")
  }

  /// A host can write any integer to a Bool variable; a `select` on it shows a branch for every
  /// value, as AndroidX does once the writer clamps the index.
  @Test(arguments: [
    (written: 2, expected: SelectedBranch.afterTwo),
    (written: -1, expected: SelectedBranch.afterMinusOne),
  ])
  func aSelectOnABoolVariableHoldingAnyIntegerShowsABranch(written: Int, expected: String) throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off"), actions: []))

    #expect(session.setInteger(written, for: Tapped.selected.name))

    #expect(try setterText(in: session) == expected)
  }

  /// A `select`'s index on the wire stays in its two-entry list for any integer a host writes to
  /// the Bool variable: AndroidX throws past the list (`DataListIds.java:148`); the native player
  /// clamps on its own, so the expression is evaluated here.
  @Test(arguments: [(written: 2, index: 1), (written: -1, index: 0)])
  func aSelectsIndexExpressionStaysInItsList(written: Int, index: Int) throws {
    let document = Self.textSetterDocument(
      showing: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off"), actions: [])
    let operations = try WireDocument.load(from: document.encode()).operations
    let variableID = try #require(namedVariableID(Tapped.selected.name, in: operations))
    let indexExpression = try #require(lookupIndexExpression(in: operations))

    let evaluated = try NativeSwiftIntegerExpression.evaluate(
      mask: Int(indexExpression.mask), tokens: indexExpression.values.map(Int.init),
      values: [Int(variableID): written], offset: 0)

    #expect(evaluated == index)
  }

  private func namedVariableID(_ name: String, in operations: [WireOperation]) -> Int32? {
    operations.lazy.compactMap { operation -> Int32? in
      if case .namedVariable(let variable) = operation, variable.name == name {
        variable.varId
      } else {
        nil
      }
    }.first
  }

  /// The integer expression a document's first `TextLookup` reads its index from.
  private func lookupIndexExpression(in operations: [WireOperation]) -> IntegerExpression? {
    let indexIDs = operations.compactMap { operation -> Int32? in
      if case .textLookup(let lookup) = operation {
        IdEncoding.idFromNanBits(Int32(bitPattern: lookup.index.bitPattern))
      } else {
        nil
      }
    }
    return operations.lazy.compactMap { operation -> IntegerExpression? in
      if case .integerExpression(let expression) = operation, expression.id == indexIDs.first {
        expression
      } else {
        nil
      }
    }.first
  }

  /// Variables the parameterized taps write and show, with the values they write.
  private enum Tapped {
    static let status = RemoteVariable("status", default: "Idle")
    static let count = RemoteVariable("count", default: 3)
    static let level = RemoteVariable("level", default: 0.5)
    static let selected = RemoteVariable("selected", default: false)
    static let writtenCount = 7
    static let writtenLevel = 1.5
  }

  /// `Tapped.selected` as Swift prints a `Bool`.
  private static let selectedText = RemoteBool(Tapped.selected).select(
    ifTrue: RemoteString(String(true)), ifFalse: RemoteString(String(false)))

  /// A `select` on a Bool variable holding a value other than 0 or 1: any value above 0 is true.
  private enum SelectedBranch {
    static let afterTwo = "On"
    static let afterMinusOne = "Off"
  }

  /// One tap's actions, the text shown above the square and what it shows after the tap.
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

  /// Shows its binding as "On" or "Off" above a square that flips it.
  private struct BoundSwitch: RemoteView {
    @RemoteBinding var isOn: RemoteBool

    var body: some RemoteView {
      RemoteVStack {
        RemoteText(isOn.select(ifTrue: "On", ifFalse: "Off"))
        RemoteColor.blue.frame(width: setterWidth, height: setterHeight)
          .onTapGesture(.toggle($isOn))
      }
    }
  }

  /// A text showing `shown` above a square that runs `actions` when tapped.
  private static func textSetterDocument(
    showing shown: RemoteString = RemoteString(Tapped.status), actions: [RemoteAction]
  )
    -> RemoteDocument
  {
    textSetterDocument(showing: shown) { square in square.onTapGesture(actions) }
  }

  /// A text showing `shown` above a square given its tap modifiers by `tapping`.
  private static func textSetterDocument(
    showing shown: RemoteString = RemoteString(Tapped.status),
    tapping: (RemoteModifiedContent<RemoteColor>) -> some RemoteView
  ) -> RemoteDocument {
    let square = tapping(RemoteColor.blue.frame(width: setterWidth, height: setterHeight))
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
