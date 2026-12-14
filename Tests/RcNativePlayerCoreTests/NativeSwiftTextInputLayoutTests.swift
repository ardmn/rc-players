import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// How the core decodes AndroidX `TextInputLayout` (opcode 60): a plain single-line input plays as
/// the `BoxLayout` it extends; any other input is refused at open. Expected values come from
/// AndroidX `TextInputLayout`
/// (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java>).
@Suite struct NativeSwiftTextInputLayoutTests {
  typealias Attribute = NativeSwiftTextInputAttribute

  private static let inputID = 10
  private static let labelID = 11
  private static let textID = 20
  /// An animation id no `AnimationSpec` declares, distinct from every other id in the document.
  private static let inputAnimationID = 30
  private static let initialText = "initial"
  private static let singleLine: (Attribute, Int) = (.inputFlags, Attribute.Flag.singleLine)

  /// AndroidX's value ranges for each attribute (`KEYBOARD_*` 0-9, `IME_ACTION_*` 0-7, `FLAG_*`
  /// bits 1 << 0, single line, to 1 << 5, `FILTER_*` 0-4, `CONTENT_TYPE_*` 0-14), TextInputLayout.java#73-139.
  enum AndroidXValues {
    static let keyboards = 0...9
    static let imeActions = 0...7
    static let flagBits = (0...5).map { 1 << $0 }
    static let filters = 0...4
    static let contentTypes = 0...14
    /// A `maxLength` that limits the text, and a `hintId` that names a text.
    static let someLength = 8
    static let someHintID = 21
  }

  /// A document whose root holds one `TextInputLayout` with `attributes`, around a CoreText
  /// reading the input's text, which holds `text` when given.
  private static func open(
    _ attributes: [(Attribute, Int)] = [singleLine], text: String? = initialText,
    computesText: Bool = false
  ) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      if let text { document.text(id: textID, text) }
      if computesText { document.textFromFloat(textID, .literal(1)) }
      document.root { root in
        root.textInput(
          componentID: inputID, animationID: inputAnimationID, textID: textID,
          attributes: attributes
        ) { $0.coreText(textID, componentID: labelID) }
      }
    }
  }

  private static func input(in session: NativeSwiftDocumentSession) throws
    -> NativeSwiftNodeSnapshot
  {
    try #require(try session.snapshot().root.children.first { $0.componentID == inputID })
  }

  @Test func aPlainSingleLineInputPlaysAsABoxAtTheTopStart() throws {
    let input = try Self.input(in: Self.open())

    #expect(input.kind == .box)
    #expect(input.componentKind == "TextInputLayout")
    #expect(input.animationID == Self.inputAnimationID)
    #expect(input.horizontalPositioning == NativeSwiftPositioning.start)
    #expect(input.verticalPositioning == NativeSwiftPositioning.top)
  }

  @Test func aPlainInputShowsItsTextThroughItsChildren() throws {
    let input = try Self.input(in: Self.open())

    #expect(input.children.map(\.componentID) == [Self.labelID])
    #expect(input.children.first?.text?.value == Self.initialText)
  }

  /// The attribute sets a plain single-line field takes: AndroidX `RcScope` defaults (text
  /// keyboard, default IME action), the wire defaults, and every other attribute at its default.
  static let attributesAPlainInputTakes: [[(Attribute, Int)]] = [
    [(.keyboardType, Attribute.Keyboard.text), (.imeAction, Attribute.IMEAction.default), singleLine],
    [(.keyboardType, Attribute.Keyboard.unspecified), (.imeAction, Attribute.IMEAction.none), singleLine],
    [singleLine, (.maxLength, 0), (.filter, 0), (.hintID, 0), (.contentType, 0)],
  ]

  @Test(arguments: attributesAPlainInputTakes)
  func everyValueAPlainSingleLineInputTakesPlays(attributes: [(Attribute, Int)]) throws {
    let input = try Self.input(in: Self.open(attributes))

    #expect(input.componentKind == "TextInputLayout")
  }

  /// Every AndroidX value a plain single-line field cannot take, one attribute at a time: a flag
  /// comes on top of the single-line flag and any other attribute beside it, so only the value
  /// under test keeps the input from being plain. No flag at all is a multi-line input.
  static let attributesAPlainInputCannotTake: [[(Attribute, Int)]] =
    AndroidXValues.keyboards.filter { $0 > Attribute.Keyboard.text }
    .map { [singleLine, (.keyboardType, $0)] }
    + AndroidXValues.imeActions.filter { $0 > Attribute.IMEAction.default }
    .map { [singleLine, (.imeAction, $0)] }
    + AndroidXValues.flagBits.dropFirst().map { [(.inputFlags, Attribute.Flag.singleLine | $0)] }
    + [[], [(.inputFlags, 0)]]
    + [[singleLine, (.maxLength, AndroidXValues.someLength)]]
    + [[singleLine, (.hintID, AndroidXValues.someHintID)]]
    + AndroidXValues.filters.dropFirst().map { [singleLine, (.filter, $0)] }
    + AndroidXValues.contentTypes.dropFirst().map { [singleLine, (.contentType, $0)] }

  @Test(arguments: attributesAPlainInputCannotTake)
  func anInputThePlayerCannotPresentIsRefusedAtOpen(attributes: [(Attribute, Int)]) {
    #expect(Self.refusal(attributes) == .unsupported)
  }

  /// AndroidX `CommandParameters.read` looks an unknown id up in a table that has no entry for it,
  /// so the read throws and the document does not load.
  @Test(arguments: [0, 8])
  func anUnknownAttributeIsMalformed(id: Int) throws {
    let document = ResolutionTestDocument.data { document in
      document.root { root in
        root.container({ _ in }) { input in
          input.u8(NativeSwiftWireOpcode.layoutTextInput).int(Self.inputID)
            .int(Self.inputAnimationID).int(Self.textID).u16(2)
            .u8(Self.singleLine.0.rawValue).int(Self.singleLine.1).u8(id).int(0)
        }
      }
    }

    #expect(Self.refusal { _ = try NativeSwiftDocumentSession.open(data: document) } == .malformed)
  }

  /// AndroidX `TextInputLayout.read` writes each attribute into its slot as it reads it, so the
  /// last of two values wins.
  @Test func aRepeatedAttributeTakesItsLastValue() throws {
    let lastIsSingleLine = [(Attribute.inputFlags, 0), Self.singleLine]
    let lastIsMultiLine = [Self.singleLine, (Attribute.inputFlags, 0)]

    #expect(try Self.input(in: Self.open(lastIsSingleLine)).componentKind == "TextInputLayout")
    #expect(Self.refusal(lastIsMultiLine) == .unsupported)
  }

  /// What a plain input's text holds when the document opens.
  enum InputText: CaseIterable {
    case missing, multiLine, computedByATextOperation
  }

  /// AndroidX reads the input's text with no checks (`TextInputSession.getText`), so the text never
  /// keeps a plain input from playing.
  @Test(arguments: InputText.allCases)
  func anInputPlaysWhateverItsTextHolds(_ text: InputText) throws {
    let session =
      switch text {
      case .missing: try Self.open(text: nil)
      case .multiLine: try Self.open(text: "line one\nline two")
      case .computedByATextOperation: try Self.open(text: nil, computesText: true)
      }

    #expect(try Self.input(in: session).componentKind == "TextInputLayout")
  }

  enum Refusal { case unsupported, malformed, otherError }

  /// How opening a document with a text input of `attributes` fails, or nil when it opens.
  private static func refusal(_ attributes: [(Attribute, Int)]) -> Refusal? {
    refusal { _ = try open(attributes) }
  }

  private static func refusal(_ open: () throws -> Void) -> Refusal? {
    do {
      try open()
      return nil
    } catch NativeSwiftCoreError.unsupported(let opcode, _, _)
      where opcode == NativeSwiftWireOpcode.layoutTextInput
    {
      return .unsupported
    } catch NativeSwiftCoreError.malformed {
      return .malformed
    } catch {
      return .otherError
    }
  }
}

extension Writer {
  /// A `TextInputLayout` over `textID` with its sparse `attributes`, then `body`, then its
  /// container end.
  fileprivate func textInput(
    componentID: Int, animationID: Int, textID: Int,
    attributes: [(NativeSwiftTextInputAttribute, Int)], _ body: (Writer) -> Void
  ) {
    container(body) { input in
      input.u8(NativeSwiftWireOpcode.layoutTextInput).int(componentID).int(animationID).int(textID)
        .u16(attributes.count)
      for (attribute, value) in attributes { input.u8(attribute.rawValue).int(value) }
    }
  }

  /// A CoreText reading `textID` with its component id.
  fileprivate func coreText(_ textID: Int, componentID: Int) {
    container({ _ in }) { text in
      text.u8(NativeSwiftWireOpcode.coreText).int(textID).u16(1)
        .u8(NativeSwiftTextProperty.componentID).int(componentID)
    }
  }
}
