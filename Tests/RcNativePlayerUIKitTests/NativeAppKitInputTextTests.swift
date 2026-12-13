#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The macOS input view's editors follow the document's value by code units, as Kotlin's
  /// `String.equals` compares it.
  @MainActor @Suite(.serialized) struct NativeAppKitInputTextTests {
    /// Text an input method composes before the user commits it.
    private static let composedText = "日本"

    private func textInput(value: String) -> NativeSwiftCustomSnapshot {
      NativeSwiftCustomSnapshot(
        config: NativeSwiftInput.text,
        properties: [
          NativeSwiftCustomPropertySnapshot(
            id: NativeSwiftInput.value, dataType: NativeSwiftCustomPropertyType.stringProperty,
            floatValue: 0, integerValue: 0, textValue: value)
        ])
    }

    @Test func aValueInAnotherUnicodeFormReplacesTheShownText() throws {
      let decomposed = UnicodeTestStrings.decomposedEAcute
      let view = NativeMacInputView(
        componentID: 1, snapshot: textInput(value: UnicodeTestStrings.composedEAcute))
      view.refresh()
      let fields = view.arrangedSubviews.compactMap { $0 as? NSTextField }
      let textViews = view.arrangedSubviews.compactMap {
        ($0 as? NSScrollView)?.documentView as? NSTextView
      }
      let field = try #require(fields.first { $0.isEditable })
      let multiline = try #require(textViews.first)

      view.update(textInput(value: decomposed))

      #expect(field.stringValue.utf8.elementsEqual(decomposed.utf8))
      #expect(multiline.string.utf8.elementsEqual(decomposed.utf8))
    }

    @Test func anEditUpdatesTheFieldLabelAndItsMirror() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      #expect(fieldLabel.stringValue == EditableTextDocument.initialText)
      #expect(mirror.stringValue == EditableTextDocument.initialText)
      let editor = try host.beginEditing()
      #expect(fieldLabel.isHidden)
      #expect(host.window.firstResponder === editor)

      editor.replaceAllText(with: "edited")

      #expect(fieldLabel.stringValue == "edited")
      #expect(mirror.stringValue == "edited")
      #expect(host.window.firstResponder === editor)
    }

    @Test func hidingTheBoundLabelExpandsTheOpenEditor() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(labelsHaveFixedSize: true, fieldPaddingAction: .hideLabel)))
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)
      let input = try host.component(EditableTextDocument.fieldID)
      #expect(field.frame != input.bounds)

      try host.click(host.component(EditableTextDocument.fieldPaddingButtonID))
      host.document.layoutSubtreeIfNeeded()

      #expect(try host.component(EditableTextDocument.fieldLabelID).isHidden)
      #expect(host.activeField === field)
      #expect(host.window.firstResponder === editor)
      #expect(field.frame == input.bounds)
    }

    @Test func clickingAButtonInTheInputCommitsCompositionBeforeSwitchingBranches() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, fieldPaddingAction: .switchBranch)))
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      #expect(editor.hasMarkedText())
      #expect(
        try host.label(EditableTextDocument.mirrorLabelID).stringValue
          == EditableTextDocument.initialText)

      try host.click(host.component(EditableTextDocument.fieldPaddingButtonID))

      #expect(try host.component(EditableTextDocument.fieldID).isHidden)
      #expect(host.activeField == nil)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
    }

    @Test func anAccessibilityPressCommitsCompositionBeforeSwitchingBranches() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            labelsHaveFixedSize: true, fieldPaddingAction: .switchBranch,
            paddingButtonIsAccessible: true)))
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())

      let button = try host.semanticElement(ofComponent: EditableTextDocument.fieldPaddingButtonID)
      try #require(button.accessibilityPerformPress())
      host.document.layoutSubtreeIfNeeded()

      #expect(try host.component(EditableTextDocument.fieldID).isHidden)
      #expect(host.activeField == nil)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
      #expect(host.errors.isEmpty)
    }

    @Test func anAccessibilityPressReportsComposedTextInClickAreaMetadata() throws {
      let clickAreaAction = 223
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(documentClickAreaAction: clickAreaAction, clickAreaReportsFieldText: true)))
      let area = try #require(
        host.accessibilityElements.compactMap { $0 as? NSAccessibilityElement }
          .first { $0.accessibilityLabel() == EditableTextDocument.fieldDescription })
      try #require(area.accessibilityPerformPress())
      try #require(host.actions == [clickAreaAction])
      try #require(host.actionMetadata == [EditableTextDocument.initialText])
      try #require(host.activeField == nil)

      // The field's label is tapped outside the area, which is only one text length wide.
      let editor = try host.beginEditing()
      try #require(host.actions == [clickAreaAction])
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())

      try #require(area.accessibilityPerformPress())

      #expect(host.actions == [clickAreaAction, clickAreaAction])
      #expect(host.actionMetadata == [EditableTextDocument.initialText, Self.composedText])
      #expect(host.errors.isEmpty)
    }

    @Test func resizingTheWindowKeepsCompositionWhenTheInputDisappears() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, resizeSwitchesFieldBranch: true)))
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      try #require(mirror.stringValue == EditableTextDocument.initialText)

      host.widenWindow()

      #expect(try host.component(EditableTextDocument.fieldID).isHidden)
      #expect(!(try host.component(EditableTextDocument.otherFieldBranchID)).isHidden)
      #expect(host.activeField == nil)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
      #expect(host.errors.isEmpty)
    }

    @Test func hidingAnInputThroughAnInvisibleAncestorEndsItsEdit() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(ancestorVisibilityFollowsWidth: true, labelsHaveFixedSize: true)))
      let originalSize = host.document.bounds.size
      let accessibleField = try host.idleTextFieldElement()
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())

      host.window.setContentSize(
        CGSize(width: CGFloat(EditableTextDocument.invisibleAncestorWidth), height: originalSize.height))
      host.document.layoutSubtreeIfNeeded()

      let input = try host.component(EditableTextDocument.fieldID)
      try #require(input.alphaValue > 0)
      try #require(input.selfAndSuperviews.dropFirst().contains { $0.alphaValue == 0 })
      #expect(host.activeField == nil)
      #expect(host.window.firstResponder !== editor)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
      #expect(!accessibleField.accessibilityPerformPress())
      #expect(host.activeField == nil)

      host.window.setContentSize(originalSize)
      host.document.layoutSubtreeIfNeeded()
      let reopened = try host.beginEditing()
      #expect(reopened.string == Self.composedText)
    }

    @Test func resizingAcrossTwoStateLayoutsMountsOneOutgoingTree() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            labelsHaveFixedSize: true, resizeSwitchesFieldBranch: true,
            hasStateLayoutOnTextLength: true, textLengthBranchThreshold: 4)))
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      try #require(editor.hasMarkedText())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      try #require(mirror.stringValue == EditableTextDocument.initialText)
      try #require(!(try host.component(EditableTextDocument.longTextBranchID)).isHidden)
      try #require(try host.component(EditableTextDocument.shortTextBranchID).isHidden)
      let field = try host.component(EditableTextDocument.fieldID)
      let originalSubviews = host.document.subviews
      let originalTree = try #require(originalSubviews.first { field.isDescendant(of: $0) })

      host.widenWindow()

      #expect(try host.component(EditableTextDocument.fieldID).isHidden)
      #expect(!(try host.component(EditableTextDocument.otherFieldBranchID)).isHidden)
      #expect(!(try host.component(EditableTextDocument.shortTextBranchID)).isHidden)
      #expect(try host.component(EditableTextDocument.longTextBranchID).isHidden)
      #expect(host.activeField == nil)
      #expect(try host.label(EditableTextDocument.mirrorLabelID).stringValue == Self.composedText)
      #expect(host.document.subviews.count <= originalSubviews.count + 1)
      #expect(!originalTree.isDescendant(of: host.document))
      #expect(host.errors.isEmpty)
    }

    @Test func undoAndRedoUpdateTheFieldLabelAndItsMirror() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()
      editor.replaceAllText(with: "edited")
      host.finishEvent()

      host.undo()

      #expect(editor.string == EditableTextDocument.initialText)
      #expect(fieldLabel.stringValue == EditableTextDocument.initialText)
      #expect(mirror.stringValue == EditableTextDocument.initialText)

      host.redo()

      #expect(editor.string == "edited")
      #expect(fieldLabel.stringValue == "edited")
      #expect(mirror.stringValue == "edited")
    }

    @Test func anUndoneEditIsTheTextTheReopenedFieldShows() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let editor = try host.beginEditing()
      editor.replaceAllText(with: "edited")
      host.finishEvent()
      host.undo()
      try host.click(host.label(EditableTextDocument.mirrorLabelID))

      _ = try host.beginEditing()

      #expect(try #require(host.activeField).stringValue == EditableTextDocument.initialText)
    }

    @Test func aClickOutsideTheFieldEndsEditingAndReachesItsTarget() throws {
      let mirrorClickAction = 80
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(mirrorClickAction: mirrorClickAction)))
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)
      editor.replaceAllText(with: "edited")

      try host.click(host.label(EditableTextDocument.mirrorLabelID))

      #expect(field.superview == nil)
      #expect(!fieldLabel.isHidden)
      #expect(host.actions == [mirrorClickAction])
    }

    /// AndroidX asks the top-most component first (`Component.onClick`), and a text input handles
    /// the click, so its clickable parent never sees it.
    @Test func aClickOnAnInputInAClickableParentOpensOnlyTheEditor() throws {
      let columnClickAction = 82
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(columnClickAction: columnClickAction)))

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField != nil)
      #expect(host.actions.isEmpty)
    }

    @Test func aClickBesideTheInputStillReachesItsClickableParent() throws {
      let columnClickAction = 82
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(columnClickAction: columnClickAction)))

      try host.click(host.label(EditableTextDocument.mirrorLabelID))

      #expect(host.activeField == nil)
      #expect(host.actions == [columnClickAction])
    }

    @Test func aClickInTheOpenEditorInAClickableParentRunsNoAction() throws {
      let columnClickAction = 82
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(columnClickAction: columnClickAction)))
      _ = try host.beginEditing()
      let field = try #require(host.activeField)

      try host.click(field)

      #expect(host.activeField === field)
      #expect(host.actions.isEmpty)
    }

    @Test func aDisabledInputInAClickableParentStillOpensItsEditorAndTakesTheClick() throws {
      let columnClickAction = 82
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(columnClickAction: columnClickAction, fieldIsDisabled: true)))

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField?.stringValue == EditableTextDocument.initialText)
      #expect(host.actions.isEmpty)
    }

    @Test func aClickOnAnInputInsideAnotherOpensOnlyTheInnerEditor() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(nestsFieldInOuterInput: true)))

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField?.stringValue == EditableTextDocument.initialText)
    }

    @Test func aDisabledInputKeepsItsEditorWhenAnEditRebuildsTheTree() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(hasStateLayoutOnTextLength: true, fieldIsDisabled: true)))
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)

      editor.replaceAllText(with: "")
      host.document.layoutSubtreeIfNeeded()

      #expect(host.activeField === field)
      #expect(host.window.firstResponder === editor)
    }

    @Test func aDisabledInputInsideAnotherStillOpensItsOwnEditor() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldIsDisabled: true, nestsFieldInOuterInput: true)))

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField?.stringValue == EditableTextDocument.initialText)
    }

    @Test func aClickOnTheOuterInputBesideTheInnerOneOpensTheOuterEditor() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(nestsFieldInOuterInput: true)))
      let outer = try host.component(EditableTextDocument.outerFieldID)
      let inner = try host.component(EditableTextDocument.fieldID)
      let besideInner = NSPoint(x: outer.bounds.maxX - 1, y: outer.bounds.midY)
      #expect(!outer.convert(inner.bounds, from: inner).contains(besideInner))

      try host.click(outer, at: besideInner)

      #expect(host.activeField?.stringValue == EditableTextDocument.outerText)
    }

    @Test func aClickOnAnInputUnderADocumentClickAreaRunsTheAreaAndOpensTheEditor() throws {
      let clickAreaAction = 83
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(documentClickAreaAction: clickAreaAction)))

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.actions == [clickAreaAction])
      #expect(host.activeField != nil)
    }

    @Test func reopeningTheFieldStartsANewEditorWithTheEditedText() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let firstEditor = try host.beginEditing()
      let firstField = try #require(host.activeField)
      firstEditor.replaceAllText(with: "edited")
      try host.click(host.label(EditableTextDocument.mirrorLabelID))

      _ = try host.beginEditing()

      let reopenedField = try #require(host.activeField)
      #expect(reopenedField !== firstField)
      #expect(reopenedField.stringValue == "edited")
    }

    @Test func returnEndsEditingAndKeepsTheEditedText() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let editor = try host.beginEditing()
      editor.replaceAllText(with: "edited")

      editor.insertNewline(nil)

      #expect(host.activeField == nil)
      #expect(!fieldLabel.isHidden)
      #expect(fieldLabel.stringValue == "edited")
    }

    @Test func resigningFirstResponderRemovesTheField() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      _ = try host.beginEditing()
      let field = try #require(host.activeField)

      #expect(host.window.makeFirstResponder(nil))

      #expect(field.superview == nil)
      #expect(host.activeField == nil)
    }

    /// AndroidX commits the editor's text when the field loses focus or a press lands outside it
    /// (`AndroidTextInputSupport.dismiss(true)`), so text an input method is composing is kept.
    @Test func focusLossKeepsTheTextAnInputMethodIsComposing() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      #expect(editor.hasMarkedText())

      #expect(host.window.makeFirstResponder(nil))
      host.finishEvent()

      #expect(host.activeField == nil)
      #expect(mirror.stringValue == Self.composedText)
    }

    @Test func aClickOutsideKeepsTheTextAnInputMethodIsComposing() throws {
      let mirrorClickAction = 80
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(mirrorClickAction: mirrorClickAction)))
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      #expect(editor.hasMarkedText())

      try host.click(mirror)
      host.finishEvent()

      #expect(host.activeField == nil)
      #expect(mirror.stringValue == Self.composedText)
      #expect(host.actions == [mirrorClickAction])
    }

    @Test func committingTheCompositionAdmitsItsText() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()
      editor.composeOverAllText(Self.composedText)
      #expect(mirror.stringValue == EditableTextDocument.initialText)

      editor.unmarkText()
      host.finishEvent()

      #expect(editor.string == Self.composedText)
      #expect(mirror.stringValue == Self.composedText)
    }

    @Test func showingTheWindowLeavesTheFieldIdle() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())

      #expect(host.activeField == nil)
      #expect(!(try host.label(EditableTextDocument.fieldLabelID).isHidden))
      #expect(host.errors.isEmpty)
    }

    @Test func theKeyViewLoopReachesTheFieldAndStartsEditing() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())

      host.window.selectNextKeyView(nil)

      let field = try #require(host.activeField)
      #expect(field.stringValue == EditableTextDocument.initialText)
      #expect(host.window.firstResponder === field.currentEditor())
    }

    @Test func voiceOverReadsTheIdleFieldAsOneTextField() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      // With no accessibility client in the test process, AppKit reports labels as non-elements.
      for label in [fieldLabel, mirror] { label.setAccessibilityElement(true) }

      let element = try host.idleTextFieldElement()

      #expect(element.accessibilityValue() as? String == EditableTextDocument.initialText)
      #expect(host.activeField == nil)
      #expect(!host.accessibilityElements.contains { $0 === fieldLabel })
      #expect(host.accessibilityElements.contains { $0 === mirror })
    }

    @Test(arguments: [true, false])
    func theIdleFieldReportsTheInputsEnabledSemantics(isEnabled: Bool) throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(fieldSemanticsMode: NativeSwiftAccessibilityMode.set, fieldIsDisabled: !isEnabled)))

      let element = try host.idleTextFieldElement()

      #expect(element.isAccessibilityEnabled() == isEnabled)
    }

    @Test func anAccessibilityPressOpensADisabledInputsEditor() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(fieldSemanticsMode: NativeSwiftAccessibilityMode.set, fieldIsDisabled: true)))
      let element = try host.idleTextFieldElement()

      #expect(element.accessibilityPerformPress())

      #expect(host.activeField != nil)
    }

    @Test func theIdleFieldOfAnInputWithoutSemanticsIsEnabled() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())

      let element = try host.idleTextFieldElement()

      #expect(element.isAccessibilityEnabled())
    }

    /// The semantics an input can carry, each published read-only as a semantic element.
    enum InputSemantics: CaseIterable {
      case describedAndEnabled, describedAndDisabled, mergedWithoutDescription

      var options: EditableTextDocument.Options {
        switch self {
        case .describedAndEnabled:
          .init(fieldSemanticsMode: NativeSwiftAccessibilityMode.set)
        case .describedAndDisabled:
          .init(fieldSemanticsMode: NativeSwiftAccessibilityMode.set, fieldIsDisabled: true)
        case .mergedWithoutDescription:
          .init(
            fieldSemanticsMode: NativeSwiftAccessibilityMode.merge,
            fieldSemanticsAreDescribed: false)
        }
      }

      /// Whether the semantic element's label is the input's text, which the field announces as
      /// its value instead.
      var labelIsTheFieldsText: Bool { self == .mergedWithoutDescription }
    }

    @Test(arguments: InputSemantics.allCases)
    func theIdleFieldKeepsTheAttributesOfTheSemanticElementItReplaces(
      semantics: InputSemantics
    ) throws {
      let document = EditableTextDocument.data(semantics.options)
      let editable = try AppKitTextInputHost(document)
      let readOnly = try AppKitTextInputHost(document, editable: false)

      let field = try editable.idleTextFieldElement()
      let semantic = try readOnly.semanticElement(ofComponent: EditableTextDocument.fieldID)

      #expect(field.accessibilityRole() == .textField)
      #expect(field.accessibilityValue() as? String == EditableTextDocument.initialText)
      #expect(
        field.accessibilityLabel()
          == (semantics.labelIsTheFieldsText ? nil : semantic.accessibilityLabel()))
      #expect(field.isAccessibilityEnabled() == semantic.isAccessibilityEnabled())
      #expect(field.isAccessibilityFocused() == semantic.isAccessibilityFocused())
      #expect(field.isAccessibilityElement() == semantic.isAccessibilityElement())
      #expect(field.accessibilityIdentifier() == semantic.accessibilityIdentifier())
      #expect(field.accessibilityFrame() == semantic.accessibilityFrame())
      #expect(field.accessibilityParent() as AnyObject === editable.document)
      #expect(semantic.accessibilityParent() as AnyObject === readOnly.document)
    }

    @Test func theIdleFieldDescribesTheDocumentsRoleAndStaysATextField() throws {
      let document = EditableTextDocument.data(
        .init(fieldSemanticsRole: NativeSwiftAccessibilityRole.button))
      let editable = try AppKitTextInputHost(document)
      let readOnly = try AppKitTextInputHost(document, editable: false)

      let field = try editable.idleTextFieldElement()
      let semantic = try readOnly.semanticElement(ofComponent: EditableTextDocument.fieldID)

      let semanticRole = try #require(semantic.accessibilityRole())
      #expect(field.accessibilityRole() == .textField)
      #expect(
        field.accessibilityRoleDescription()
          == semanticRole.description(with: semantic.accessibilitySubrole()))
    }

    @Test(arguments: InputSemantics.allCases)
    func theOpenEditorAnnouncesWhatTheIdleFieldDid(semantics: InputSemantics) throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data(semantics.options))
      let idle = try host.idleTextFieldElement()
      let announced = AnnouncedAttributes(idle)

      _ = try host.beginEditing()

      #expect(AnnouncedAttributes(try #require(host.activeField)) == announced)
    }

    @Test func theOpenEditorKeepsItsAttributesWhenAnEditRebuildsTheTree() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            hasStateLayoutOnTextLength: true,
            fieldSemanticsMode: NativeSwiftAccessibilityMode.set)))
      let announced = AnnouncedAttributes(try host.idleTextFieldElement())
      let editor = try host.beginEditing()

      editor.replaceAllText(with: "")
      host.document.layoutSubtreeIfNeeded()

      #expect(AnnouncedAttributes(try #require(host.activeField)) == announced)
    }

    @Test func theOpenEditorKeepsItsAttributesAfterARefusedEdit() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, fieldSemanticsMode: NativeSwiftAccessibilityMode.set)),
        executionLimits: LimitBelowALongEdit.textBytes.executionLimits())
      let announced = AnnouncedAttributes(try host.idleTextFieldElement())
      let editor = try host.beginEditing()

      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      #expect(!host.errors.isEmpty)
      #expect(AnnouncedAttributes(try #require(host.activeField)) == announced)
    }

    @Test func aMergedInputWithoutADescriptionDoesNotAnnounceItsTextAsTheLabel() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(InputSemantics.mergedWithoutDescription.options))
      let idle = try host.idleTextFieldElement()
      #expect(idle.accessibilityLabel() == nil)
      let editor = try host.beginEditing()

      editor.replaceAllText(with: "typed")

      let field = try #require(host.activeField)
      #expect(field.accessibilityValue() as? String == "typed")
      #expect(field.accessibilityLabel() == nil)
    }

    @Test func aMergedInputAnnouncesItsOtherContentAsTheLabel() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            hasFieldCaption: true, fieldSemanticsMode: NativeSwiftAccessibilityMode.merge,
            fieldSemanticsAreDescribed: false)))

      let idle = try host.idleTextFieldElement()

      #expect(idle.accessibilityLabel() == EditableTextDocument.fieldCaptionText)
    }

    @Test func aMergedInputAnnouncesItsBoundLabelsDescription() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            fieldSemanticsMode: NativeSwiftAccessibilityMode.merge,
            fieldSemanticsAreDescribed: false, fieldLabelIsDescribed: true)))
      #expect(
        try host.idleTextFieldElement().accessibilityLabel()
          == EditableTextDocument.fieldLabelDescription)

      _ = try host.beginEditing()

      #expect(
        try #require(host.activeField).accessibilityLabel()
          == EditableTextDocument.fieldLabelDescription)
    }

    @Test func voiceOverReadsTheBoundLabelsDescriptionAfterTheField() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldLabelIsDescribed: true)))
      let field = try host.idleTextFieldElement()

      let labelElement = try host.semanticElement(ofComponent: EditableTextDocument.fieldLabelID)

      #expect(
        labelElement.accessibilityLabel()?.contains(EditableTextDocument.fieldLabelDescription)
          == true)
      let fieldIndex = try #require(host.accessibilityElements.firstIndex { $0 === field })
      let labelIndex = try #require(host.accessibilityElements.firstIndex { $0 === labelElement })
      #expect(fieldIndex < labelIndex)
    }

    @Test func theOpenEditorOfADisabledInputReportsItEnabledAsItAcceptsTyping() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(InputSemantics.describedAndDisabled.options))
      #expect(try !host.idleTextFieldElement().isAccessibilityEnabled())

      _ = try host.beginEditing()

      #expect(try #require(host.activeField).isAccessibilityEnabled())
    }

    /// What VoiceOver announces about a text field besides its value.
    struct AnnouncedAttributes: Equatable {
      let label: String?
      let identifier: String?
      let roleDescription: String?

      init(_ element: NSObject & NSAccessibilityProtocol) {
        label = element.accessibilityLabel()
        identifier = element.accessibilityIdentifier()
        roleDescription = element.accessibilityRoleDescription()
      }
    }

    @Test func anAccessibilityPressStartsEditing() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let element = try host.idleTextFieldElement()

      #expect(element.accessibilityPerformPress())

      let field = try #require(host.activeField)
      #expect(host.window.firstResponder === field.currentEditor())
      #expect(host.accessibilityElements.contains { $0 === field })
      #expect(!host.accessibilityElements.contains { $0 === element })
    }

    @Test func accessibilityFocusStartsEditing() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let element = try host.idleTextFieldElement()

      element.setAccessibilityFocused(true)

      let field = try #require(host.activeField)
      #expect(host.window.firstResponder === field.currentEditor())
    }

    @Test func voiceOverReadsTheInputsOtherContentAfterTheField() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data(.init(hasFieldCaption: true)))
      let caption = try host.label(EditableTextDocument.fieldCaptionLabelID)
      caption.setAccessibilityElement(true)

      let element = try host.idleTextFieldElement()

      let fieldIndex = try #require(host.accessibilityElements.firstIndex { $0 === element })
      let captionIndex = try #require(host.accessibilityElements.firstIndex { $0 === caption })
      #expect(fieldIndex < captionIndex)
    }

    @Test func semanticsThatHideDescendantsLeaveOnlyTheDescribedField() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            hasFieldCaption: true,
            fieldSemanticsMode: NativeSwiftAccessibilityMode.clearAndSet)))
      let caption = try host.label(EditableTextDocument.fieldCaptionLabelID)
      caption.setAccessibilityElement(true)

      let element = try host.idleTextFieldElement()

      #expect(element.accessibilityLabel() == EditableTextDocument.fieldDescription)
      #expect(!host.accessibilityElements.contains { $0 === caption })
    }

    @Test func focusThatCannotOpenAnEditorIsRefusedAndReported() throws {
      let textBytesForOneCopy = EditableTextDocument.initialText.utf8.count
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldHasLabel: false)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: textBytesForOneCopy))
      let input = try host.component(EditableTextDocument.fieldID)
      let errorsBeforeFocus = host.errors.count

      host.window.selectNextKeyView(nil)

      #expect(host.activeField == nil)
      #expect(host.window.firstResponder !== input)
      #expect(host.errors.count == errorsBeforeFocus + 1)
    }

    /// AndroidX plays a document whose input holds text a single-line editor cannot take; only
    /// opening the editor on it fails.
    @Test func anInputHoldingTwoLinesPlaysButRefusesToOpenItsEditor() throws {
      let twoLines = "line one\nline two"
      let host = try AppKitTextInputHost(EditableTextDocument.data(.init(fieldText: twoLines)))
      let errorsBeforeTheClick = host.errors.count

      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField == nil)
      #expect(host.errors.count == errorsBeforeTheClick + 1)
    }

    @Test func anInputWithItsOwnClickKeepsItForKeyboardAndVoiceOver() throws {
      let fieldClickAction = 81
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldClickAction: fieldClickAction)))

      host.window.selectNextKeyView(nil)
      try host.click(host.label(EditableTextDocument.fieldLabelID))

      #expect(host.activeField == nil)
      #expect(!host.accessibilityElements.contains { $0.accessibilityRole() == .textField })
      #expect(host.actions == [fieldClickAction])
    }

    @Test func aClickInTheFieldPaddingKeepsTheEditorAndCaret() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let input = try host.component(EditableTextDocument.fieldID)
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)
      let caret = NSRange(location: 2, length: 0)
      editor.setSelectedRange(caret)
      let paddingInset: CGFloat = 1
      let padding = NSPoint(x: input.bounds.maxX - paddingInset, y: input.bounds.midY)
      #expect(!field.frame.contains(padding))

      try host.click(input, at: padding)

      #expect(host.activeField === field)
      #expect(host.window.firstResponder === editor)
      #expect(editor.selectedRange() == caret)
    }

    @Test func aPressOnAComponentDrawnOverTheInputEndsEditingAndReachesIt() throws {
      let overlayClickAction = 82
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(overlayClickAction: overlayClickAction)))
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)
      _ = try host.beginEditing()
      let field = try #require(host.activeField)

      try host.click(host.component(EditableTextDocument.overlayBoxID))

      #expect(field.superview == nil)
      #expect(!fieldLabel.isHidden)
      #expect(host.actions == [overlayClickAction])
    }

    @Test func aDirectFocusRequestLeavesOpeningTheEditorToAClick() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let input = try host.component(EditableTextDocument.fieldID)

      // When the view refuses, AppKit makes the window first responder and still returns true.
      _ = host.window.makeFirstResponder(input)

      #expect(host.activeField == nil)
      #expect(host.window.firstResponder !== input)
    }

    @Test func voiceOverKeepsTheEditedFieldUnderAnAncestorThatHidesDescendants() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(columnSemanticsMode: NativeSwiftAccessibilityMode.clearAndSet)))

      _ = try host.beginEditing()

      let field = try #require(host.activeField)
      #expect(host.accessibilityElements.contains { $0 === field })
    }

    @Test func tabAndShiftTabMoveEditingAlongTheKeyViewLoop() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data(.init(hasSecondField: true)))
      _ = try host.beginEditing()

      try host.pressTab()

      let second = try #require(host.activeField)
      #expect(second.stringValue == EditableTextDocument.secondFieldInitialText)
      #expect(host.window.firstResponder === second.currentEditor())

      try host.pressShiftTab()

      let first = try #require(host.activeField)
      #expect(first.stringValue == EditableTextDocument.initialText)
      #expect(host.window.firstResponder === first.currentEditor())
    }

    /// Edits that switch the sibling StateLayout, which rebuilds both inputs' views, each time.
    @Test(arguments: [[""], ["", "retyped"]])
    func tabAndShiftTabMoveEditingOnAfterStateLayoutRebuilds(edits: [String]) throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, hasStateLayoutOnTextLength: true, hasSecondField: true)))
      let editor = try host.beginEditing()
      for edit in edits {
        editor.replaceAllText(with: edit)
        host.document.layoutSubtreeIfNeeded()
        host.finishEvent()
      }

      try host.pressTab()

      let second = try #require(host.activeField)
      #expect(second.stringValue == EditableTextDocument.secondFieldInitialText)
      #expect(host.window.firstResponder === second.currentEditor())

      try host.pressShiftTab()

      let first = try #require(host.activeField)
      #expect(first.stringValue == edits.last)
      #expect(host.window.firstResponder === first.currentEditor())
    }

    @Test func tabFromAnInputOutsideTheKeyViewLoopKeepsEditingIt() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let editor = try host.beginEditing()
      editor.replaceAllText(with: "typed")
      host.finishEvent()
      let field = try #require(host.activeField)
      let caret = NSRange(location: 2, length: 0)
      editor.setSelectedRange(caret)
      try #require(editor.undoManager?.canUndo == true)
      host.removeKeyViewLoop()

      try host.pressTab()
      host.finishEvent()

      #expect(host.activeField === field)
      #expect(host.window.firstResponder === editor)
      #expect(editor.selectedRange() == caret)
      #expect(editor.undoManager?.canUndo == true)
    }

    @Test func anEditPastTheStringLimitIsReportedAndKeepsTheAdmittedText() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()

      editor.replaceAllText(
        with: String(repeating: "a", count: NativeSwiftDocumentDecoder.maximumStringBytes + 1))

      #expect(host.errors.count == 1)
      #expect(editor.string == EditableTextDocument.initialText)
      #expect(mirror.stringValue == EditableTextDocument.initialText)
    }

    @Test func aStateLayoutRebuildKeepsTheActiveEditorAndItsSelection() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, hasStateLayoutOnTextLength: true)))
      let retyped = "retyped"
      let labelBeforeRebuild = try host.label(EditableTextDocument.fieldLabelID)
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)

      editor.replaceAllText(with: "")
      host.document.layoutSubtreeIfNeeded()

      let rebuiltLabel = try host.label(EditableTextDocument.fieldLabelID)
      #expect(rebuiltLabel !== labelBeforeRebuild)
      #expect(rebuiltLabel.isHidden)
      #expect(host.window.firstResponder === editor)
      #expect(field.currentEditor() === editor)
      #expect(editor.selectedRange() == NSRange(location: 0, length: 0))

      editor.replaceAllText(with: retyped)

      #expect(host.window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: retyped.utf16.count, length: 0))
    }

    /// An execution limit that admits the initial text in both labels but not `longEdit`.
    enum LimitBelowALongEdit: CaseIterable {
      case textBytes, frameWork

      static let longEdit = String(repeating: "abc", count: 4)
      static let document = EditableTextDocument.data(.init(labelsHaveFixedSize: true))

      func executionLimits() throws -> RemoteComposeNativeExecutionLimits {
        let labelsShowingTheText = 2
        let textBytesShortOfTheLongEdit = labelsShowingTheText * Self.longEdit.utf8.count - 1
        return try RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: self == .textBytes ? textBytesShortOfTheLongEdit : nil,
          maximumFrameWork: self == .frameWork ? Self.initialFrameWork() : nil)
      }

      /// The frame work the player charges for `document` as it opens, with `initialText`.
      private static func initialFrameWork() throws -> Int {
        let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()
        let report = try NativeMacPolicy.evaluate(
          snapshot, compatibility: .compatible, executionLimits: .init())
        return report.budget.work
      }
    }

    @Test(arguments: LimitBelowALongEdit.allCases)
    func aRejectedEditLeavesTheDocumentForTheNextEdit(limit: LimitBelowALongEdit) throws {
      let host = try AppKitTextInputHost(
        LimitBelowALongEdit.document, executionLimits: limit.executionLimits())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()

      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      #expect(host.errors.count == 1)
      #expect(editor.string == EditableTextDocument.initialText)
      #expect(mirror.stringValue == EditableTextDocument.initialText)

      editor.replaceAllText(with: "edited")

      #expect(mirror.stringValue == "edited")
    }

    @Test(arguments: LimitBelowALongEdit.allCases)
    func undoAndRedoAfterARejectedEditKeepTheAdmittedText(limit: LimitBelowALongEdit) throws {
      let host = try AppKitTextInputHost(
        LimitBelowALongEdit.document, executionLimits: limit.executionLimits())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let editor = try host.beginEditing()
      editor.replaceAllText(with: "ab")
      host.finishEvent()
      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)
      host.finishEvent()

      host.undo()
      host.redo()

      #expect(host.errors.count == 1)
      #expect(editor.string == "ab")
      #expect(mirror.stringValue == "ab")
    }

    @Test(arguments: LimitBelowALongEdit.allCases)
    func aRejectedEditLeavesTheAdmittedTextInTheDocument(limit: LimitBelowALongEdit) throws {
      let host = try AppKitTextInputHost(
        LimitBelowALongEdit.document, executionLimits: limit.executionLimits())
      let editor = try host.beginEditing()
      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      #expect(host.window.makeFirstResponder(nil))

      let element = try host.idleTextFieldElement()
      #expect(element.accessibilityValue() as? String == EditableTextDocument.initialText)
      #expect(try host.beginEditing().string == EditableTextDocument.initialText)
    }

    /// AndroidX starts editing from the input's own click (`TextInputLayout.onClick`) whatever its
    /// text component shows, so a GONE bound CoreText does not stop the visible input.
    @Test func anInputWhoseBoundLabelIsGoneStillEdits() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldLabelIsGone: true)))
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)

      let input = try host.component(EditableTextDocument.fieldID)

      try host.click(input)
      let field = try #require(host.activeField)
      let editor = try #require(field.currentEditor() as? NSTextView)
      editor.replaceAllText(with: "edited")

      #expect(host.activeField === field)
      #expect(field.frame == input.bounds)
      #expect(mirror.stringValue == "edited")
    }

    @Test func anEditorWithoutALabelCountsItsTextAgainstTheStringLimit() throws {
      let mirrorAndEditor = 2
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(fieldHasLabel: false)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: mirrorAndEditor * LimitBelowALongEdit.longEdit.utf8.count - 1))
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      try host.click(host.component(EditableTextDocument.fieldID))
      let editor = try #require(host.activeField?.currentEditor() as? NSTextView)

      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      #expect(host.errors.count == 1)
      #expect(mirror.stringValue == EditableTextDocument.initialText)
    }

    /// A refused frame leaves no trace: a document action that copied the refused text before the
    /// limit check must not hand it to the host on the next click.
    @Test func aClickAfterARejectedEditReportsTheAdmittedText() throws {
      let labelsShowingTheText = 3
      let mirrorClickAction = 80
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(
            labelsHaveFixedSize: true, mirrorClickAction: mirrorClickAction,
            copiesTextEachFrameAndBindsGeometry: true, mirrorClickReportsCopy: true)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: labelsShowingTheText * LimitBelowALongEdit.longEdit.utf8.count - 1))
      let editor = try host.beginEditing()
      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      try host.click(host.label(EditableTextDocument.mirrorLabelID))

      #expect(host.errors.count == 1)
      #expect(host.actionMetadata == [EditableTextDocument.initialText])
    }

    @Test func aFrameRefinedAfterARejectedEditShowsTheAdmittedText() throws {
      let labelsShowingTheText = 3
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(
          .init(labelsHaveFixedSize: true, copiesTextEachFrameAndBindsGeometry: true)),
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumTextBytes: labelsShowingTheText * LimitBelowALongEdit.longEdit.utf8.count - 1))
      let copy = try host.label(EditableTextDocument.copyLabelID)
      let editor = try host.beginEditing()
      editor.replaceAllText(with: LimitBelowALongEdit.longEdit)

      host.widenWindow()

      #expect(host.errors.count == 1)
      #expect(copy.stringValue == EditableTextDocument.initialText)
    }

    @Test func anEditOfFixedSizeLabelsLeavesTheSiblingLayoutAlone() throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(labelsHaveFixedSize: true)))
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let sibling = try host.component(EditableTextDocument.siblingBoxID)
      let siblingFrameBeforeEdit = sibling.frame
      let editor = try host.beginEditing()

      editor.replaceAllText(with: "")

      host.document.layoutSubtreeIfNeeded()
      #expect(mirror.stringValue == "")
      #expect(sibling.frame == siblingFrameBeforeEdit)
    }

    @Test func anEditOfIntrinsicSizeLabelsReflowsTheSibling() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data())
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let sibling = try host.component(EditableTextDocument.siblingBoxID)
      let siblingFrameBeforeEdit = sibling.frame
      let editor = try host.beginEditing()

      editor.replaceAllText(with: "")

      #expect(mirror.stringValue == "")
      #expect(sibling.needsLayout)
      host.document.layoutSubtreeIfNeeded()
      #expect(sibling.frame != siblingFrameBeforeEdit)
    }

    @Test(arguments: [true, false])
    func editsKeepTheEditorAndCaretWhateverTheLabelSize(labelsHaveFixedSize: Bool) throws {
      let host = try AppKitTextInputHost(
        EditableTextDocument.data(.init(labelsHaveFixedSize: labelsHaveFixedSize)))
      let mirror = try host.label(EditableTextDocument.mirrorLabelID)
      let retyped = "retyped"
      let editor = try host.beginEditing()
      let field = try #require(host.activeField)

      editor.replaceAllText(with: "")
      host.document.layoutSubtreeIfNeeded()
      editor.replaceAllText(with: retyped)

      #expect(mirror.stringValue == retyped)
      #expect(field.currentEditor() === editor)
      #expect(host.window.firstResponder === editor)
      #expect(editor.selectedRange() == NSRange(location: retyped.utf16.count, length: 0))
    }

    @Test func aReadOnlyHostShowsTheTextWithoutEnteringEditMode() throws {
      let host = try AppKitTextInputHost(EditableTextDocument.data(), editable: false)
      let fieldLabel = try host.label(EditableTextDocument.fieldLabelID)

      try host.click(fieldLabel)

      #expect(host.activeField == nil)
      #expect(!fieldLabel.isHidden)
      #expect(fieldLabel.stringValue == EditableTextDocument.initialText)
    }
  }
#endif
