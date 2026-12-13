#if canImport(UIKit)
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// How VoiceOver, taps and component actions reach an input: inputs without a bound label,
  /// merged semantics, the field's announced semantics, and composed text an action reads.
  extension NativeUIKitTextInputTests {
    // MARK: Inputs without a bound label

    @Test func aTapOnAnInputWithoutABoundLabelOpensAFieldOverTheInput() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }
      let input = try textInput(in: document)

      document.handleTap(at: try pointInRoot(center(of: input), of: input, in: document))

      let editor = try await openField(in: document)
      #expect(editor.superview === input)
      #expect(editor.frame == input.bounds)
      #expect(editor.text == Document.initialText)
    }

    @Test func anEditInAnInputWithoutABoundLabelReachesTheDocument() async throws {
      let (view, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      let editor = try await openField(in: document)

      type("typed", into: editor)

      try await waitUntil("the mirror shows the draft") {
        (try? mirror(in: mountedDocument(in: view)).text) == "typed"
      }
    }

    // MARK: Merged semantics

    @Test func activatingAMergedBoxOpensTheEditorOfTheInputInside() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingACaption))
      defer { window.isHidden = true }
      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())

      let editor = try await openField(in: document)
      #expect(try label(in: document).isHidden)
      #expect(readingOrder(of: document).contains { $0 === editor })
    }

    @Test func activatingADescribedBoxThatDoesNotMergeOpensNoEditor() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.describedWithoutMerging))
      defer { window.isHidden = true }

      let described = try mergedBoxElement(in: document)

      #expect(!described.accessibilityActivate())
    }

    @Test func aMergedBoxWhoseOnlyContentIsAnEmptyInputIsReachableAndOpensIt() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingAnEmptyInput))
      defer { window.isHidden = true }

      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())
      _ = try await openField(in: document)
    }

    @Test func withEditingOffAnUnlabelledMergedBoxAroundAnInputIsNotAnElement() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingAnEmptyInput))
      defer { window.isHidden = true }

      view.allowsDocumentTextEditing = false

      #expect(
        !readingOrder(of: document).contains {
          ($0 as? UIAccessibilityElement)?.accessibilityIdentifier?
            .hasSuffix("-\(Document.mergedBoxID)") == true
        })
    }

    @Test func activatingAMergedBoxSkipsAnInputInsideAGoneBox() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingAGoneInputLast))
      defer { window.isHidden = true }

      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())
      let editor = try await openField(in: document)
      #expect(editor.text == Document.initialText)
    }

    @Test func activatingAMergedBoxOpensItsLastInputAsAndroidXOffersItTheClickFirst() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingAnotherInputFirst))
      defer { window.isHidden = true }
      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())

      let editor = try await openField(in: document)
      #expect(editor.text == Document.initialText)
    }

    @Test func activatingAMergedBoxWhoseTopMostContentHasATapRunsItsActionNotTheInput() async throws
    {
      let (view, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingBetweenTwoClickableBoxes))
      defer { window.isHidden = true }
      var taps = 0
      view.onInputApplied = { input in
        if case .gesture(.tap, _, _) = input { taps += 1 }
      }
      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())

      try await waitUntil("the click is applied") { taps == 1 }
      #expect(try !label(in: document).isHidden)
    }

    @Test func activatingAMergedClickableBoxOpensTheInputInsteadOfItsClick() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingIntoAClickableBox))
      defer { window.isHidden = true }
      var boxTaps = 0
      view.onInputApplied = { input in
        if case .gesture(.tap, Document.mergedBoxID, _) = input { boxTaps += 1 }
      }
      let merged = try mergedBoxElement(in: document)

      #expect(merged.accessibilityActivate())

      _ = try await openField(in: document)
      try await waitUntil("the queue is idle") { !view.hasOutstandingInput }
      #expect(boxTaps == 0)
    }

    @Test func theFieldOpenInsideAMergedBoxIsInTheReadingOrder() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingACaption))
      defer { window.isHidden = true }
      #expect(!readingOrder(of: document).contains { $0 is UITextField })

      let editor = try await startEditing(document, on: label(in: document))

      #expect(readingOrder(of: document).contains { $0 === editor })
    }

    @Test func theOpenFieldStaysInTheReadingOrderUnderMergedSemantics() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(mode: NativeSwiftAccessibilityMode.merge))
      defer { window.isHidden = true }
      let label = try label(in: document)
      #expect(!readingOrder(of: document).contains { $0 === label })

      let editor = try await startEditing(document, on: label)

      #expect(readingOrder(of: document).contains { $0 === editor })
    }

    // MARK: Announced semantics

    @Test func theIdleInputAnnouncesItsDescriptionWithItsTextAsTheValue() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(mode: NativeSwiftAccessibilityMode.merge))
      defer { window.isHidden = true }

      let element = try idleElement(in: document)

      #expect(element.accessibilityLabel == Document.inputDescription)
      #expect(element.accessibilityValue == Document.initialText)
      #expect(!element.accessibilityTraits.contains(.notEnabled))
      #expect(!readingOrder(of: document).contains { $0 === (try? label(in: document)) })
    }

    @Test func theIdleInputStandsInForItsBoundLabelInTheReadingOrder() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(mode: NativeSwiftAccessibilityMode.set))
      defer { window.isHidden = true }

      let idle = try idleElement(in: document)
      let label = try label(in: document)

      let order = readingOrder(of: document)

      #expect(order.contains { $0 === idle })
      #expect(!order.contains { $0 === label })
    }

    @Test func theOpenFieldAnnouncesWhatTheIdleInputDid() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(mode: NativeSwiftAccessibilityMode.merge))
      defer { window.isHidden = true }
      let idleLabel = try idleElement(in: document).accessibilityLabel

      let editor = try await startEditing(document, on: label(in: document))

      #expect(editor.accessibilityLabel == idleLabel)
      #expect(editor.accessibilityLabel == Document.inputDescription)
    }

    @Test func theOpenFieldAnnouncesADescriptionTheHostChangesWhileEditing() async throws {
      let changedDescription = "Full name"
      let (view, window, document) = try await openEditable(
        data: Document.describedInput(mode: NativeSwiftAccessibilityMode.merge))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      #expect(editor.accessibilityLabel == Document.inputDescription)

      #expect(await view.setString(changedDescription, for: Document.inputDescriptionName))

      try await waitUntil("the field announces the new description") {
        editor.accessibilityLabel == changedDescription
      }
    }

    @Test func theIdleInputAnnouncesTheRoleItsSemanticsGive() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(
          mode: NativeSwiftAccessibilityMode.set, role: NativeSwiftAccessibilityRole.button))
      defer { window.isHidden = true }

      let element = try idleElement(in: document)

      #expect(element.accessibilityTraits.contains(.button))
    }

    @Test func aDisabledInputIsAnnouncedDisabledYetOpensAnEnabledField() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(
          mode: NativeSwiftAccessibilityMode.merge, isEnabled: false))
      defer { window.isHidden = true }
      let element = try idleElement(in: document)
      #expect(element.accessibilityTraits.contains(.notEnabled))

      #expect(element.accessibilityActivate())

      let editor = try await openField(in: document)
      #expect(!editor.accessibilityTraits.contains(.notEnabled))
      #expect(editor.isEnabled)
    }

    @Test func aTapOpensTheEditorOfADisabledInput() async throws {
      let (_, window, document) = try await openEditable(
        data: Document.describedInput(
          mode: NativeSwiftAccessibilityMode.merge, isEnabled: false))
      defer { window.isHidden = true }

      let editor = try await startEditing(document, on: label(in: document))

      #expect(editor.isFirstResponder)
    }

    @Test func activatingAnotherInputMovesTheEditorAndKeepsTheFirstDraft() async throws {
      let (_, window, document) = try await openEditable(data: Document.twoInputs())
      defer { window.isHidden = true }
      let firstLabel = try label(in: document)
      let secondLabel = try #require(
        textLabel(in: document, componentID: Document.secondLabelComponentID))
      let firstEditor = try await startEditing(document, on: firstLabel)
      firstEditor.text = "first draft"

      #expect(
        try idleElement(in: document, inputID: Document.secondInputComponentID)
          .accessibilityActivate())

      try await waitUntil("the editor opens over the second input") { secondLabel.isHidden }
      let fields = descendants(of: document).compactMap { $0 as? UITextField }
      #expect(fields.count == 1)
      #expect(fields.first?.text == Document.secondInitialText)
      try await waitUntil("the first input's draft reaches the document") {
        !firstLabel.isHidden && firstLabel.text == "first draft"
      }
    }

    // MARK: VoiceOver cursor

    @Test func openingTheEditorMovesVoiceOverToTheField() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let voiceOver = RecordedVoiceOver(focusedElement: nil)
      view.textEditor.voiceOver = voiceOver.access

      let editor = try await startEditing(document, on: label(in: document))

      #expect(voiceOver.layoutChangeTargets.contains { $0 === editor })
    }

    @Test func returnOnTheFieldVoiceOverIsOnMovesVoiceOverToTheIdleInput() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      _ = editor.delegate?.textFieldShouldReturn?(editor)
      try await waitUntilRemoved(editor)

      let idle = try idleElement(in: document)
      #expect(voiceOver.layoutChangeTargets.count == 1)
      #expect(voiceOver.layoutChangeTargets.first === idle)
    }

    @Test func closingAMergedFieldReturnsVoiceOverToItsPublishedParent() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInBox(.mergingACaption))
      defer { window.isHidden = true }
      let merged = try mergedBoxElement(in: document)
      #expect(merged.accessibilityActivate())
      let editor = try await openField(in: document)
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      _ = editor.delegate?.textFieldShouldReturn?(editor)
      try await waitUntilRemoved(editor)

      let cursorTarget = try #require(voiceOver.layoutChangeTargets.first)
      #expect(readingOrder(of: document).contains { $0 === merged })
      #expect(readingOrder(of: document).contains { $0 === cursorTarget })
      #expect(cursorTarget === merged)
    }

    @Test func editingEndedWithoutReturnMovesVoiceOverStillOnTheFieldToTheIdleInput() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      editor.delegate?.textFieldDidEndEditing?(editor)
      try await waitUntilRemoved(editor)

      let idle = try idleElement(in: document)
      #expect(voiceOver.layoutChangeTargets.count == 1)
      #expect(voiceOver.layoutChangeTargets.first === idle)
    }

    @Test func voiceOverFollowingFocusOffTheFieldStaysWhereItWent() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      editor.delegate?.textFieldDidEndEditing?(editor)
      voiceOver.focusedElement = UIAccessibilityElement(accessibilityContainer: document)
      try await waitUntilRemoved(editor)

      #expect(voiceOver.layoutChangeTargets.isEmpty)
    }

    @Test func closingTheFieldAfterVoiceOverMovedOnLeavesVoiceOverWhereItIs() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let otherElement = UIAccessibilityElement(accessibilityContainer: document)
      let voiceOver = RecordedVoiceOver(focusedElement: otherElement)
      view.textEditor.voiceOver = voiceOver.access

      editor.delegate?.textFieldDidEndEditing?(editor)
      try await waitUntilRemoved(editor)

      #expect(voiceOver.layoutChangeTargets.isEmpty)
    }

    @Test func turningEditingOffLeavesVoiceOverWhereItIs() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      view.allowsDocumentTextEditing = false
      try await waitUntilRemoved(editor)

      #expect(voiceOver.layoutChangeTargets.isEmpty)
    }

    @Test func closingAFieldWhoseInputIsHiddenLeavesVoiceOverWhereItIs() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: editor)
      view.textEditor.voiceOver = voiceOver.access

      try #require(textInput(in: document).superview).isHidden = true
      _ = editor.delegate?.textFieldShouldReturn?(editor)
      try await waitUntilRemoved(editor)

      #expect(voiceOver.layoutChangeTargets.isEmpty)
    }

    @Test func closingAFieldAsAnotherOpensLeavesVoiceOverToTheNewField() async throws {
      let (view, window, document) = try await openEditable(data: Document.twoInputs())
      defer { window.isHidden = true }
      let secondLabel = try #require(
        textLabel(in: document, componentID: Document.secondLabelComponentID))
      let first = try await startEditing(document, on: label(in: document))
      let voiceOver = RecordedVoiceOver(focusedElement: first)
      view.textEditor.voiceOver = voiceOver.access

      let second = try await startEditing(document, on: secondLabel)
      try await waitUntilRemoved(first)

      #expect(voiceOver.layoutChangeTargets.count == 1)
      #expect(voiceOver.layoutChangeTargets.first === second)
    }

    // MARK: Composed text and component actions

    @Test func anActivatedActionReadsTheComposedTextOfTheOpenField() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.statusButton(copiesInput: true))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)
      let button = try #require(
        accessibilityElement(in: document, forComponentID: Document.statusButtonID))

      #expect(button.accessibilityActivate())

      try await waitUntil("the action has run") { !view.hasOutstandingInput }
      let status = textLabel(
        in: try mountedDocument(in: view), componentID: Document.statusComponentID)
      #expect(status?.text == compositionText)
      #expect(editor.markedTextRange == nil)
    }

    @Test func aTouchOnTheOpenFieldKeepsItsComposition() async throws {
      let (_, window, document) = try await openEditable(data: Document.statusButton())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)
      let input = try textInput(in: document)
      let onField = editor.convert(CGPoint(x: editor.bounds.midX, y: editor.bounds.midY), to: input)

      input.performTap(at: onField)

      #expect(editor.markedTextRange != nil)
    }

    @Test func aTapOnAComponentDrawnOverTheFieldCommitsTheComposition() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputUnderATappableBox())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)
      let overlay = try #require(
        document.componentView.descendant(withID: Document.clickableBoxID))
      let overlayInField = overlay.convert(overlay.bounds, to: editor)
      #expect(editor.bounds.contains(CGPoint(x: overlayInField.midX, y: overlayInField.midY)))

      overlay.performTap(at: CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY))

      #expect(editor.markedTextRange == nil)
    }

    @Test func aTapOnTheOpenFieldUnderAClickAreaKeepsItsComposition() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(clickAreaOverInput: true))
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      let editor = try await openField(in: document)
      var clickAreaTaps = 0
      view.onInputApplied = { input in
        if case .clickAreas = input { clickAreaTaps += 1 }
      }
      markText(compositionText, in: editor)

      document.handleTap(at: editor.convert(center(of: editor), to: document.componentView))

      try await waitUntil("the click area runs") { clickAreaTaps == 1 }
      #expect(editor.markedTextRange != nil)
    }

    @Test func aTapOnTheOpenInputBesideItsFieldUnderAClickAreaCommitsTheComposition() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(clickAreaOverInput: true))
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      let editor = try await openField(in: document)
      let input = try textInput(in: document)
      var applied: [String] = []
      view.onInputApplied = { input in
        switch input {
        case .textInput(let text, _): applied.append(text)
        case .clickAreas: applied.append("click area")
        default: break
        }
      }
      markText(compositionText, in: editor)
      let besideField = CGPoint(x: input.bounds.midX, y: input.bounds.maxY - 1)
      #expect(!editor.frame.contains(besideField))

      document.handleTap(at: input.convert(besideField, to: document.componentView))

      try await waitUntil("the click area has run") { applied.contains("click area") }
      #expect(applied == [compositionText, "click area"])
    }

    @Test func aClickAreaActivatedWhileComposingRunsAfterTheComposedDraft() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(clickAreaOverInput: true))
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      let editor = try await openField(in: document)
      var applied: [String] = []
      view.onInputApplied = { input in
        switch input {
        case .textInput(let text, _): applied.append(text)
        case .clickAreas: applied.append("click area")
        default: break
        }
      }
      markText(compositionText, in: editor)
      let clickArea = try #require(
        readingOrder(of: document).lazy.compactMap { $0 as? UIAccessibilityElement }
          .first { $0.accessibilityTraits.contains(.button) })

      #expect(clickArea.accessibilityActivate())

      try await waitUntil("the click area has run") { applied.contains("click area") }
      #expect(applied == [compositionText, "click area"])
    }

    // MARK: Refused drafts

    @Test func aRefusedDraftLeavesTheSessionWithTheAdmittedText() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      type(draftOverTheLimit, into: editor)
      try await waitUntil("the draft is refused") { !errors.isEmpty && !view.hasOutstandingInput }

      #expect(await view.setInteger(1, for: Document.branchName))

      try await waitUntil("the branch frame is shown") { !view.hasOutstandingInput }
      #expect(errors.count == 1)
      #expect(try mirror(in: mountedDocument(in: view)).text == Document.initialText)
    }

    // MARK: Utilities

    /// A VoiceOver stand-in whose cursor is on `focusedElement` and that records the targets of
    /// layout-change notifications.
    @MainActor
    private final class RecordedVoiceOver {
      private(set) var layoutChangeTargets: [AnyObject] = []
      var focusedElement: AnyObject?

      init(focusedElement: AnyObject?) { self.focusedElement = focusedElement }

      var access: NativeVoiceOverAccess {
        NativeVoiceOverAccess(
          focusedElement: { [weak self] in self?.focusedElement },
          post: { [weak self] notification, target in
            if notification == .layoutChanged, let target = target as AnyObject? {
              self?.layoutChangeTargets.append(target)
            }
          })
      }
    }

    /// Waits for the main-queue turn after a close, when a closed field leaves its input.
    private func waitUntilRemoved(_ field: UITextField) async throws {
      try await waitUntil("the closed field leaves its input") { field.superview == nil }
    }

    /// The element VoiceOver reaches for ``TextInputTestDocument/mergedBoxID``.
    private func mergedBoxElement(in document: NativeDocumentView) throws -> UIAccessibilityElement
    {
      try #require(
        readingOrder(of: document).compactMap { $0 as? UIAccessibilityElement }
          .first { $0.accessibilityIdentifier?.hasSuffix("-\(Document.mergedBoxID)") == true })
    }

    private func textInput(in document: NativeDocumentView) throws -> NativeComponentView {
      try #require(
        descendants(of: document).compactMap { $0 as? NativeComponentView }
          .first { $0.isTextInput })
    }

    private func openField(in document: NativeDocumentView) async throws -> UITextField {
      try await waitUntil("a text field becomes first responder") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      return try #require(
        descendants(of: document).compactMap { $0 as? UITextField }.first { $0.isFirstResponder })
    }
  }
#endif
