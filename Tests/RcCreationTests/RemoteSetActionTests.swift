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
        showing: RemoteString(status), actions: [.set(status, toText: "Count \(count)")]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "Count 3")
  }

  /// A remote `Bool` in an interpolation is `true` or `false` when the tap runs, instead of
  /// Swift's description of the whole text.
  @Test func setWritesRemoteBoolsInAnInterpolation() throws {
    let status = RemoteVariable("status", default: "Idle")
    let count = RemoteVariable("count", default: 3)
    let isOn = RemoteVariable("isOn", default: false)
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(status),
        actions: [.set(status, toText: "\(count), \(isOn) \(!RemoteBool(isOn))")]))
    #expect(session.setInteger(1, for: isOn.name))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "\(count.defaultValue), \(true) \(false)")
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
          "\(SwiftValues.unit) \(SwiftValues.optionalInt) \(SwiftValues.noInt)"),
        actions: []))
    let setter = try open(
      Self.textSetterDocument(
        actions: [
          .set(
            Tapped.status,
            to: "\(SwiftValues.unit) \(SwiftValues.optionalInt) \(SwiftValues.noInt)")
        ]))

    try tapSetter(in: setter)

    #expect(try setterText(in: session) == swiftText)
    #expect(try setterText(in: setter) == swiftText)
  }

  /// A remote value in a nested literal stays live: the inner literal is a remote text too.
  @Test func aRemoteValueInANestedLiteralIsReadWhenTheTapRuns() throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status),
        actions: [.set(Tapped.status, toText: "Outer \("Inner \(Tapped.count)")")]))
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

  /// Each binding value type, in generic code constrained to `RemoteBindingValue`, is read when
  /// the tap runs.
  @Test func aBindingValueThroughItsPublicProtocolIsReadWhenTheTapRuns() throws {
    func write<Value: RemoteBindingValue>(_ value: Value) -> RemoteAction {
      .set(Tapped.status, toText: "\(value)")
    }
    let writes = [
      write(RemoteInt(Tapped.count)), write(RemoteFloat(Tapped.level) * 2),
      write(RemoteString(Tapped.source)), write(RemoteBool(Tapped.selected)),
    ]
    let expectedTexts = [
      "\(Tapped.count.defaultValue)", "\(Int(Tapped.level.defaultValue * 2))",
      Tapped.source.defaultValue, "\(Tapped.selected.defaultValue)",
    ]

    let writtenTexts = try writes.map { action in
      let session = try open(Self.textSetterDocument(actions: [action]))
      try tapSetter(in: session)
      return try setterText(in: session)
    }

    #expect(writtenTexts == expectedTexts)
  }

  /// A `Double` variable in a setter's literal writes the text a `RemoteText` of the same
  /// literal shows.
  @Test func aDoubleVariableInASetterWritesWhatARemoteTextShows() throws {
    let shown = try open(
      Self.textSetterDocument(showingText: RemoteText("\(Tapped.level)"), actions: []))
    let written = try open(
      Self.textSetterDocument(actions: [.set(Tapped.status, toText: "\(Tapped.level)")]))

    try tapSetter(in: written)

    #expect(try setterText(in: written) == setterText(in: shown))
  }

  /// A computed text that could merge more than AndroidX's limit, 16,384 UTF-16 units
  /// (TextMerge.java:41,139-140 at eea249910d72), is refused; AndroidX would fail the load.
  @Test func aComputedTextOverTheMergeLimitFailsToEncode() {
    let first = RemoteVariable("first", default: String(repeating: "a", count: Self.partLength))
    let second = RemoteVariable("second", default: String(repeating: "b", count: Self.partLength))
    let tooLong: RemoteSetterText = "\(first)\(second)\(first)\(second)\(first)"
    let computed = Self.textSetterDocument(actions: [.set(Tapped.status, toText: tooLong)])

    #expect(throws: Self.overMergeLimit(by: 5 * Self.partLength - Self.androidXMergeLimit)) {
      _ = try computed.encode()
    }
  }

  /// Every branch of a `select` counts, the one its condition does not pick included: AndroidX
  /// merges both when the document loads.
  @Test func aSelectIsBoundedByItsLongestBranch() {
    let first = RemoteVariable("first", default: String(repeating: "a", count: Self.partLength))
    let second = RemoteVariable("second", default: String(repeating: "b", count: Self.partLength))
    let unselected: RemoteString = "\(first)\(second)\(first)\(second)\(first)"
    let text = RemoteBool(RemoteVariable("picked", default: true))
      .select(ifTrue: "ok", ifFalse: unselected)
    let computed = Self.textSetterDocument(actions: [.set(Tapped.status, toText: "\(text)")])
    let typed = Self.textSetterDocument(
      actions: [.set(RemoteBinding(Tapped.status), toRemoteString: text)])
    let overLimit = Self.overMergeLimit(by: 5 * Self.partLength - Self.androidXMergeLimit)

    #expect(throws: overLimit) { _ = try computed.encode() }
    #expect(throws: overLimit) { _ = try typed.encode() }
  }

  /// A `select` shown anywhere, not only in a setter, is bounded alike: AndroidX merges each of
  /// its branches when the document loads.
  @Test func aSelectShownOutsideASetterIsBoundedByItsLongestBranch() {
    let long = Self.padding(units: Self.androidXMergeLimit + 1).text
    let picked = RemoteBool(RemoteVariable("picked", default: true))
    let nested = picked.select(
      ifTrue: "ok", ifFalse: (RemoteInt(Tapped.count) > 0).select(ifTrue: "skip", ifFalse: long))
    let joined =
      Self.padding(units: Self.androidXMergeLimit - 1).text
      + picked.select(ifTrue: "ok", ifFalse: "no")
    let shown = Self.textSetterDocument(
      showing: picked.select(ifTrue: "ok", ifFalse: long), actions: [])
    let labelled = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteColor.blue.accessibilityLabel(nested)
    }
    let prefixed = Self.textSetterDocument(showing: joined, actions: [])

    #expect(throws: Self.overMergeLimit(by: 1)) { _ = try shown.encode() }
    #expect(throws: Self.overMergeLimit(by: 1)) { _ = try labelled.encode() }
    #expect(throws: Self.overMergeLimit(by: 1)) { _ = try prefixed.encode() }
  }

  /// A `select` whose longest branch is exactly at the limit is written and shows its branch; a
  /// text without a `select` is written whatever its length, as before.
  @Test func aSelectAtTheMergeLimitAndALongTextWithoutOneAreWritten() throws {
    let picked = RemoteBool(RemoteVariable("picked", default: true))
    let atLimit = picked.select(
      ifTrue: "ok", ifFalse: Self.padding(units: Self.androidXMergeLimit).text)
    let longWithoutSelect = Self.padding(units: Self.androidXMergeLimit + 1).text

    let shown = try open(Self.textSetterDocument(showing: atLimit, actions: []))

    #expect(try setterText(in: shown) == "ok")
    #expect(throws: Never.self) {
      _ = try Self.textSetterDocument(showing: longWithoutSelect, actions: []).encode()
    }
  }

  /// A computed text that reads the variable it writes would grow on every tap until AndroidX
  /// refuses it, so it fails to encode; a direct copy of the variable writes it unchanged.
  @Test func aComputedTextCannotReadTheVariableItWrites() {
    let status = RemoteString(Tapped.status)
    let selected = RemoteBool(Tapped.selected).select(ifTrue: status, ifFalse: "none")
    let growing: [RemoteAction] = [
      .set(Tapped.status, toText: "\(Tapped.status)\(Tapped.status)"),
      .set(Tapped.status, toText: "\(selected)"),
      .set(RemoteBinding(Tapped.status), toRemoteString: "prefix " + status),
    ]
    let copy = Self.textSetterDocument(actions: [.set(Tapped.status, toText: "\(Tapped.status)")])

    for action in growing {
      #expect(throws: RemoteEncodingError.textSetterReadsItsTarget) {
        _ = try Self.textSetterDocument(actions: [action]).encode()
      }
    }
    #expect(throws: Never.self) { _ = try copy.encode() }
  }

  /// Each part counts the longest text it can show before a host write: a text its default, a
  /// number its format's widest (a sign, `integerDigits` digits, the point and `decimals`), a
  /// `select` its longest branch. A text up to the limit is written; one unit more is refused.
  @Test(arguments: [
    BoundedTailCase("an Int variable", "\(Tapped.count)", shows: "3", longest: 11),
    BoundedTailCase("a Double variable", "\(Tapped.level)", shows: "0", longest: 10),
    BoundedTailCase(
      "two decimals", "\(RemoteString(RemoteFloat(Tapped.level), decimals: 2))", shows: "0.50",
      longest: 13),
    BoundedTailCase(
      "zero padding",
      "\(RemoteString(RemoteFloat(RemoteInt(Tapped.count)), integerDigits: 3, zeroPadded: true))",
      shows: "003", longest: 4),
    BoundedTailCase("a Bool variable", "\(Tapped.selected)", shows: "false", longest: 5),
    BoundedTailCase(
      "the branch not selected",
      "\(RemoteBool(Tapped.selected).select(ifTrue: "a longer branch", ifFalse: "x"))", shows: "x",
      longest: 15),
    BoundedTailCase(
      "a text variable", "\(Tapped.source)", shows: Tapped.source.defaultValue, longest: 6),
  ])
  func aComputedTextUpToTheMergeLimitIsWritten(_ tail: BoundedTailCase) throws {
    let fitting = Self.padding(units: Self.androidXMergeLimit - tail.longest)
    let overflowing = Self.padding(units: Self.androidXMergeLimit - tail.longest + 1)
    let written = try open(
      Self.textSetterDocument(
        actions: [.set(Tapped.status, toText: "\(fitting.text)\(tail.text)")]))
    let refused = Self.textSetterDocument(
      actions: [.set(Tapped.status, toText: "\(overflowing.text)\(tail.text)")])

    try tapSetter(in: written)

    #expect(try setterText(in: written) == fitting.shows + tail.shows)
    #expect(throws: Self.overMergeLimit(by: 1)) { _ = try refused.encode() }
  }

  /// A computed text's tail, the text the player first shows for it, and the most it may count.
  struct BoundedTailCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: RemoteSetterText
    let shows: String
    let longest: Int

    init(_ testDescription: String, _ text: RemoteSetterText, shows: String, longest: Int) {
      self.testDescription = testDescription
      self.text = text
      self.shows = shows
      self.longest = longest
    }
  }

  /// A computed text is measured by the texts the writer declares: a constant or a variable
  /// default equal to an earlier one reuses that one's units, here 2 a letter, not 1.
  @Test func aComputedTextIsMeasuredByTheEqualTextDeclaredFirst() {
    let composed = String(repeating: "é", count: Self.lettersInAConstant)
    let decomposed = composed.decomposedStringWithCanonicalMapping
    let firstDefault = RemoteVariable("letters", default: decomposed)
    let laterDefault = RemoteVariable("letters", default: composed)
    let copies = Self.androidXMergeLimit / decomposed.utf16.count + 1
    let constant = RemoteString(composed)
    // An empty variable between copies, so `+` does not join the constants into one.
    let gap = RemoteString(RemoteVariable("gap", default: ""))
    let constantCopies = (1..<copies).reduce(constant) { text, _ in text + gap + constant }
    let variableCopies = (1..<copies).reduce(RemoteString(laterDefault)) { text, _ in
      text + RemoteString(laterDefault)
    }
    let overLimit = Self.overMergeLimit(
      by: copies * decomposed.utf16.count - Self.androidXMergeLimit)

    let afterConstant = Self.textSetterDocument(
      showing: RemoteString(decomposed),
      actions: [.set(Tapped.status, toText: "\(constantCopies)")])
    let afterVariable = Self.textSetterDocument(
      showing: RemoteString(firstDefault),
      actions: [.set(Tapped.status, toText: "\(variableCopies)")])
    let constantAlone = Self.textSetterDocument(
      actions: [.set(Tapped.status, toText: "\(constantCopies)")])
    let variableAlone = Self.textSetterDocument(
      actions: [.set(Tapped.status, toText: "\(variableCopies)")])

    #expect(composed == decomposed)
    #expect(throws: overLimit) { _ = try afterConstant.encode() }
    #expect(throws: overLimit) { _ = try afterVariable.encode() }
    #expect(throws: Never.self) { _ = try constantAlone.encode() }
    #expect(throws: Never.self) { _ = try variableAlone.encode() }
  }

  /// A number format out of range fails as it does in a `RemoteText`, before the text is measured.
  @Test func aNumberFormatOutOfRangeInAComputedTextFailsAsInARemoteText() {
    let invalid = RemoteString(RemoteFloat(Tapped.level), decimals: Int.max)
    let document = Self.textSetterDocument(actions: [.set(Tapped.status, toText: "\(invalid)")])
    let shown = Self.textSetterDocument(showing: invalid, actions: [])

    #expect(throws: RemoteEncodingError.invalidNumberFormat(integerDigits: 9, decimals: Int.max)) {
      _ = try document.encode()
    }
    #expect(throws: RemoteEncodingError.invalidNumberFormat(integerDigits: 9, decimals: Int.max)) {
      _ = try shown.encode()
    }
  }

  /// A `toText:` literal with no interpolation writes its text.
  @Test func aPlainTextLiteralIsWritten() throws {
    let session = try open(
      Self.textSetterDocument(actions: [.set(Tapped.status, toText: "after")]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "after")
  }

  /// Each remote value in a setter's interpolation shows its value when the tap runs.
  @Test(arguments: [
    TapCase(
      "an Int variable and expression",
      actions: [.set(Tapped.status, toText: "\(Tapped.count) \(RemoteInt(Tapped.count) + 1)")],
      expectedText: "\(Tapped.count.defaultValue) \(Tapped.count.defaultValue + 1)"),
    TapCase(
      "a Double variable and expression",
      actions: [
        .set(
          Tapped.status,
          toText:
            "\(RemoteString(RemoteFloat(Tapped.level), decimals: 1)) \(RemoteFloat(Tapped.level) * 2)"
        )
      ],
      expectedText: "\(Tapped.level.defaultValue) \(Int(Tapped.level.defaultValue * 2))"),
    TapCase(
      "a String variable and a nested text",
      actions: [
        .set(Tapped.status, toText: "\(Tapped.source) \(RemoteString("of \(Tapped.count)"))")
      ],
      expectedText: "\(Tapped.source.defaultValue) of \(Tapped.count.defaultValue)"),
    TapCase(
      "a Bool variable and condition",
      actions: [.set(Tapped.status, toText: "\(Tapped.selected) \(!RemoteBool(Tapped.selected))")],
      expectedText: "\(Tapped.selected.defaultValue) \(!Tapped.selected.defaultValue)"),
    TapCase(
      "a Bool in a nested text",
      actions: [.set(Tapped.status, toText: "Outer \("Inner \(Tapped.selected)")")],
      expectedText: "Outer Inner \(Tapped.selected.defaultValue)"),
    TapCase(
      "a select on a play-time and a constant condition",
      actions: [
        .set(
          Tapped.status,
          toText:
            "\(RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off")) \(RemoteBool(true).select(ifTrue: "Yes", ifFalse: "No"))"
        )
      ],
      expectedText: "Off Yes"),
    TapCase(
      "an empty text", actions: [.set(Tapped.status, toText: "[\(RemoteString(""))]")],
      expectedText: "[]"),
  ])
  func setWritesRemoteValuesInAnInterpolationAtPlayTime(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
  }

  /// A literal of Swift values goes to the `String` setter, so the tap writes the text Swift's
  /// own interpolation makes, as on main.
  @Test(arguments: [
    // Untyped on purpose: 16_777_217 is `SwiftValues.firstIntegerAFloatRounds`.
    SwiftValueCase(
      "untyped literals", write: .set(Tapped.status, to: "Value \(1.5) \(16_777_217)"),
      swiftText: "Value \(1.5) \(16_777_217)"),
    SwiftValueCase(
      "an untyped Bool literal", write: .set(Tapped.status, to: "\(true)"), swiftText: "\(true)"),
    SwiftValueCase(
      "an untyped String literal", write: .set(Tapped.status, to: "\("quoted")"),
      swiftText: "\("quoted")"),
    SwiftValueCase(
      "typed values",
      write: .set(
        Tapped.status, to: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)"),
      swiftText: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)"),
    SwiftValueCase(
      "a typed Bool and String",
      write: .set(Tapped.status, to: "\(SwiftValues.bool) \(SwiftValues.string)"),
      swiftText: "\(SwiftValues.bool) \(SwiftValues.string)"),
    SwiftValueCase(
      "a Substring, a Character and a Unicode.Scalar",
      write: .set(
        Tapped.status,
        to: "\(SwiftValues.substring)\(SwiftValues.character)\(SwiftValues.scalar)"),
      swiftText: "\(SwiftValues.substring)\(SwiftValues.character)\(SwiftValues.scalar)"),
    SwiftValueCase(
      "Swift arithmetic through a binding",
      write: .set(RemoteBinding(Tapped.status), to: "\(1.5 + 0.25)"), swiftText: "\(1.5 + 0.25)"),
    SwiftValueCase(
      "Swift arithmetic", write: .set(Tapped.status, to: "\(1.5 + 0.25)"),
      swiftText: "\(1.5 + 0.25)"),
    SwiftValueCase(
      "a nested literal of an untyped Swift number",
      write: .set(Tapped.status, to: "Value \("\(1.5)")"), swiftText: "Value \("\(1.5)")"),
    SwiftValueCase("a plain literal", write: .set(Tapped.status, to: "OK"), swiftText: "OK"),
    SwiftValueCase(
      "an empty Swift string", write: .set(Tapped.status, to: "[\(SwiftValues.empty)]"),
      swiftText: "[\(SwiftValues.empty)]"),
    SwiftValueCase(
      "a generic BinaryInteger in a RemoteString",
      write: .set(Tapped.status, to: interpolated(SwiftValues.largeInt64)),
      swiftText: "\(SwiftValues.largeInt64)"),
  ])
  func setWritesSwiftValuesAsSwiftPrintsThem(_ value: SwiftValueCase) throws {
    let session = try open(Self.textSetterDocument(actions: [value.write]))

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
        .set(Tapped.status, toText: "Value \(Tapped.source)"),
      ],
      expectedText: "Value \(Tapped.source.defaultValue)"),
    TapCase(
      "a text that reads a variable before it is written",
      actions: [
        .set(Tapped.status, toText: "Count \(Tapped.count)"),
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
      shown: boolText(Tapped.selected), expectedText: "\(true)"),
    TapCase(
      "a Bool binding",
      actions: [.set(RemoteBinding(Tapped.selected), to: !RemoteBool(Tapped.selected))],
      shown: boolText(Tapped.selected), expectedText: "\(!Tapped.selected.defaultValue)"),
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
      actions: [.set(RemoteBinding(Tapped.status), toText: "Count \(Tapped.count)")],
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
  /// The most UTF-16 units AndroidX merges into one text (TextMerge.java:41 at eea249910d72).
  private static let androidXMergeLimit = 16_384
  /// A default length five of which merge past AndroidX's limit, each under a constant's limit.
  private static let partLength = 3300
  /// Decomposed `é`s a constant can hold: 3 UTF-8 bytes each, under `WireLimits.maxStringSize`.
  private static let lettersInAConstant = WireLimits.maxStringSize / 3

  /// The error for a computed text `excess` UTF-16 units over AndroidX's merge limit.
  private static func overMergeLimit(by excess: Int) -> RemoteEncodingError {
    .wire(
      .lengthOutOfRange(
        field: "utf16", length: Self.androidXMergeLimit + excess, min: nil,
        max: Self.androidXMergeLimit))
  }

  /// Text variables of `units` letters in all, each under a constant's limit, joined.
  private static func padding(units: Int) -> (text: RemoteString, shows: String) {
    let lengths = stride(from: 0, to: units, by: WireLimits.maxStringSize).map { start in
      min(WireLimits.maxStringSize, units - start)
    }
    let parts = lengths.enumerated().map { index, length in
      RemoteVariable("padding\(index)", default: String(repeating: "z", count: length))
    }
    let text = parts.dropFirst().reduce(RemoteString(parts[0])) { $0 + RemoteString($1) }
    return (text, parts.map(\.defaultValue).joined())
  }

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
    static let unit = Unit.percent
    static let optionalInt = Optional(firstIntegerAFloatRounds)
    static let noInt: Int? = nil
    static let empty = ""

    /// A Swift enum, printed as its case name.
    enum Unit { case percent }
  }

  /// A `Bool` variable's value as Swift prints a `Bool`.
  private static func boolText(_ variable: RemoteVariable<Bool>) -> RemoteString {
    RemoteBool(variable).select(
      ifTrue: RemoteString(String(true)), ifFalse: RemoteString(String(false)))
  }

  /// `value` interpolated by a function that knows only that it is a `BinaryInteger`.
  private static func interpolated<Integer: BinaryInteger>(_ value: Integer) -> RemoteString {
    "\(value)"
  }

  /// An interpolation of Swift values, and the text Swift's own `String` makes of it.
  struct SwiftValueCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let swiftText: String

    init(_ testDescription: String, write: RemoteAction, swiftText: String) {
      (self.testDescription, self.write, self.swiftText) = (testDescription, write, swiftText)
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
      StaleTextSetterCase(
        "an integer a binding writes",
        write: .set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.writtenCount)),
        text: "Count \(Tapped.count)"),
      StaleTextSetterCase(
        "a float a binding writes",
        write: .set(RemoteBinding(Tapped.level), to: RemoteFloat(Tapped.writtenLevel)),
        text: "Level \(Tapped.level)"),
      StaleTextSetterCase(
        "a text another computed setter writes",
        write: .set(Tapped.source, toText: "\(Tapped.count)"), text: "Value \(Tapped.source)"),
    ]
  }

  /// An interpolation holding a remote value with no text form, written straight into a setter
  /// and a text, so each call picks its overload from the literal as an author's code does.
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

/// A Swift value with an app's own interpolation, which prints the currency's sign.
enum Currency { case euros }

extension DefaultStringInterpolation {
  mutating func appendInterpolation(_ currency: Currency) { appendLiteral("€") }
}
