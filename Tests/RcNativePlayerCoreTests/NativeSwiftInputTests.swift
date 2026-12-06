import Testing
@testable @_spi(RemoteComposeController) import RcNativePlayerCore

@Suite struct NativeSwiftInputTests {
  private let textInputID = 10
  private let boundLabelID = 11
  private let textID = 20
  private let derivedID = 21
  private let suffixTextID = 22
  private let nestedFieldID = 12
  private let nestedLabelID = 13
  private typealias Attribute = NativeSwiftTextInputAttribute
  // AndroidX RcScope.EditableText / RcScope.TextInputLayout defaults.
  private static let defaults: [(Attribute, Int)] = [
    (.keyboardType, Attribute.textKeyboard),
    (.imeAction, Attribute.defaultIMEAction),
    (.inputFlags, Attribute.singleLine),
  ]

  private func openTextInput(
    attributes: [(Attribute, Int)] = defaults, withText: Bool = true, computed: Bool = false,
    nestedField: Bool = false, derivedText: Bool = true, fontFamilyReader: Bool = false
  ) throws -> NativeSwiftDocumentSession {
    typealias Op = NativeSwiftWireOpcode
    return try ResolutionTestDocument.session { document in
      if withText { document.text(id: textID, "initial") }
      document.text(id: suffixTextID, " shown")
      if derivedText { document.textMerge(into: derivedID, textID, suffixTextID) }
      if computed { document.textFromFloat(textID, .literal(1)) }
      document.root { root in
        root.container({ field in
          if nestedField {
            // The nested input uses the same data id and has an earlier matching CoreText.
            field.container({ nested in
              nested.container({ _ in }) {
                $0.u8(Op.coreText).int(textID).u16(1)
                  .u8(NativeSwiftTextProperty.componentID).int(nestedLabelID)
              }
            }) {
              $0.u8(Op.layoutTextInput).int(nestedFieldID).int(-1).int(textID).u16(1)
                .u8(Attribute.inputFlags.rawValue).int(Attribute.singleLine)
            }
          }
          field.container({ _ in }) {
            $0.u8(Op.coreText).int(textID).u16(1)
              .u8(NativeSwiftTextProperty.componentID).int(boundLabelID)
          }
        }) { field in
          field.u8(Op.layoutTextInput).int(textInputID).int(-1).int(textID).u16(attributes.count)
          for (id, value) in attributes { field.u8(id.rawValue).int(value) }
        }
        root.container({ _ in }) { mirror in
          mirror.u8(Op.coreText).int(derivedText ? derivedID : textID).u16(fontFamilyReader ? 1 : 0)
          if fontFamilyReader { mirror.u8(NativeSwiftTextProperty.fontFamily).int(textID) }
        }
      }
    }
  }

  @Test func textInputKeepsItsWireIdentityAndUpdatesDependentText() throws {
    let session = try openTextInput()
    let before = try session.snapshot()
    #expect(before.root.children.first?.componentKind == "TextInputLayout")
    #expect(before.root.children.last?.text?.value == "initial shown")
    #expect(session.textInput(componentID: textInputID)?.labelComponentID == boundLabelID)
    #expect(session.textInputValue(componentID: textInputID) == "initial")

    let decomposed = "e\u{301}"
    #expect(session.editTextInput("é", componentID: textInputID))
    #expect(session.editTextInput(decomposed, componentID: textInputID))
    let after = try session.snapshot()
    let visible = try #require(after.root.children.first?.children.first?.text?.value)
    #expect(visible.utf8.elementsEqual(decomposed.utf8))
    #expect(after.root.children.last?.text?.value == "é shown")
  }

  @Test func directTextPlacementPathsExcludeComputedAndFontConsumers() throws {
    let direct = try openTextInput(derivedText: false)
    let computed = try openTextInput()
    let font = try openTextInput(derivedText: false, fontFamilyReader: true)

    #expect(direct.fixedTextPlacementPaths(componentID: textInputID) == [[0, 0], [1]])
    #expect(computed.fixedTextPlacementPaths(componentID: textInputID) == nil)
    #expect(font.fixedTextPlacementPaths(componentID: textInputID) == nil)
  }

  @Test func nestedTextInputKeepsItsOwnLabelWhenTheTextIDIsShared() throws {
    let session = try openTextInput(nestedField: true)
    #expect(session.textInput(componentID: textInputID)?.labelComponentID == boundLabelID)
    #expect(session.textInput(componentID: nestedFieldID)?.labelComponentID == nestedLabelID)
  }

  @Test func textInputRefusesUnboundedEditsAndNonEditableIDs() throws {
    let session = try openTextInput()
    #expect(!session.editTextInput("line one\nline two", componentID: textInputID))
    #expect(!session.editTextInput(String(repeating: "🏡", count: 1001), componentID: textInputID))
    #expect(!session.editTextInput("ignored", componentID: boundLabelID))
    #expect(session.textInputValue(componentID: textInputID) == "initial")
  }

  @Test func unsupportedTextInputOptionsAndExpressionTargetsAreRefusedAtOpen() {
    #expect(throws: NativeSwiftCoreError.self) { try openTextInput(attributes: []) }
    #expect(throws: NativeSwiftCoreError.self) {
      try openTextInput(attributes: [(.inputFlags, Attribute.singleLine), (.keyboardType, 7)])
    }
    #expect(throws: NativeSwiftCoreError.self) {
      try openTextInput(attributes: [(.inputFlags, Attribute.singleLine), (.inputFlags, Attribute.singleLine)])
    }
    #expect(throws: NativeSwiftCoreError.self) { try openTextInput(withText: false) }
    #expect(throws: NativeSwiftCoreError.self) { try openTextInput(computed: true) }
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
