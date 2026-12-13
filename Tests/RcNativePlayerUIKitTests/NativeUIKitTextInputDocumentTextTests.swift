#if canImport(UIKit)
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// The field and the idle element show the document's admitted text, whatever draws it.
  extension NativeUIKitTextInputTests {
    /// A string a host writes while the field is open.
    static let hostText = "from host"

    @Test func aRefusedHostWriteCannotBecomeTheEditorOpeningText() async throws {
      let textBudget = 2 * Document.initialText.utf8.count
      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: textBudget)
      let (view, window, document) = try await openEditable(data: Document.named(), limits: limits)
      defer { window.isHidden = true }
      let refusedText = String(repeating: "x", count: textBudget + 1)
      let label = try label(in: document)
      #expect(label.text == Document.initialText)
      #expect(!(await view.setString(refusedText, for: Document.messageName)))
      #expect(label.text == Document.initialText)
      #expect(try mirror(in: document).text == Document.initialText)
      #expect(try idleElement(in: document).accessibilityValue == Document.initialText)

      let editor = try await startEditing(document, on: label)
      #expect(editor.text == Document.initialText)
    }

    @Test func anOpenEditorDoesNotStealTouchesFromAHigherZIndexClearButton() async throws {
      let wire = NativeTestWire()
      wire.header(width: Document.documentWidth, height: Document.documentHeight)
      wire.string(id: Document.inputTextID, Document.initialText)
      wire.beginRoot()
      wire.beginSingleLineTextInput(
        id: Document.inputComponentID, editing: Document.inputTextID,
        width: Document.inputWidth, height: Document.inputHeight)
      wire.singleLineCoreText(
        id: Document.labelComponentID, reading: Document.inputTextID,
        fontSize: Document.labelFontSize, width: Document.labelWidth,
        height: Document.labelHeight)
      wire.beginClickableBox(id: Document.clickableBoxID, hostActionID: Document.clickHostActionID)
      wire.exactSize(width: Document.labelHeight, height: Document.labelHeight)
      wire.u8(NativeSwiftWireOpcode.modifierZindex).float(1)
      wire.u8(NativeSwiftWireOpcode.modifierBackground)
      for _ in 0..<4 { wire.int(0) }
      for channel: Float in [0, 1, 0, 1] { wire.float(channel) }
      wire.int(0)
      wire.end(3)
      let (view, window, document) = try await openEditable(data: wire.data)
      defer { window.isHidden = true }
      let clearButton = try #require(
        document.componentView.descendant(withID: Document.clickableBoxID))
      let clearPoint = try pointInRoot(center(of: clearButton), of: clearButton, in: document)
      #expect(document.componentView.hitTest(clearPoint, with: nil) === clearButton)

      let editor = try await startEditing(document, on: label(in: document))
      #expect(clearButton.layer.superlayer === editor.layer.superlayer)
      #expect(clearButton.layer.zPosition > editor.layer.zPosition)
      #expect(editor.bounds.contains(editor.convert(center(of: clearButton), from: clearButton)))
      #expect(document.componentView.hitTest(clearPoint, with: nil) === clearButton)

      var actions: [Int] = []
      view.onEvent = { event in
        if case .action(let id) = event { actions.append(id) }
      }
      let editorPoint = center(of: editor)
      let editorPointInRoot = try pointInRoot(editorPoint, of: editor, in: document)
      #expect(!clearButton.bounds.contains(clearButton.convert(editorPoint, from: editor)))
      let editorHit = try #require(document.componentView.hitTest(editorPointInRoot, with: nil))
      try #require(editorHit.isDescendant(of: editor))
      let initial = Document.initialText
      let caretOffset = initial.count / 2
      let caret = try #require(
        editor.position(from: editor.beginningOfDocument, offset: caretOffset))
      editor.selectedTextRange = editor.textRange(from: caret, to: caret)
      editor.insertText("!")
      deliverEditingChanged(of: editor)

      try await waitUntil("the field's edit is answered") { !view.hasOutstandingInput }
      let expected = "\(initial.prefix(caretOffset))!\(initial.dropFirst(caretOffset))"
      #expect(editor.isFirstResponder)
      #expect(editor.text == expected)
      let mounted = try mountedDocument(in: view)
      #expect(mounted.textInputState(componentID: Document.inputComponentID)?.text == expected)
      #expect(actions.isEmpty)

      let mountedButton = try #require(
        mounted.componentView.descendant(withID: Document.clickableBoxID))
      let buttonPoint = try pointInRoot(center(of: mountedButton), of: mountedButton, in: mounted)
      let hit = try #require(
        mounted.componentView.hitTest(buttonPoint, with: nil) as? NativeComponentView)
      try #require(hit === mountedButton)
      hit.performTap(at: hit.convert(buttonPoint, from: mounted.componentView))

      try await waitUntil("the selected button delivers its action") {
        !actions.isEmpty && !view.hasOutstandingInput
      }
      #expect(actions == [Document.clickHostActionID])
    }

    @Test func anInputOpensOnTheTextItsRefinedFrameDisplays() async throws {
      let wire = NativeTestWire()
      wire.header(width: Document.documentWidth, height: Document.documentHeight)
      wire.u8(NativeSwiftWireOpcode.componentValue).int(NativeSwiftComponentValueType.width)
        .int(NativeTestWire.rootComponentID).int(Document.rootWidthFloatID)
      wire.u8(NativeSwiftWireOpcode.textFromFloat).int(Document.inputTextID)
        .int(NativeTestWire.reference(Document.rootWidthFloatID)).int(3 << 16).int(0)
      wire.beginRoot()
      wire.beginColumn(id: Document.columnID, spacing: Document.columnSpacing)
      wire.beginSingleLineTextInput(
        id: Document.inputComponentID, editing: Document.inputTextID,
        width: Document.inputWidth, height: Document.inputHeight)
      wire.singleLineCoreText(
        id: Document.labelComponentID, reading: Document.inputTextID,
        fontSize: Document.labelFontSize, width: Document.labelWidth)
      wire.end()
      wire.text(id: Document.mirrorComponentID, reading: Document.inputTextID)
      wire.end(2)
      let (view, window, document) = try await openEditable(data: wire.data)
      defer { window.isHidden = true }
      view.contentSizing = .wrapContent
      window.frame.size.width = 140
      view.setNeedsLayout()
      view.layoutIfNeeded()
      document.layoutIfNeeded()
      let label = try label(in: document)
      #expect(label.text == "140")
      #expect(try mirror(in: document).text == "140")

      let editor = try await startEditing(document, on: label)

      #expect(editor.text == "140")
    }

    @Test func aHostWriteWhileOpeningIsTheTextTheEditorOpensOn() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      let resumeOpening = RemoteComposeNativeInputAvailability()
      defer { resumeOpening.close() }
      var loaded: NativePlayerEngine.TextInputText?
      view.textEditor.loadEditorText = { componentID in
        let mark = resumeOpening.mark
        let result = await loadEditorText(componentID)
        loaded = result
        await resumeOpening.wait(after: mark)
        return result
      }

      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the opening field read the old session text") { loaded != nil }
      #expect(loaded?.state.text == Document.initialText)
      #expect(await view.setString(Self.hostText, for: Document.messageName))
      #expect(try mirror(in: mountedDocument(in: view)).text == Self.hostText)
      #expect(view.textEditor.activeField == nil)

      resumeOpening.signal()
      try await waitUntil("the editor opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)
      #expect(editor.text == Self.hostText)

      let end = editor.endOfDocument
      editor.selectedTextRange = editor.textRange(from: end, to: end)
      editor.insertText("!")
      deliverEditingChanged(of: editor)
      try await waitUntil("the keystroke is answered") { !view.hasOutstandingInput }
      let shown = try mirror(in: mountedDocument(in: view)).text
      #expect(shown == Self.hostText + "!")
    }

    @Test func aHostWriteReachesTheOpenFieldOfAnInputWithoutALabel() async throws {
      let (view, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      #expect(await view.setString(Self.hostText, for: Document.messageName))

      try await waitUntil("the mirror shows the host's text") {
        (try? mirror(in: mountedDocument(in: view)).text) == Self.hostText
      }
      #expect(editor.text == Self.hostText)
    }

    @Test func aRefusedDraftOfAnInputWithoutALabelShowsAHostWriteMadeMeanwhile() async throws {
      // The mirror and the field may both count against the text budget.
      let stringsShowingTheText = 2
      let textBytesForTheHostsText = stringsShowingTheText * Self.hostText.utf8.count
      let draftPastTheLimit = String(repeating: "a", count: textBytesForTheHostsText + 1)
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: textBytesForTheHostsText)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.inputWithoutLabel(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)
      let heldReplies = try holdReplies(of: view)
      type(draftPastTheLimit, into: editor)
      try await waitUntil("the draft is refused with its reply held") {
        !errors.isEmpty && heldReplies.count == 1
      }
      #expect(await view.setString(Self.hostText, for: Document.messageName))

      heldReplies.release()

      #expect(editor.text == Self.hostText)
    }

    /// A host write is the document's text even when the single-line field cannot hold it, so the
    /// field closes rather than show other text.
    @Test func aHostWriteTheFieldCannotHoldClosesIt() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let editor = try await startEditing(document, on: label)

      #expect(await view.setString(textTheFieldCannotHold, for: Document.messageName))

      try await waitUntil("the field closes and leaves its input") {
        !editor.isFirstResponder && editor.superview == nil
      }
      #expect(!label.isHidden)
    }

    @Test func theIdleElementOfAnInputWithoutALabelReadsItsText() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputWithoutLabel())
      defer { window.isHidden = true }

      #expect(try idleElement(in: document).accessibilityValue == Document.initialText)
    }

    @Test func anEditorWithoutADrawnLabelCannotOpenPastTheFrameTextBudget() async throws {
      let maximumTextBytes = Document.initialText.utf8.count
      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: maximumTextBytes)
      let seed = "larger than the text budget"
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.inputWithoutTextPlacement(seed), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }

      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the open request completes") {
        !view.textEditor.isEditingOrOpening || view.textEditor.activeField?.isFirstResponder == true
      }

      #expect(errors.first?.localizedDescription.contains("UTF-8 bytes") == true)
      #expect(view.textEditor.activeField == nil)
      #expect(try idleElement(in: document).accessibilityValue == seed)
    }

    @Test func aDraftDrawnOnlyByTheEditorCountsAgainstTheFrameTextBudget() async throws {
      let maximumTextBytes = Document.initialText.utf8.count
      let limits = try RemoteComposeNativeExecutionLimits().copy(maximumTextBytes: maximumTextBytes)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.inputWithoutTextPlacement(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the editor opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      type("larger than the text budget", into: editor)
      try await waitUntil("the draft is answered") { !view.hasOutstandingInput }
      #expect(errors.first?.localizedDescription.contains("UTF-8 bytes") == true)
      #expect(editor.text == Document.initialText)

      let accepted = "edited"
      type(accepted, into: editor)
      try await waitUntil("the next draft is answered") { !view.hasOutstandingInput }
      #expect(errors.count == 1)
      #expect(editor.resignFirstResponder())
      let idle = try idleElement(in: mountedDocument(in: view))
      #expect(idle.accessibilityValue == accepted)
    }

    @Test func aDraftThatBreaksMeasuredGeometryLeavesTheAdmittedTextAndFrame() async throws {
      let coordinateLimit: Double = 200
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumCoordinateMagnitude: coordinateLimit)
      var errors: [RemoteComposeNativePlayerError] = []
      var actionTexts: [String] = []
      let (view, window, document) = try await openEditable(
        data: Document.inputWithMeasuredLabelWidth(), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }
      view.onEvent = { event in
        if case .actionWithMetadata(_, let text) = event { actionTexts.append(text) }
      }
      let editor = try await startEditing(document, on: label(in: document))
      let mirror = try mirror(in: document)
      let box = try #require(document.componentView.descendant(withID: Document.boxBoundToLabelID))
      let shownWidth = box.node.widthValue
      let shownFrames = view.installedFrameCount

      type("i", into: editor)
      try await waitUntil("the geometry-dependent draft is answered") { !view.hasOutstandingInput }
      let refusal = "the magnitude limit is \(Int(coordinateLimit))"
      #expect(errors.first?.localizedDescription.contains(refusal) == true)
      #expect(editor.text == Document.initialText)
      #expect(mirror.text == Document.initialText)
      #expect(box.node.widthValue == shownWidth)
      #expect(view.installedFrameCount == shownFrames)

      let report = try #require(
        accessibilityElement(in: document, forComponentID: Document.reportButtonID))
      #expect(report.accessibilityActivate())
      try await waitUntil("the action reads the admitted text") { !actionTexts.isEmpty }
      #expect(actionTexts == [Document.initialText])

      let accepted = "wider text"
      type(accepted, into: editor)
      try await waitUntil("the next draft places the measured frame") { !view.hasOutstandingInput }
      #expect(errors.count == 1)
      #expect(mirror.text == accepted)
      #expect(box.node.widthValue < shownWidth)
    }

    @Test func aDraftUsesTheMountedCustomViewsFittingSize() async throws {
      let coordinateLimit: Double = 200
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumCoordinateMagnitude: coordinateLimit)
      var errors: [RemoteComposeNativePlayerError] = []
      var viewsMade = 0
      let registry = RemoteComposeNativeCustomComponentRegistry()
      registry.register(Document.measuredCustomConfig) { _ in
        viewsMade += 1
        return CustomViewWithWindowDependentWidth()
      }
      let (view, window, document) = try await openEditable(
        data: Document.inputWithMeasuredLabelWidth(customSizing: .window), limits: limits,
        customComponents: registry, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let box = try #require(document.componentView.descendant(withID: Document.boxBoundToLabelID))
      let widthBeforeEdit = box.node.widthValue
      let framesBeforeEdit = view.installedFrameCount
      let viewsBeforeEdit = viewsMade

      type("i", into: editor)
      try await waitUntil("the draft with a mounted custom sibling is answered") {
        !view.hasOutstandingInput
      }
      #expect(errors.first?.localizedDescription.contains("magnitude limit") == true)
      #expect(view.installedFrameCount == framesBeforeEdit)
      #expect(viewsMade == viewsBeforeEdit)
      #expect(box.node.widthValue == widthBeforeEdit)
      #expect(editor.text == Document.initialText)
      let shownText = try mirror(in: mountedDocument(in: view)).text
      #expect(shownText == Document.initialText)

      let acceptedText = "wider text"
      type(acceptedText, into: editor)
      try await waitUntil("the next draft reaches the mounted custom sibling's frame") {
        !view.hasOutstandingInput
      }
      #expect(errors.count == 1)
      #expect(box.node.widthValue < widthBeforeEdit)
      #expect(viewsMade == viewsBeforeEdit)
      #expect(try mirror(in: mountedDocument(in: view)).text == acceptedText)
    }

    @Test(arguments: [false, true])
    func aReopenKeepsTheTextBudgetOfTheWriter(writtenByHost: Bool) async throws {
      let retainedText = "admittedText"
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      let mirrorLabel = try mirror(in: document)
      if writtenByHost {
        #expect(await view.setString(retainedText, for: Document.messageName))
      } else {
        let editor = try await startEditing(document, on: label(in: document))
        type(retainedText, into: editor)
      }
      try await waitUntil("the written text is shown") {
        !view.hasOutstandingInput && mirrorLabel.text == retainedText
      }

      // The original text fits twice. The longer value fits only as a once-charged host string.
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumTextBytes: 2 * Document.initialText.utf8.count)
      let framesBeforeReopen = view.installedFrameCount
      view.configureExecutionLimits(limits)
      try await waitUntil("the same bytes reopen with the tighter text budget") {
        view.installedFrameCount > framesBeforeReopen && !view.isBusy
      }

      let shownText = try mirror(in: mountedDocument(in: view)).text
      #expect(shownText == (writtenByHost ? retainedText : Document.initialText))
      #expect(errors.count == (writtenByHost ? 0 : 1))
    }

    @Test func aReopenFromCustomMeasurementDoesNotCarryTheUnadmittedDraft() async throws {
      var onMakePreview: (() -> Void)?
      let registry = RemoteComposeNativeCustomComponentRegistry()
      registry.register(Document.measuredCustomConfig) { _ in
        let reopen = onMakePreview
        onMakePreview = nil
        reopen?()
        return UIView()
      }
      let (view, window, document) = try await openEditable(
        data: Document.inputWithMeasuredLabelWidth(customSizing: .readsDraft),
        customComponents: registry)
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let acceptedText = "admitted text"
      type(acceptedText, into: editor)
      try await waitUntil("the earlier draft is admitted") { !view.hasOutstandingInput }
      #expect(try mirror(in: mountedDocument(in: view)).text == acceptedText)

      let reopenedTextBudget = 1_024
      let reopenedLimits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: reopenedTextBudget)
      let framesBeforeEdit = view.installedFrameCount
      onMakePreview = { view.configureExecutionLimits(reopenedLimits) }

      type("speculative draft", into: editor)
      try await waitUntil("the same bytes reopen during the draft's measurement") {
        view.executionLimits == reopenedLimits && view.installedFrameCount > framesBeforeEdit
          && !view.isBusy
      }
      let reopenedText = try mirror(in: mountedDocument(in: view)).text
      #expect(reopenedText == acceptedText)
    }

    /// AndroidX starts editing from the input's own click (`TextInputLayout.onClick`) whatever its
    /// text component shows, so a GONE bound CoreText does not stop the visible input.
    @Test func anInputWhoseBoundLabelIsGoneStillEdits() async throws {
      let (view, window, document) = try await openEditable(data: Document.inputWithAGoneLabel())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      type("edited", into: editor)

      try await waitUntil("the mirror shows the edit") { mirror.text == "edited" }
      #expect(editor.isFirstResponder)
      #expect(editor.frame == (try #require(editor.superview)).bounds)
    }

    @Test func aRemountKeepsEditingAnInputWhoseBoundLabelIsGone() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputWithAGoneLabel(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("the field opens") {
        view.textEditor.activeField?.isFirstResponder == true
      }
      let editor = try #require(view.textEditor.activeField)

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      let remounted = try mountedDocument(in: view)
      #expect(editor.isFirstResponder)
      #expect(editor.isDescendant(of: remounted))
    }

    /// A refused frame leaves no trace: a document action that copied the refused text before the
    /// limit check must not hand it to the host on the next click.
    @Test func aClickAfterARefusedDraftReportsTheAdmittedText() async throws {
      let draftPastTheLimit = String(repeating: "abc", count: 4)
      let labelsShowingTheText = 2
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: labelsShowingTheText * draftPastTheLimit.utf8.count - 1)
      var errors: [RemoteComposeNativePlayerError] = []
      var metadata: [String] = []
      let (view, window, document) = try await openEditable(
        data: Document.reportButton(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      view.onEvent = { event in
        if case .actionWithMetadata(_, let text) = event { metadata.append(text) }
      }
      let editor = try await startEditing(document, on: label(in: document))
      type(draftPastTheLimit, into: editor)
      try await waitUntil("the draft is refused") { !errors.isEmpty && !view.hasOutstandingInput }
      let button = try #require(
        accessibilityElement(in: document, forComponentID: Document.reportButtonID))

      #expect(button.accessibilityActivate())

      try await waitUntil("the click reports the copy") { !metadata.isEmpty }
      #expect(metadata == [Document.initialText])
    }

    /// AndroidX commits the editor's text when the field loses focus
    /// (`AndroidTextInputSupport.dismiss(true)`), so a composition in progress is kept.
    @Test func resigningDuringACompositionCommitsIt() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)

      #expect(editor.resignFirstResponder())

      try await waitUntil("the composition is committed as the closing draft") {
        mirror.text == compositionText
      }
    }
  }

  private final class CustomViewWithWindowDependentWidth: UIView {
    override func sizeThatFits(_ size: CGSize) -> CGSize {
      let mountedWidth: CGFloat = 80
      let detachedWidth: CGFloat = 120
      return CGSize(width: window == nil ? detachedWidth : mountedWidth, height: size.height)
    }
  }
#endif
