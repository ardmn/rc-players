import Testing
@testable @_spi(RemoteComposeController) @_spi(Conformance) import RcNativePlayerCore

@Suite struct NativeSwiftInputTests {
  private let textInputID = 10
  private let boundLabelID = 11
  private let textID = 20
  private let derivedID = 21
  private let suffixTextID = 22
  private let nestedFieldID = 12
  private let nestedLabelID = 13
  private let copiedTextID = 23
  private let firstHalfTextID = 24
  private let secondHalfTextID = 25
  typealias Attribute = NativeSwiftTextInputAttribute
  /// AndroidX `RcScope.EditableText` / `RcScope.TextInputLayout` defaults.
  private static let editableTextDefaults: [(Attribute, Int)] = [
    (.keyboardType, Attribute.Keyboard.text),
    (.imeAction, Attribute.IMEAction.default),
    (.inputFlags, Attribute.Flag.singleLine),
  ]

  /// A text input over `textID` (CoreText `boundLabelID`) and a mirror of it with a suffix;
  /// `copiesText` and `mergedHalf` add a per-frame copy of it and a merge writing it.
  private func openTextInput(
    attributes: [(Attribute, Int)] = editableTextDefaults, initialText: String? = "initial",
    computed: Bool = false, nestedField: Bool = false, namedText: String? = nil,
    copiesText: Bool = false, mergedHalf: String? = nil, haptic: Int? = nil
  ) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      if let initialText { document.text(id: textID, initialText) }
      if let namedText {
        document.namedVariable(
          id: textID, type: NativeSwiftNamedVariableType.string, name: namedText)
      }
      document.text(id: suffixTextID, " shown")
      document.textMerge(into: derivedID, textID, suffixTextID)
      if computed { document.textFromFloat(textID, .literal(1)) }
      if let mergedHalf {
        document.text(id: firstHalfTextID, mergedHalf)
        document.text(id: secondHalfTextID, mergedHalf)
        document.textMerge(into: textID, firstHalfTextID, secondHalfTextID)
      }
      if copiesText { document.text(id: copiedTextID, "") }
      document.root { root in
        if let haptic { root.u8(NativeSwiftWireOpcode.hapticFeedback).int(haptic) }
        if copiesText { root.runAction { $0.setText(into: copiedTextID, fromTextAt: textID) } }
        root.textInput(componentID: textInputID, textID: textID, attributes: attributes) { field in
          if nestedField {
            // The nested input uses the same data id and has an earlier matching CoreText.
            field.textInput(
              componentID: nestedFieldID, textID: textID,
              attributes: [(.inputFlags, Attribute.Flag.singleLine)]
            ) { $0.coreText(textID, componentID: nestedLabelID) }
          }
          field.coreText(textID, componentID: boundLabelID)
        }
        root.coreText(derivedID)
      }
    }
  }

  @Test(arguments: [(Attribute.IMEAction.default, true), (Attribute.IMEAction.none, false)])
  func aSingleLineInputsActionKeyIsDoneForTheDefaultIMEAction(imeAction: Int, isDone: Bool)
    throws
  {
    let session = try openTextInput(attributes: [
      (.inputFlags, Attribute.Flag.singleLine), (.imeAction, imeAction),
    ])

    #expect(session.textInputActionKeyIsDone(componentID: textInputID) == isDone)
  }

  @Test func textInputKeepsItsWireIdentityAndUpdatesDependentText() throws {
    let session = try openTextInput()
    let decomposed = "e\u{301}"
    let before = try session.snapshot()
    #expect(before.root.children.first?.componentKind == "TextInputLayout")
    #expect(before.root.children.last?.text?.value == "initial shown")
    #expect(session.textInput(componentID: textInputID)?.labelComponentID == boundLabelID)
    #expect(session.textInputValue(componentID: textInputID) == "initial")

    _ = try session.editTextInput("é", componentID: textInputID)
    _ = try session.editTextInput(decomposed, componentID: textInputID)

    let after = try session.snapshot()
    let visible = try #require(after.root.children.first?.children.first?.text?.value)
    #expect(visible.utf8.elementsEqual(decomposed.utf8))
    #expect(after.root.children.last?.text?.value == "é shown")
  }

  @Test func aRestoredEditShowsThePreviousTextAgain() throws {
    let session = try openTextInput()
    _ = try session.snapshot()

    let checkpoint = try session.editTextInput("typed", componentID: textInputID)
    _ = try session.snapshot()
    session.restoreTextInput(checkpoint)

    #expect(session.textInputValue(componentID: textInputID) == "initial")
    #expect(try session.snapshot().root.children.last?.text?.value == "initial shown")
  }

  @Test func aRestoredEditUndoesTheWritesItsFrameRan() throws {
    let session = try openTextInput(copiesText: true)
    _ = try session.snapshot()
    let checkpoint = try session.editTextInput("typed", componentID: textInputID)
    _ = try session.snapshot(timeSeconds: 1)
    #expect(session.currentValues().texts[copiedTextID] == "typed")

    session.restoreTextInput(checkpoint)

    #expect(session.currentValues().texts[copiedTextID] == "initial")
  }

  @Test(arguments: [true, false])
  func aRestoredEditRestoresPendingFrameEffects(keepPriorEffects: Bool) throws {
    let haptic = 3
    let session = try openTextInput(haptic: haptic)
    _ = try session.snapshot(timeSeconds: 0)
    if !keepPriorEffects { #expect(session.takeFrameEffects() == [.haptic(type: haptic)]) }

    let checkpoint = try session.editTextInput("typed", componentID: textInputID)
    _ = try session.snapshot(timeSeconds: 1)
    if keepPriorEffects { #expect(session.takeFrameEffects() == [.haptic(type: haptic)]) }
    session.restoreTextInput(checkpoint)

    let priorEffects: [NativeSwiftEvent] = keepPriorEffects ? [.haptic(type: haptic)] : []
    #expect(session.takeFrameEffects() == priorEffects)
    #expect(session.textInputValue(componentID: textInputID) == "initial")
  }

  @Test func aComputedInputKeepsTheEditUntilTheProducerChanges() throws {
    let numberID = 30
    let numberName = "USER:seed"
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(numberID, 1)
      document.namedVariable(
        id: numberID, type: NativeSwiftNamedVariableType.float, name: numberName)
      document.textFromFloat(
        textID, .variable(numberID), flags: NativeSwiftTextFormatter.Flag.fullFormat)
      document.root { root in
        root.textInput(
          componentID: textInputID, textID: textID, attributes: Self.editableTextDefaults
        ) {
          $0.coreText(textID, componentID: boundLabelID)
        }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.textInputValue(componentID: textInputID) == "1.0")

    _ = try session.editTextInput("typed", componentID: textInputID)
    _ = try session.snapshot(timeSeconds: 1)
    #expect(session.textInputValue(componentID: textInputID) == "typed")

    #expect(session.setNamedValue(.float(2), for: numberName))
    _ = try session.snapshot(timeSeconds: 2)
    #expect(session.textInputValue(componentID: textInputID) == "2.0")
  }

  @Test func aMapWriterUsesItsOperandsAtItsWireOffset() throws {
    let (mapID, keyID, stringEntryID, nextKeyID, emptyID, laterEntryID) = (30, 31, 32, 33, 34, 35)
    let session = try ResolutionTestDocument.session { document in
      document.text(id: keyID, "first")
      document.text(id: stringEntryID, "initial")
      document.text(id: nextKeyID, "second")
      document.text(id: emptyID, "")
      document.text(id: laterEntryID, "never selected")
      document.dataMap(
        into: mapID,
        entries: [
          ("first", NativeSwiftDataMapType.string, stringEntryID),
          ("second", NativeSwiftDataMapType.string, laterEntryID),
        ])
      document.dataMapLookup(into: textID, map: mapID, keyTextID: keyID)
      document.textMerge(into: keyID, nextKeyID, emptyID)
      document.root { root in
        root.textInput(
          componentID: textInputID, textID: textID, attributes: Self.editableTextDefaults
        ) {
          $0.coreText(textID, componentID: boundLabelID)
        }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    _ = try session.snapshot(timeSeconds: 1)
    try #require(session.textInputValue(componentID: textInputID) == "initial")
    try #require(session.currentValues().texts[keyID] == "second")
    _ = try session.editTextInput("edited", componentID: textInputID)
    let snapshot = try session.snapshot(timeSeconds: 2)
    #expect(session.textInputValue(componentID: textInputID) == "edited")
    #expect(snapshot.root.children.first?.children.first?.text?.value == "edited")
  }

  @Test func aDataMapInputKeepsTheEditUntilTheLookupValueChanges() throws {
    let (mapID, keyID, stringEntryID, numericEntryID) = (30, 31, 32, 33)
    let stringKey = "name"
    let numericKey = "price"
    let keyName = "USER:key"
    let entryName = "USER:entry"
    let session = try ResolutionTestDocument.session { document in
      document.text(id: keyID, stringKey)
      document.namedVariable(
        id: keyID, type: NativeSwiftNamedVariableType.string, name: keyName)
      document.text(id: stringEntryID, "initial")
      document.namedVariable(
        id: stringEntryID, type: NativeSwiftNamedVariableType.string, name: entryName)
      document.floatConstant(numericEntryID, 2.75)
      document.dataMap(
        into: mapID,
        entries: [
          (stringKey, NativeSwiftDataMapType.string, stringEntryID),
          (numericKey, NativeSwiftDataMapType.float, numericEntryID),
        ])
      document.dataMapLookup(into: textID, map: mapID, keyTextID: keyID)
      document.root { root in
        root.textInput(
          componentID: textInputID, textID: textID, attributes: Self.editableTextDefaults
        ) {
          $0.coreText(textID, componentID: boundLabelID)
        }
      }
    }
    _ = try session.snapshot(timeSeconds: 0)
    try #require(session.textInputValue(componentID: textInputID) == "initial")

    _ = try session.editTextInput("edited", componentID: textInputID)
    try #require(session.textInputValue(componentID: textInputID) == "edited")

    let next = try session.snapshot(timeSeconds: 1)

    #expect(session.textInputValue(componentID: textInputID) == "edited")
    #expect(next.root.children.first?.children.first?.text?.value == "edited")

    try #require(session.setNamedValue(.text("updated"), for: entryName))
    let updated = try session.snapshot(timeSeconds: 2)

    #expect(session.textInputValue(componentID: textInputID) == "updated")
    #expect(updated.root.children.first?.children.first?.text?.value == "updated")

    _ = try session.editTextInput("edited again", componentID: textInputID)
    try #require(session.setNamedValue(.text(numericKey), for: keyName))
    let numeric = try session.snapshot(timeSeconds: 3)

    // AndroidX DataMapLookup.apply writes numeric entries to numeric storage.
    #expect(session.textInputValue(componentID: textInputID) == "edited again")
    #expect(numeric.root.children.first?.children.first?.text?.value == "edited again")

    try #require(session.setNamedValue(.text(stringKey), for: keyName))
    let returned = try session.snapshot(timeSeconds: 4)

    #expect(session.textInputValue(componentID: textInputID) == "updated")
    #expect(returned.root.children.first?.children.first?.text?.value == "updated")
  }

  @Test func aRestoredEditLeavesTheNamedTextUnwritten() throws {
    let session = try openTextInput(namedText: "USER:name")

    let checkpoint = try session.editTextInput("typed", componentID: textInputID)
    session.restoreTextInput(checkpoint)

    #expect(session.writtenNamedValues().isEmpty)
  }

  @Test func aRestoredEditGivesTheTextBackToTheHostThatSetIt() throws {
    let name = "USER:name"
    let hostText = "from host"
    let session = try openTextInput(namedText: name)
    #expect(session.setNamedValue(.text(hostText), for: name))

    let checkpoint = try session.editTextInput("typed", componentID: textInputID)
    session.restoreTextInput(checkpoint)

    #expect(try session.snapshot().hostStrings == [hostText])
    #expect(session.textInputValue(componentID: textInputID) == hostText)
  }

  @Test func nestedTextInputKeepsItsOwnLabelWhenTheTextIDIsShared() throws {
    let session = try openTextInput(nestedField: true)

    #expect(session.textInput(componentID: textInputID)?.labelComponentID == boundLabelID)
    #expect(session.textInput(componentID: nestedFieldID)?.labelComponentID == nestedLabelID)
  }

  @Test func textInputRefusesUnboundedEditsAndNonEditableIDs() throws {
    let session = try openTextInput()
    let emojiCountPastTheStringLimit =
      NativeSwiftDocumentDecoder.maximumStringBytes / "🏡".utf8.count + 1

    #expect(throws: NativeSwiftCoreError.self) {
      _ = try session.editTextInput("line one\nline two", componentID: textInputID)
    }
    #expect(throws: NativeSwiftCoreError.self) {
      _ = try session.editTextInput(
        String(repeating: "🏡", count: emojiCountPastTheStringLimit), componentID: textInputID)
    }
    #expect(throws: NativeSwiftCoreError.self) {
      _ = try session.editTextInput("ignored", componentID: boundLabelID)
    }
    #expect(session.textInputValue(componentID: textInputID) == "initial")
  }

  /// A text input the player cannot present as a plain single-line field.
  enum UnsupportedTextInput: CaseIterable {
    case withoutSingleLineFlag, passwordKeyboard, duplicateAttribute
  }

  @Test(arguments: UnsupportedTextInput.allCases)
  func unsupportedTextInputIsRefusedAtOpen(_ input: UnsupportedTextInput) {
    let singleLine: (Attribute, Int) = (.inputFlags, Attribute.Flag.singleLine)

    #expect(throws: NativeSwiftCoreError.self) {
      switch input {
      case .withoutSingleLineFlag: _ = try openTextInput(attributes: [])
      case .passwordKeyboard:
        _ = try openTextInput(
          attributes: [singleLine, (.keyboardType, Attribute.Keyboard.password)])
      case .duplicateAttribute: _ = try openTextInput(attributes: [singleLine, singleLine])
      }
    }
  }

  /// Every AndroidX attribute value but the defaults, plain text keyboard and default IME action.
  static let valuesAPlainSingleLineInputCannotTake: [(Attribute, Int)] =
    [
      Attribute.Keyboard.ascii, Attribute.Keyboard.number, Attribute.Keyboard.phone,
      Attribute.Keyboard.uri, Attribute.Keyboard.email, Attribute.Keyboard.password,
      Attribute.Keyboard.numberPassword, Attribute.Keyboard.decimal,
    ].map { (.keyboardType, $0) }
    + [
      Attribute.IMEAction.go, Attribute.IMEAction.search, Attribute.IMEAction.send,
      Attribute.IMEAction.previous, Attribute.IMEAction.next, Attribute.IMEAction.done,
    ].map { (.imeAction, $0) }
    + [
      Attribute.Flag.commitOnDone, Attribute.Flag.autoCorrect,
      Attribute.Flag.capitalizeCharacters, Attribute.Flag.capitalizeWords,
      Attribute.Flag.capitalizeSentences,
    ].map { (.inputFlags, Attribute.Flag.singleLine | $0) }
    + [
      Attribute.Filter.digits, Attribute.Filter.decimal, Attribute.Filter.alphanumeric,
      Attribute.Filter.hexadecimal,
    ].map { (.filter, $0) }
    + (Attribute.ContentType.personName...Attribute.ContentType.creditCardSecurityCode)
    .map { (.contentType, $0) }

  @Test(arguments: valuesAPlainSingleLineInputCannotTake)
  func anAttributeValueThePlayerCannotPresentIsRefusedAtOpen(attribute: Attribute, value: Int) {
    let singleLine: (Attribute, Int) = (.inputFlags, Attribute.Flag.singleLine)
    let attributes =
      attribute == .inputFlags ? [(attribute, value)] : [singleLine, (attribute, value)]

    #expect(throws: NativeSwiftCoreError.self) { _ = try openTextInput(attributes: attributes) }
  }

  /// Text a plain single-line editor cannot hold or write back.
  enum TextAnEditorCannotTake: CaseIterable {
    case missingDataText, writtenByATextOperation, multiLine, pastTheStringLimit
  }

  /// AndroidX reads the text with no checks (`TextInputSession.getText`,
  /// <https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/TextInputSession.java#93>),
  /// so the document plays; the editor's rules apply only to editing.
  @Test(arguments: TextAnEditorCannotTake.allCases)
  func aTextInputWhoseTextAnEditorCannotTakeStillPlays(_ text: TextAnEditorCannotTake) throws {
    let halfPastTheStringLimit = String(
      repeating: "a", count: NativeSwiftDocumentDecoder.maximumStringBytes / 2 + 1)

    let session =
      switch text {
      case .missingDataText: try openTextInput(initialText: nil)
      case .writtenByATextOperation: try openTextInput(computed: true)
      case .multiLine: try openTextInput(initialText: "line one\nline two")
      case .pastTheStringLimit:
        try openTextInput(initialText: nil, mergedHalf: halfPastTheStringLimit)
      }

    #expect(try session.snapshot().root.children.contains { $0.componentID == textInputID })
  }

  @Test func aTextInputWithoutItsDataTextShowsHostsAnEmptyString() throws {
    let session = try openTextInput(initialText: nil)

    let shownText = try session.snapshot().textInputTexts[textInputID]

    #expect(shownText == "")
  }

  /// AndroidX `TextInputSession.getText` reads a missing string as empty and `setText` writes it
  /// (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/TextInputSession.java#93>).
  @Test func aTextInputWithoutItsDataTextEditsAnEmptyString() throws {
    let session = try openTextInput(initialText: nil)

    let emptyBeforeTheEdit = session.textInput(componentID: textInputID)?.value
    _ = try session.editTextInput("typed", componentID: textInputID)

    #expect(emptyBeforeTheEdit == "")
    #expect(session.textInputValue(componentID: textInputID) == "typed")
  }

  @Test func oversizedUnicodeEditIsRejectedWithoutChangingDocumentText() throws {
    let session = try NativeSwiftDocumentSession.open(data: NativeTestFixtures.data("message-inputs.rc"))
    let before = try session.snapshot()
    #expect(!session.returnCustomText(String(repeating: "🏡", count: 1001), componentID: 13, propertyID: NativeSwiftInput.valueReturn))
    func text(_ node: NativeSwiftNodeSnapshot) -> String? {
      if node.componentID == 13 { return node.custom?.properties.first { $0.id == NativeSwiftInput.value }?.textValue }
      return node.children.compactMap(text).first
    }
    #expect(try text(session.snapshot().root) == text(before.root))
  }

  @Test func chromeMetadataUsesTheExistingTypedIntegerChannel() throws {
    let session = try NativeSwiftDocumentSession.open(data: NativeTestFixtures.data("input-chrome.rc"))
    func controls(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftCustomSnapshot] {
      (node.custom.map { [$0] } ?? []) + node.children.flatMap(controls)
    }
    let control = try #require(controls(try session.snapshot().root).first)
    #expect(control.config == NativeSwiftInput.text)
    #expect(control.properties.first { $0.id == NativeSwiftInput.chrome }?.integerValue == NativeSwiftInput.ChromeMode.none.rawValue)
    #expect(NativeSwiftInput.ChromeMode.standard.rawValue == 0)
    #expect(NativeSwiftInput.ChromeMode(rawValue: 99) == nil)
    #expect(session.returnCustomText("Still editable", componentID: 10, propertyID: NativeSwiftInput.valueReturn))
  }

  @Test func portableFixtureReturnsTextThroughTheDeclaredChannel() throws {
    let session = try NativeSwiftDocumentSession.open(data: NativeTestFixtures.data("message-inputs.rc"))
    func field(_ node: NativeSwiftNodeSnapshot) -> NativeSwiftCustomSnapshot? {
      if node.componentID == 13 { return node.custom }
      return node.children.compactMap(field).first
    }
    let initial = field(try session.snapshot().root)
    #expect(initial?.config == NativeSwiftInput.text)
    #expect(initial?.properties.first { $0.id == NativeSwiftInput.value }?.textValue == "Dinner is ready")
    #expect(session.returnCustomText("Hello 🏡\nRoom", componentID: 13, propertyID: NativeSwiftInput.valueReturn))
    let updated = field(try session.snapshot().root)
    #expect(updated?.properties.first { $0.id == NativeSwiftInput.value }?.textValue == "Hello 🏡\nRoom")
    #expect(!session.returnCustomText("Ignored", componentID: 13, propertyID: NativeSwiftInput.value))
  }

  @MainActor @Test func draftsSurviveSnapshotsAndExplicitResetRestoresServerValue() {
    let drafts = NativeSwiftInputDrafts()
    #expect(drafts.value(for: "message", documentValue: "initial") == "initial")
    drafts.update("Hello 🏡\nRoom", for: "message")
    #expect(drafts.value(for: "message", documentValue: "stale") == "Hello 🏡\nRoom")
    #expect(drafts.value(for: "channel", documentValue: "matrix") == "matrix")
    drafts.update("old", for: "obsolete")
    _ = drafts.value(for: "obsolete", documentValue: "old")
    #expect(drafts.values(for: ["message", "channel"]) == ["message": "Hello 🏡\nRoom", "channel": "matrix"])
    let submitted = drafts.values
    drafts.update("later", for: "message")
    #expect(submitted["message"] == "Hello 🏡\nRoom")
    #expect(submitted["channel"] == "matrix")
    drafts.reset("message")
    #expect(drafts.value(for: "message", documentValue: "server") == "server")
    #expect(NativeSwiftInput.configs.count == 5)
  }
  @Test func sharedContractValidationVectors() throws {
    let data = try NativeTestFixtures.data("input-controls-v1.tsv")
    let source = String(decoding: data, as: UTF8.self)
    for line in source.split(separator: "\n") where !line.hasPrefix("#") {
      let fields = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
      let result = NativeSwiftInput.isValid(config: "rc:input/\(fields[0]):v1", value: fields[1] == "~" ? "" : fields[1], options: fields[2].split(separator: ";").map(String.init), minimum: Double(fields[3]), maximum: Double(fields[4]), step: Double(fields[5]))
      #expect(result == (fields[6] == "true"), "\(line)")
    }
  }

  @Test func expandedFixtureReturnsBooleanNumericAndRangeStrings() throws {
    let session = try NativeSwiftDocumentSession.open(data: NativeTestFixtures.data("input-controls.rc"))
    func controls(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftCustomSnapshot] {
      (node.custom.map { [$0] } ?? []) + node.children.flatMap(controls)
    }
    #expect(Set(controls(try session.snapshot().root).map { $0.config }) == NativeSwiftInput.configs)
    for (componentID, value) in [(12, "true"), (13, "22.5"), (14, "51")] {
      #expect(session.returnCustomText(value, componentID: componentID, propertyID: NativeSwiftInput.valueReturn))
      let updated = controls(try session.snapshot().root).first { $0.properties.contains { $0.id == NativeSwiftInput.value && $0.textValue == value } }
      #expect(updated != nil)
    }
  }

}

extension Writer {
  /// Writes a `TextInputLayout` over `textID` with its sparse `attributes`, then `body`, then
  /// its container end.
  fileprivate func textInput(
    componentID: Int, textID: Int, attributes: [(NativeSwiftTextInputAttribute, Int)],
    _ body: (Writer) -> Void
  ) {
    container(body) { field in
      field.u8(NativeSwiftWireOpcode.layoutTextInput).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation).int(textID).u16(attributes.count)
      for (attribute, value) in attributes { field.u8(attribute.rawValue).int(value) }
    }
  }

  /// A CoreText reading `textID`, with its component id when given.
  fileprivate func coreText(_ textID: Int, componentID: Int? = nil) {
    let properties = [(NativeSwiftTextProperty.componentID, componentID)]
      .compactMap { property, value in value.map { (property, $0) } }
    container({ _ in }) { text in
      text.u8(NativeSwiftWireOpcode.coreText).int(textID).u16(properties.count)
      for (property, value) in properties { text.u8(property).int(value) }
    }
  }
}
