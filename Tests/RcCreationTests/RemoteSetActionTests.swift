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

  /// A tap's visibility write combines with the view's other visibility modifiers, as #1168
  /// combines them: gone while any removes it, else hidden while any hides it.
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

  /// A Swift value in an interpolation is written as Swift prints it, and a remote `Bool` as
  /// `true` or `false` when the tap runs, instead of Swift's description of the whole text.
  @Test func setWritesSwiftValuesAndRemoteBoolsInAnInterpolation() throws {
    let status = RemoteVariable("status", default: "Idle")
    let count = RemoteVariable("count", default: 3)
    let isOn = RemoteVariable("isOn", default: false)
    let ratio = 1.5
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(status),
        actions: [.set(status, to: "\(count) of \(ratio), \(isOn) \(!RemoteBool(isOn))")]))
    #expect(session.setInteger(1, for: isOn.name))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "\(count.defaultValue) of \(ratio), \(true) \(false)")
  }

  @Test(arguments: StaleTextSetterCase.all)
  func computedTextCannotReadAnEarlierWriteInTheSameTap(_ stale: StaleTextSetterCase) {
    let document = Self.textSetterDocument(
      showing: RemoteString(Tapped.status),
      actions: [stale.write, .set(Tapped.status, to: stale.text)])

    #expect(throws: RemoteEncodingError.textSetterReadsEarlierWrite) { _ = try document.encode() }
  }

  /// AndroidX runs every click modifier of a component on one tap, the first one chained first
  /// (`ComponentModifiers.java:270` at eea249910d72), so a write in one stales text in the next.
  @Test(arguments: StaleTextSetterCase.all)
  func computedTextCannotReadAWriteFromAnEarlierTapModifier(_ stale: StaleTextSetterCase) {
    let document = Self.textSetterDocument { square in
      square.onTapGesture(stale.write).onTapGesture(.set(Tapped.status, to: stale.text))
    }

    #expect(throws: RemoteEncodingError.textSetterReadsEarlierWrite) { _ = try document.encode() }
  }

  /// AndroidX runs this text before the write, so the writer accepts it.
  @Test(arguments: StaleTextSetterCase.all)
  func computedTextBeforeAWriteInALaterTapModifierEncodes(_ stale: StaleTextSetterCase) throws {
    let document = Self.textSetterDocument { square in
      square.onTapGesture(.set(Tapped.status, to: stale.text)).onTapGesture(stale.write)
    }

    _ = try document.encode()
  }

  /// A Swift value with no remote overload (an enum, an optional, `nil`) sends the literal to the
  /// `String` setter and `RemoteText` initializer, so it prints as Swift prints it, as on main.
  @Test func aSwiftValueWithoutARemoteOverloadPrintsAsSwiftDoes() throws {
    let swiftText =
      "\(SwiftValues.unit) \(String(describing: SwiftValues.optionalInt)) \(String(describing: SwiftValues.noInt))"
    let session = try open(
      Self.textSetterDocument(
        showingText: RemoteText(
          "\(SwiftValues.unit) \(SwiftValues.optionalInt as Any) \(SwiftValues.noInt as Any)"),
        actions: []))
    let setter = try open(
      Self.textSetterDocument(
        actions: [
          .set(
            Tapped.status,
            to: "\(SwiftValues.unit) \(SwiftValues.optionalInt as Any) \(SwiftValues.noInt as Any)")
        ]))

    try tapSetter(in: setter)

    #expect(try setterText(in: session) == swiftText)
    #expect(try setterText(in: setter) == swiftText)
  }

  /// A `RemoteText` of untyped number literals shows them as Swift prints them. Main bound them to
  /// `RemoteFloat`/`RemoteInt` and showed `1 16777216`.
  @Test func aTextOfUntypedNumberLiteralsShowsThemAsSwiftDoes() throws {
    let session = try open(
      Self.textSetterDocument(showingText: RemoteText("\(1.5) \(16_777_217)"), actions: []))

    #expect(try setterText(in: session) == "\(1.5) \(16_777_217)")
  }

  /// A remote value in a nested literal stays live: the inner literal is a remote text too.
  @Test func aRemoteValueInANestedLiteralIsReadWhenTheTapRuns() throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status),
        actions: [.set(Tapped.status, to: "Outer \("Inner \(Tapped.count)")")]))
    #expect(session.setInteger(Tapped.writtenCount, for: Tapped.count.name))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "Outer Inner \(Tapped.writtenCount)")
  }

  /// An app's own `DefaultStringInterpolation` overload still prints a Swift value, in a setter
  /// and in a text, as on main.
  @Test func anAppsOwnInterpolationOfASwiftValueStillApplies() throws {
    let session = try open(
      Self.textSetterDocument(
        showingText: RemoteText("currency \(Currency.euros)"),
        actions: [.set(Tapped.status, to: "cost \(Currency.euros)")]))

    #expect(try setterText(in: session) == "currency \(Currency.euros)")
    let shownStatus = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status),
        actions: [.set(Tapped.status, to: "cost \(Currency.euros)")]))
    try tapSetter(in: shownStatus)
    #expect(try setterText(in: shownStatus) == "cost \(Currency.euros)")
  }

  /// Every public RcCreation type is refused in an interpolation, so a new type cannot be missed.
  @Test func everyPublicTypeHasNoSwiftText() throws {
    let sources = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../Sources/RcCreation").standardized
    let files = try FileManager.default.contentsOfDirectory(
      at: sources, includingPropertiesForKeys: nil
    )
    .filter { file in file.pathExtension == "swift" }
    let texts = try files.map { file in try String(contentsOf: file, encoding: .utf8) }

    let publicTypes = Set(
      texts.flatMap { text in Self.names(in: text, matching: Self.publicTypeDeclaration) })
    let refusedTypes = Set(
      texts.flatMap { text in Self.names(in: text, matching: Self.markerConformance) })

    #expect(!publicTypes.isEmpty)
    #expect(publicTypes.subtracting(refusedTypes).sorted() == [])
  }

  /// A public type declaration, its name captured.
  private static var publicTypeDeclaration: Regex<(Substring, Substring)> {
    #/(?m)^public (?:final class|struct|enum) (\w+)/#
  }
  /// A conformance to the interpolation refusal, the type's name captured.
  private static var markerConformance: Regex<(Substring, Substring)> {
    #/(?m)^extension (\w+): RemoteValueWithoutSwiftText \{\}/#
  }

  private static func names(in text: String, matching pattern: Regex<(Substring, Substring)>)
    -> [String]
  {
    text.matches(of: pattern).map { match in String(match.output.1) }
  }

  /// Swift values alone fold into the one constant text main wrote for the same literal.
  @Test func swiftValuesInAnInterpolationAreOneConstantText() {
    let swiftText: String = "Value \(1.5) \(16_777_217)"

    let text: RemoteString = "Value \(1.5) \(16_777_217)"

    #expect(text == RemoteString(swiftText))
  }

  /// Each remote value in a setter's interpolation shows its value when the tap runs.
  @Test(arguments: [
    TapCase(
      "an Int variable and expression",
      actions: [.set(Tapped.status, to: "\(Tapped.count) \(RemoteInt(Tapped.count) + 1)")],
      expectedText: "\(Tapped.count.defaultValue) \(Tapped.count.defaultValue + 1)"),
    TapCase(
      "a Double variable and expression",
      actions: [
        .set(Tapped.status, to: "\(Tapped.level, decimals: 1) \(RemoteFloat(Tapped.level) * 2)")
      ],
      expectedText: "\(Tapped.level.defaultValue) \(Int(Tapped.level.defaultValue * 2))"),
    TapCase(
      "a String variable and a nested text",
      actions: [.set(Tapped.status, to: "\(Tapped.source) \(RemoteString("of \(Tapped.count)"))")],
      expectedText: "\(Tapped.source.defaultValue) of \(Tapped.count.defaultValue)"),
    TapCase(
      "a Bool variable and condition",
      actions: [.set(Tapped.status, to: "\(Tapped.selected) \(!RemoteBool(Tapped.selected))")],
      expectedText: "\(Tapped.selected.defaultValue) \(!Tapped.selected.defaultValue)"),
    TapCase(
      "a select on a play-time and a constant condition",
      actions: [
        .set(
          Tapped.status,
          to:
            "\(RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off")) \(RemoteBool(true).select(ifTrue: "Yes", ifFalse: "No"))"
        )
      ],
      expectedText: "Off Yes"),
    TapCase(
      "an empty text", actions: [.set(Tapped.status, to: "[\(RemoteString(""))]")],
      expectedText: "[]"),
    TapCase(
      "a Swift String beside a variable",
      actions: [.set(Tapped.status, to: "\(SwiftValues.string) \(Tapped.count)")],
      expectedText: "\(SwiftValues.string) \(Tapped.count.defaultValue)"),
    TapCase(
      "a described Swift enum beside a variable",
      actions: [
        .set(Tapped.status, to: "\(String(describing: SwiftValues.unit)) \(Tapped.count)")
      ],
      expectedText: "\(SwiftValues.unit) \(Tapped.count.defaultValue)"),
  ])
  func setWritesRemoteValuesInAnInterpolationAtPlayTime(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
  }

  /// A Swift value in an interpolation is the text Swift prints for the same interpolation,
  /// whether it is an untyped literal, a typed value or a generic one.
  @Test(arguments: [
    // Untyped on purpose: 16_777_217 is `SwiftValues.firstIntegerAFloatRounds`.
    SwiftValueCase(
      "untyped literals", text: "Value \(1.5) \(16_777_217)",
      swiftText: "Value \(1.5) \(16_777_217)"),
    SwiftValueCase(
      "an untyped Bool literal", text: "\(true)", swiftText: "\(true)"),
    SwiftValueCase(
      "an untyped String literal", text: "\("quoted")", swiftText: "\("quoted")"),
    SwiftValueCase(
      "typed values", text: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)",
      swiftText: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)"),
    SwiftValueCase(
      "a typed Bool beside a remote variable", text: "\(SwiftValues.bool) \(Tapped.count)",
      swiftText: "\(SwiftValues.bool) \(Tapped.count.defaultValue)"),
    SwiftValueCase(
      "a typed Bool and String", text: "\(SwiftValues.bool) \(SwiftValues.string)",
      swiftText: "\(SwiftValues.bool) \(SwiftValues.string)"),
    SwiftValueCase(
      "a generic BinaryInteger", text: interpolated(SwiftValues.largeInt64),
      swiftText: "\(SwiftValues.largeInt64)"),
    SwiftValueCase(
      "a generic unsigned BinaryInteger", text: interpolated(SwiftValues.byte),
      swiftText: "\(SwiftValues.byte)"),
    SwiftValueCase(
      "a generic BinaryFloatingPoint", text: interpolatedNumber(Float(SwiftValues.double)),
      swiftText: "\(Float(SwiftValues.double))"),
    SwiftValueCase(
      "a Substring", text: "\(SwiftValues.substring)", swiftText: "\(SwiftValues.substring)"),
    SwiftValueCase(
      "a generic StringProtocol", text: interpolatedText(SwiftValues.substring),
      swiftText: "\(SwiftValues.substring)"),
    SwiftValueCase(
      "a Character and a Unicode.Scalar beside a remote variable",
      text: "\(Tapped.count)\(SwiftValues.character)\(SwiftValues.scalar)",
      swiftText: "\(Tapped.count.defaultValue)\(SwiftValues.character)\(SwiftValues.scalar)"),
    SwiftValueCase(
      "an empty Swift string", text: "[\(SwiftValues.empty)]", swiftText: "[\(SwiftValues.empty)]"),
  ])
  func setWritesSwiftValuesAsSwiftPrintsThem(_ value: SwiftValueCase) throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status), actions: [.set(Tapped.status, to: value.text)]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == value.swiftText)
  }

  @Test(arguments: [
    TapCase(
      "a direct copy of a written variable",
      actions: [
        .set(Tapped.source, to: Tapped.writtenSource),
        .set(Tapped.status, to: RemoteString(Tapped.source)),
      ],
      expectedText: Tapped.writtenSource),
    TapCase(
      "a text that reads an unchanged variable",
      actions: [
        .set(Tapped.count, to: Tapped.writtenCount),
        .set(Tapped.status, to: "Value \(Tapped.source)"),
      ],
      expectedText: "Value \(Tapped.source.defaultValue)"),
    TapCase(
      "a text that reads a variable before it is written",
      actions: [
        .set(Tapped.status, to: "Count \(Tapped.count)"),
        .set(Tapped.count, to: Tapped.writtenCount),
      ],
      expectedText: "Count \(Tapped.count.defaultValue)"),
  ])
  func orderedTextSettersCanCopyVariablesAndReadUnchangedInputs(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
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
      shown: "\(Tapped.selected)", expectedText: "\(true)"),
    TapCase(
      "a Bool binding",
      actions: [.set(RemoteBinding(Tapped.selected), to: !RemoteBool(Tapped.selected))],
      shown: "\(Tapped.selected)", expectedText: "\(!Tapped.selected.defaultValue)"),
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
    static let source = RemoteVariable("source", default: "before")
    static let count = RemoteVariable("count", default: 3)
    static let level = RemoteVariable("level", default: 0.5)
    static let selected = RemoteVariable("selected", default: false)
    static let writtenSource = "after"
    static let writtenCount = 7
    static let writtenLevel = 1.5
  }

  /// A `select` on a Bool variable holding a value other than 0 or 1: any value above 0 is true.
  private enum SelectedBranch {
    static let afterTwo = "On"
    static let afterMinusOne = "Off"
  }

  /// Swift values of each kind, with digits a Float would round.
  private enum SwiftValues {
    /// 2^24 + 1, the first integer a Float cannot hold.
    static let firstIntegerAFloatRounds = 16_777_217
    static let double = 0.1
    static let float = Float(firstIntegerAFloatRounds)
    static let int = firstIntegerAFloatRounds
    static let bool = true
    static let string = "text"
    static let substring = string.dropFirst()
    static let character = string.first ?? " "
    static let scalar = string.unicodeScalars.first ?? " "
    static let largeInt64 = Int64.max
    static let byte = UInt8.max
    static let unit = Unit.percent
    static let optionalInt = Optional(firstIntegerAFloatRounds)
    static let noInt: Int? = nil
    static let empty = ""

    /// A Swift enum, printed as its case name.
    enum Unit { case percent }
  }

  /// `value` interpolated by a function that knows nothing of its type.
  private static func interpolatedValue<Value: RemoteValueWithoutSwiftText>(_ value: Value)
    -> RemoteString
  {
    "\(value)"
  }

  /// `value` interpolated by a function that knows only that it is a `BinaryInteger`.
  private static func interpolated<Integer: BinaryInteger>(_ value: Integer) -> RemoteString {
    "\(value)"
  }

  /// `value` interpolated by a function that knows only that it is a `BinaryFloatingPoint`.
  private static func interpolatedNumber<Number: BinaryFloatingPoint>(_ value: Number)
    -> RemoteString
  {
    "\(value)"
  }

  /// `value` interpolated by a function that knows only that it is a `StringProtocol`.
  private static func interpolatedText<Text: StringProtocol>(_ value: Text) -> RemoteString {
    "\(value)"
  }

  /// An interpolation of Swift values, and the text Swift's own `String` makes of it.
  struct SwiftValueCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: RemoteString
    let swiftText: String

    init(_ testDescription: String, text: RemoteString, swiftText: String) {
      (self.testDescription, self.text, self.swiftText) = (testDescription, text, swiftText)
    }
  }

  /// A write, then a text setter that computes `text` in the same tap.
  struct StaleTextSetterCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let text: RemoteString

    init(_ testDescription: String, write: RemoteAction, text: RemoteString) {
      (self.testDescription, self.write, self.text) = (testDescription, write, text)
    }

    /// Each way a text can read a value: through text, a select, a float and a concatenation.
    static let all = [
      StaleTextSetterCase(
        "an integer through text", write: .set(Tapped.count, to: Tapped.writtenCount),
        text: "Count \(RemoteInt(Tapped.count) + 1)"),
      StaleTextSetterCase(
        "a toggle through select", write: .toggle(Tapped.selected),
        text: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off")),
      StaleTextSetterCase(
        "a selected branch", write: .set(Tapped.source, to: Tapped.writtenSource),
        text: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: RemoteString(Tapped.source))
      ),
      StaleTextSetterCase(
        "a truncated float", write: .set(Tapped.level, to: Tapped.writtenLevel),
        text: "\(RemoteInt(truncating: RemoteFloat(Tapped.level)))"),
      StaleTextSetterCase(
        "a concatenation", write: .set(Tapped.source, to: Tapped.writtenSource),
        text: "Value \(Tapped.source)"),
    ]
  }

  /// An interpolation holding a remote value with no text form, written straight into a setter
  /// and a text, so each call picks its overload from the literal as an author's code does.
  struct NoTextCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let shown: RemoteText
    /// The type the error names.
    let typeName: String

    /// A state stored in a variable.
    enum Phase: RemoteStateValue { case idle, busy }

    init(_ testDescription: String, write: RemoteAction, shown: RemoteText, of type: Any.Type) {
      (self.testDescription, self.write, self.shown) = (testDescription, write, shown)
      typeName = String(describing: type)
    }

    static let colorVariable = RemoteVariable("accent", default: RemoteColorValue.blue)
    static let visibilityVariable = RemoteVariable("shown", default: RemoteVisibility.gone)
    static let stateVariable = RemoteVariable("phase", default: Phase.idle)
    static let color = RemoteColor.blue
    static let binding = RemoteBinding(Tapped.selected)
    static let optionalCount = Optional(Tapped.count)
    static let noColor: RemoteVariable<RemoteColorValue>? = nil
    static let someNoColor: RemoteVariable<RemoteColorValue>?? = .some(nil)
    static let insets = RemoteEdgeInsets(top: RemoteFloat(Tapped.level))
    static let scrollPosition = RemoteScrollPosition()
    static let point = RemotePoint(x: RemoteFloat(Tapped.level), y: 0)
    static let size = RemoteSize(width: point.x, height: point.y)

    /// `value` interpolated in generic code that knows only that it is an RcCreation value.
    static func generic<Value: RemoteValueWithoutSwiftText>(
      _ testDescription: String, _ value: Value
    ) -> NoTextCase {
      NoTextCase(
        testDescription, write: .set(Tapped.status, to: interpolatedValue(value)),
        shown: RemoteText(interpolatedValue(value)), of: Value.self)
    }

    static let all = [
      NoTextCase(
        "a colour variable", write: .set(Tapped.status, to: "Shown \(colorVariable)"),
        shown: RemoteText("Shown \(colorVariable)"), of: type(of: colorVariable)),
      NoTextCase(
        "a visibility variable", write: .set(Tapped.status, to: "Shown \(visibilityVariable)"),
        shown: RemoteText("Shown \(visibilityVariable)"), of: type(of: visibilityVariable)),
      NoTextCase(
        "a state-enum variable", write: .set(Tapped.status, to: "Shown \(stateVariable)"),
        shown: RemoteText("Shown \(stateVariable)"), of: type(of: stateVariable)),
      NoTextCase(
        "a RemoteColor, which this file makes CustomStringConvertible",
        write: .set(Tapped.status, to: "Shown \(color)"),
        shown: RemoteText("Shown \(color)"), of: RemoteColor.self),
      NoTextCase(
        "a RemoteBinding", write: .set(Tapped.status, to: "Shown \(binding)"),
        shown: RemoteText("Shown \(binding)"), of: type(of: binding)),
      NoTextCase(
        "an optional Int variable", write: .set(Tapped.status, to: "Shown \(optionalCount)"),
        shown: RemoteText("Shown \(optionalCount)"), of: type(of: optionalCount)),
      NoTextCase(
        "a colour variable in a nested literal",
        write: .set(Tapped.status, to: "Outer \("Inner \(colorVariable)")"),
        shown: RemoteText("Outer \("Inner \(colorVariable)")"), of: type(of: colorVariable)),
      NoTextCase(
        "a nil optional colour variable", write: .set(Tapped.status, to: "Shown \(noColor)"),
        shown: RemoteText("Shown \(noColor)"), of: type(of: noColor)),
      NoTextCase(
        "a double optional holding nil", write: .set(Tapped.status, to: "Shown \(someNoColor)"),
        shown: RemoteText("Shown \(someNoColor)"), of: type(of: someNoColor)),
      NoTextCase(
        "a RemoteEdgeInsets", write: .set(Tapped.status, to: "Shown \(insets)"),
        shown: RemoteText("Shown \(insets)"), of: RemoteEdgeInsets.self),
      NoTextCase(
        "a RemoteScrollPosition", write: .set(Tapped.status, to: "Shown \(scrollPosition)"),
        shown: RemoteText("Shown \(scrollPosition)"), of: RemoteScrollPosition.self),
      NoTextCase(
        "a RemotePoint", write: .set(Tapped.status, to: "Shown \(point)"),
        shown: RemoteText("Shown \(point)"), of: RemotePoint.self),
      generic("a RemoteFloat in generic code", RemoteFloat(Tapped.level)),
      generic("a RemoteBool in generic code", RemoteBool(Tapped.selected)),
      generic("a RemoteString in generic code", RemoteString(Tapped.status)),
      generic("a RemoteSize", size),
      generic("a RemoteRect", RemoteRect(origin: point, size: size)),
      generic("a RemoteCanvasSize", RemoteCanvasSize(width: point.x, height: point.y)),
      generic("a RemotePath", RemotePath { path in path.move(to: 1, 2) }),
      generic("a RemoteDrawShape", RemoteDrawShape.circle(center: point, radius: point.x)),
      NoTextCase(
        "a RemoteInt in generic code",
        write: .set(Tapped.status, to: interpolatedValue(RemoteInt(Tapped.count))),
        shown: RemoteText(interpolatedValue(RemoteInt(Tapped.count))), of: RemoteInt.self),
    ]
  }

  /// A value with no text form fails encoding in a tap's text setter, naming its type, instead
  /// of the `String` overload storing Swift's description of the text.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoASetterFailsToEncode(_ value: NoTextCase) {
    let document = Self.textSetterDocument(
      showing: RemoteString(Tapped.status), actions: [value.write])

    #expect(throws: RemoteEncodingError.interpolationWithoutText(value.typeName)) {
      _ = try document.encode()
    }
  }

  /// The same holds for a text the document shows.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoARemoteTextFailsToEncode(_ value: NoTextCase) {
    let document = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteVStack { value.shown }
    }

    #expect(throws: RemoteEncodingError.interpolationWithoutText(value.typeName)) {
      _ = try document.encode()
    }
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
    textSetterDocument(showingText: RemoteText(shown), actions: actions)
  }

  /// A text built by `RemoteText`'s own initializers above a square that runs `actions`.
  private static func textSetterDocument(showingText text: RemoteText, actions: [RemoteAction])
    -> RemoteDocument
  {
    textSetterDocument(showingText: text) { square in square.onTapGesture(actions) }
  }

  /// A text showing `shown` above a square given its tap modifiers by `tapping`.
  private static func textSetterDocument(
    showing shown: RemoteString = RemoteString(Tapped.status),
    tapping: (RemoteModifiedContent<RemoteColor>) -> some RemoteView
  ) -> RemoteDocument {
    textSetterDocument(showingText: RemoteText(shown), tapping: tapping)
  }

  private static func textSetterDocument(
    showingText text: RemoteText,
    tapping: (RemoteModifiedContent<RemoteColor>) -> some RemoteView
  ) -> RemoteDocument {
    let square = tapping(RemoteColor.blue.frame(width: setterWidth, height: setterHeight))
    return RemoteDocument(width: setterDocumentSide, height: setterDocumentSide) {
      RemoteVStack {
        text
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

/// A remote type that gains `CustomStringConvertible`, as an author's own extension may add;
/// its interpolation must still fail to encode rather than store this description.
extension RemoteColor: CustomStringConvertible {
  public var description: String { "RemoteColor" }
}

/// A Swift value with an app's own interpolation, which prints the currency's sign.
enum Currency { case euros }

extension DefaultStringInterpolation {
  mutating func appendInterpolation(_ currency: Currency) { appendLiteral("€") }
}
