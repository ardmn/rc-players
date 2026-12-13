#if canImport(UIKit)
  import Foundation
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  @MainActor @Suite(.serialized) struct NativeUIKitTextInputTests {
    typealias Document = TextInputTestDocument

    let inputQueueCapacity = nativePlayerInputCapacity
    /// Writes queued past a full queue, so some wait for room while the edit is offered.
    let writesBeyondQueueCapacity = 44
    /// Writes that keep a draft queued behind outstanding work, with room left in the queue.
    let writesThatKeepADraftQueued = 32
    /// Right of every input (120 wide) and below the one-input documents' components, so a tap
    /// there closes the editor.
    let pointOutsideEveryComponent = CGPoint(x: 150, y: 96)
    let compositionText = "漢字"
    /// Text the single-line field cannot hold, which the core's text input rule refuses.
    let textTheFieldCannotHold = "two\nlines"
    /// When the sibling canvas of ``Document/named(branches:siblingDrawTime:actionComponentID:clickAreaOverInput:)``
    /// starts drawing, so a frame at that time remounts the root.
    let siblingDrawTime: Float = 10_000
    private var documentBounds: CGRect {
      CGRect(x: 0, y: 0, width: Document.documentWidth, height: Document.documentHeight)
    }

    // MARK: AndroidX-written document

    @Test func androidXFixtureDecodesAsAPlainTextInputWithTwoBoundLabels() throws {
      let session = try NativeSwiftDocumentSession.open(data: AndroidXTextInputDocument.bytes)

      let snapshot = try session.snapshot()
      let input = try #require(
        session.textInput(componentID: AndroidXTextInputDocument.inputComponentID))
      #expect(snapshot.width == AndroidXTextInputDocument.width)
      #expect(snapshot.height == AndroidXTextInputDocument.height)
      #expect(input.value == AndroidXTextInputDocument.initialText)
      #expect(input.labelComponentID == AndroidXTextInputDocument.labelComponentID)
    }

    @Test func androidXDocumentPlaysBothBindingsInAReadOnlyHost() async throws {
      let view = RemoteComposeNativePlayerView(
        data: try AndroidXTextInputDocument.bytes, resourceResolver: nil)
      view.frame = documentBounds

      try await waitUntil("AndroidX-authored TextInputLayout opens") {
        view.installedFrameCount > 0
      }
      view.layoutIfNeeded()

      let initial = AndroidXTextInputDocument.initialText
      #expect(textLabels(in: view).map(\.text) == [initial, initial])
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    /// AndroidX `AndroidTextInputSupport.imeOptions` gives a single-line input's
    /// IME_ACTION_DEFAULT the Done action, and IME_ACTION_NONE none.
    @Test(arguments: [(true, UIReturnKeyType.done), (false, .default)])
    func aSingleLineFieldShowsTheActionKeyAndroidXGivesIt(
      androidXDefaultAction: Bool, key: UIReturnKeyType
    ) async throws {
      let (data, labelComponentID) =
        androidXDefaultAction
        ? (try AndroidXTextInputDocument.bytes, AndroidXTextInputDocument.labelComponentID)
        : (Document.named(), Document.labelComponentID)
      let (_, window, document) = try await openEditable(data: data)
      defer { window.isHidden = true }
      let label = try #require(textLabel(in: document, componentID: labelComponentID))

      let editor = try await startEditing(document, on: label)

      #expect(editor.returnKeyType == key)
    }

    @Test func textInputUsesUIKitFieldAndPublishesConfirmedText() async throws {
      let (_, window, document) = try await openEditable(data: AndroidXTextInputDocument.bytes)
      defer { window.isHidden = true }
      let label = try #require(
        textLabel(in: document, componentID: AndroidXTextInputDocument.labelComponentID))
      let mirror = try #require(
        textLabel(in: document, componentID: AndroidXTextInputDocument.mirrorComponentID))

      let editor = try await startEditing(document, on: label)

      #expect(editor.isFirstResponder)
      #expect(label.isHidden)
      #expect(editor.text == AndroidXTextInputDocument.initialText)
      let readingOrder = (document.accessibilityElements ?? []).map { $0 as AnyObject }
      let editorPosition = try #require(readingOrder.firstIndex { $0 === editor })
      let mirrorPosition = try #require(readingOrder.firstIndex { $0 === mirror })
      #expect(editorPosition < mirrorPosition)

      type("intermediate", into: editor)
      type("edited", into: editor)

      try await waitUntil("the mirror shows the newest draft") { mirror.text == "edited" }
      #expect(editor.isFirstResponder)
      #expect(label.isHidden)

      document.handleTap(at: pointOutsideEveryComponent)

      #expect(!editor.isFirstResponder)
      #expect(!label.isHidden)
      #expect(label.text == "edited")
    }

    // MARK: Refused edits

    @Test(arguments: [false, true])
    func aBudgetRejectedEditLeavesTheFrameAndSessionIntact(limitWork: Bool) async throws {
      let textCapacityForInitialLabels = 20
      let workCapacityForInitialLabels = 30
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumTextBytes: limitWork ? nil : textCapacityForInitialLabels,
        maximumFrameWork: limitWork ? workCapacityForInitialLabels : nil)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: AndroidXTextInputDocument.bytes, limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let labels = textLabels(in: document)
      let mirror = try #require(labels.last)
      let editor = try await startEditing(document, on: #require(labels.first))
      let installedBeforeEdit = view.installedFrameCount
      let initial = AndroidXTextInputDocument.initialText

      type("over the text budget", into: editor)

      try await waitUntil("budget rejection is reported") { !errors.isEmpty }
      try await waitUntil("rejected draft is restored") { editor.text == initial }
      #expect(view.installedFrameCount == installedBeforeEdit)
      #expect(labels.map(\.text) == [initial, initial])
      #expect(editor.isFirstResponder)

      type("valid", into: editor)

      try await waitUntil("next valid draft is admitted") { mirror.text == "valid" }
      #expect(errors.count == 1)
    }

    @Test func aCaretKeptAcrossAHostWriteLandsOnACharacterBoundary() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      // One UTF-16 unit in: inside the emoji's surrogate pair once the host writes it.
      placeCaret(in: editor, atOffset: 1)

      #expect(await view.setString("😀b", for: Document.messageName))
      view.layoutIfNeeded()

      try await waitUntil("the host write appears in the editor") { editor.text == "😀b" }
      #expect(self.caretOffset(in: editor) == 0)
    }

    @Test func aSelectionKeptAcrossAHostWriteWidensToWholeCharacters() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      // From inside the emoji's surrogate pair, once the host writes it, through the "b".
      select(in: editor, offsets: 1..<3)

      #expect(await view.setString("😀b", for: Document.messageName))
      view.layoutIfNeeded()

      try await waitUntil("the host write appears in the editor") { editor.text == "😀b" }
      #expect(self.selectedOffsets(in: editor) == 0..<3)
    }

    @Test func aHostWriteRefreshesTheEditorAndItsRejectedEditBaseline() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      let caretOffset = 5
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      placeCaret(in: editor, atOffset: caretOffset)

      #expect(await view.setString("from host", for: Document.messageName))
      view.layoutIfNeeded()

      try await waitUntil("an admitted host write appears in the editor") {
        editor.text == "from host"
      }
      #expect(editor.isFirstResponder)
      #expect(self.caretOffset(in: editor) == caretOffset)

      type(draftOverTheLimit, into: editor)

      try await waitUntil("budget failure rolls back to the newest admitted host value") {
        !errors.isEmpty && editor.text == "from host"
      }
      #expect(try mirror(in: document).text == "from host")
    }

    @Test func aHostWriteAfterAnAnsweredEditReachesTheEditor() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      type("typed", into: editor)
      try await waitUntil("the typed draft is answered") { !view.hasOutstandingInput }

      #expect(await view.setString("from host", for: Document.messageName))

      try await waitUntil("the host's text replaces the answered draft in the editor") {
        editor.text == "from host"
      }
      type("typed", into: editor)
      try await waitUntil("the earlier draft typed again reaches the document") {
        (try? mirror(in: mountedDocument(in: view)).text) == "typed"
      }
    }

    @Test func aBudgetRefusalLeavesFixedSizeLabelsUntouched() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 30)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.fixedText(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let label = try label(in: document)
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label)
      let installedBeforeEdit = view.installedFrameCount

      type(draftOverTheLimit, into: editor)

      try await waitUntil("candidate rejection rolls the real editor back") {
        !errors.isEmpty && editor.text == Document.initialText
      }
      #expect(view.installedFrameCount == installedBeforeEdit)
      #expect(label.text == Document.initialText)
      #expect(mirror.text == Document.initialText)

      type("accepted", into: editor)

      try await waitUntil("the next edit commits") { mirror.text == "accepted" }
      #expect(editor.isFirstResponder)
    }

    @Test func anEditPastTheStringLimitIsReportedAndUndoCannotBringItBack() async throws {
      let draftPastTheStringLimit = String(
        repeating: "x", count: nativeSwiftMaximumStringBytes + 1)
      var errors: [RemoteComposeNativePlayerError] = []
      let (_, window, document) = try await openEditable(
        data: Document.named(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))

      type(draftPastTheStringLimit, into: editor)

      try await waitUntil("the refusal is reported through onError") { !errors.isEmpty }
      try await waitUntil("the field shows the document's text again") {
        editor.text == Document.initialText
      }
      #expect(errors.count == 1)
      #expect(try errors.first?.errorDescription == refusal(of: draftPastTheStringLimit))

      editor.undoManager?.undo()

      #expect(editor.text == Document.initialText)
      #expect(mirror.text == Document.initialText)
    }

    @Test func anEditWhoseFrameCannotResolveIsReportedAndKeepsTheDocumentText() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let (_, window, document) = try await openEditable(
        data: Document.mirrorSizedByTextLength(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      type("", into: editor)

      try await waitUntil("the resolution failure is reported through onError") { !errors.isEmpty }
      _ = editor.delegate?.textFieldShouldReturn?(editor)
      let reopened = try await startEditing(document, on: label(in: document))
      #expect(reopened.text == Document.initialText)
    }

    @Test func anInputHoldingMultilineTextReportsWhyItDoesNotOpen() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, _) = try await openEditable(
        data: Document.named(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      #expect(await view.setString(textTheFieldCannotHold, for: Document.messageName))
      view.layoutIfNeeded()
      let document = try mountedDocument(in: view)
      let label = try label(in: document)

      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the refusal is reported through onError") { !errors.isEmpty }
      #expect(try errors.first?.errorDescription == refusal(of: textTheFieldCannotHold))
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    /// AndroidX plays a document whose input opens with text a single-line field cannot hold;
    /// only opening the editor on it fails.
    @Test func anInputOpeningWithMultilineTextPlaysAndReportsWhyItDoesNotOpen() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, _) = try await openEditable(
        data: Document.named(inputText: textTheFieldCannotHold), onError: { errors.append($0) })
      defer { window.isHidden = true }
      let document = try mountedDocument(in: view)
      let label = try label(in: document)

      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the refusal is reported through onError") { !errors.isEmpty }
      #expect(try errors.first?.errorDescription == refusal(of: textTheFieldCannotHold))
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    @Test func aHostWriteTheFieldCannotHoldClosesTheEditor() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      #expect(await view.setString(textTheFieldCannotHold, for: Document.messageName))
      view.layoutIfNeeded()

      try await waitUntil("the editor closes") { editor.superview == nil }
      #expect(!editor.isFirstResponder)
    }

    // MARK: IME composition

    @Test func aMarkedDraftStaysInTheNativeIMEUntilCommitted() async throws {
      let singleCharacterComposition = "漢"
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))

      markText(singleCharacterComposition, in: editor)

      #expect(view.queuedInputCount == 0)
      #expect(mirror.text == Document.initialText)

      #expect(await view.setString("host update", for: Document.messageName))

      #expect(mirror.text == "host update")
      #expect(editor.text == singleCharacterComposition)
      #expect(editor.markedTextRange != nil)

      commitComposition(in: editor)

      try await waitUntil("committed IME draft reaches the document") {
        mirror.text == singleCharacterComposition
      }
      #expect(editor.isFirstResponder)
    }

    @Test func closingDuringACompositionCommitsIt() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)

      document.handleTap(at: pointOutsideEveryComponent)

      #expect(!editor.isFirstResponder)
      try await waitUntil("the composition is committed as the closing draft") {
        mirror.text == compositionText
      }
    }

    // MARK: Undo

    @Test func undoAndRedoReachTheDocument() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      let undoManager = try #require(editor.undoManager)
      type("typed", into: editor)
      try await waitUntil("the typed draft is answered") {
        mirror.text == "typed" && !view.hasOutstandingInput
      }

      undoManager.undo()
      deliverEditingChanged(of: editor)

      try await waitUntil("undo reaches the document") { mirror.text == Document.initialText }
      #expect(editor.text == Document.initialText)
      try await waitUntil("the undone draft is answered") { !view.hasOutstandingInput }

      undoManager.redo()
      deliverEditingChanged(of: editor)

      try await waitUntil("redo reaches the document") { mirror.text == "typed" }
    }

    // MARK: Document changes while editing

    @Test func switchingAnUnrelatedStateBranchPreservesAnOpenComposition() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let label = try label(in: document)
      let editor = try await startEditing(document, on: label)
      markText(compositionText, in: editor)

      #expect(await view.setInteger(1, for: Document.branchName))
      view.layoutIfNeeded()

      #expect(try self.label(in: document) === label)
      let secondBranch = textLabel(in: document, componentID: Document.secondBranchTextID)
      #expect(secondBranch?.superview?.isHidden == false)
      try expectOpenComposition(in: editor, mountedIn: document)

      view.allowsDocumentTextEditing = false

      #expect(!editor.isFirstResponder)
      #expect(!label.isHidden)
    }

    @Test func switchingAwayFromTheInputBranchClosesItsEditorAndKeepsItsDraft() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .aroundInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      markText(compositionText, in: editor)

      #expect(await view.setInteger(1, for: Document.branchName))
      view.layoutIfNeeded()

      #expect(!editor.isFirstResponder)
      try await waitUntil("the hidden input's committed composition reaches the document") {
        textLabel(in: document, componentID: Document.mirrorComponentID)?.text == compositionText
      }
    }

    @Test func aFrameThatRemountsTheRootKeepsTheEditorAndItsPendingText() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let heldReplies = try holdReplies(of: view)
      type("sent", into: editor)
      try await waitUntil("the first edit is admitted with its reply held") {
        heldReplies.count == 1
      }
      markText(compositionText, in: editor)

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      let remounted = try mountedDocument(in: view)
      #expect(try label(in: remounted).isHidden)
      try expectOpenComposition(in: editor, mountedIn: remounted)

      commitComposition(in: editor)
      heldReplies.release()

      // Later frames can remount the root again, so read whichever tree is mounted.
      try await waitUntil("the real session and its new root receive the carried draft") {
        (try? mirror(in: mountedDocument(in: view)).text) == compositionText
      }
      #expect(editor.isFirstResponder)
      try await waitUntil("the carried draft is answered") { !view.hasOutstandingInput }

      type("typed after the remount", into: editor)

      try await waitUntil("the remounted editor receives later typing") {
        (try? mirror(in: mountedDocument(in: view)).text) == "typed after the remount"
      }

      view.load(try AndroidXTextInputDocument.bytes)

      #expect(!editor.isFirstResponder)
      try await waitUntil("the replacement document opens") { !view.isOpeningDocument }
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    @Test func aRemountMovesThePlayersOneEditorToTheNewTree() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      #expect(try mountedDocument(in: view).textEditor === view.textEditor)
      #expect(document.textEditor == nil)
      document.handleTap(at: pointOutsideEveryComponent)
      #expect(editor.isFirstResponder)
      #expect(view.textEditor.activeField === editor)
    }

    @Test func aTapOnTheOutgoingDocumentOpensNoEditorInTheNextOne() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      var heldOpen: CheckedContinuation<Void, Never>?
      var finishedLoads = 0
      view.textEditor.loadEditorText = { componentID in
        await withCheckedContinuation { heldOpen = $0 }
        defer { finishedLoads += 1 }
        return await loadEditorText(componentID)
      }
      let label = try label(in: document)
      let installedBeforeLoad = view.installedFrameCount
      view.load(Document.twoInputs())
      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))
      try await waitUntil("the open request waits for the editor state") { heldOpen != nil }
      try await waitUntil("the next document replaces the outgoing tree") {
        view.installedFrameCount > installedBeforeLoad && document.superview == nil
      }

      heldOpen?.resume()

      try await waitUntil("the open request reads the editor state") { finishedLoads == 1 }
      #expect(!view.textEditor.isEditingOrOpening)
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    // MARK: Taps

    @Test func aTapWaitingForTheEditorOpensItAfterTheTreeIsRemounted() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      var heldOpen: CheckedContinuation<Void, Never>?
      view.textEditor.loadEditorText = { componentID in
        await withCheckedContinuation { heldOpen = $0 }
        return await loadEditorText(componentID)
      }
      let label = try label(in: document)
      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))
      try await waitUntil("the open request waits for the editor state") { heldOpen != nil }

      view.renderFrame(at: TimeInterval(siblingDrawTime))

      try await waitUntil("the frame with newly present sibling drawing replaces the root") {
        document.superview == nil
      }
      heldOpen?.resume()
      try await waitUntil("the remounted tree opens the editor") {
        guard let remounted = try? mountedDocument(in: view) else { return false }
        return descendants(of: remounted).contains { $0 is UITextField && $0.isFirstResponder }
      }
      #expect(try self.label(in: mountedDocument(in: view)).isHidden)
    }

    @Test func aSecondOpenRequestReplacesTheFirstAndOpensOneField() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let labelCenter = try pointInRoot(center(of: label), of: label, in: document)
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      var loadedStates = 0
      view.textEditor.loadEditorText = { componentID in
        let text = await loadEditorText(componentID)
        loadedStates += 1
        return text
      }

      view.textEditor.beginEditing(at: labelCenter)
      view.textEditor.beginEditing(at: labelCenter)

      try await waitUntil("both requests have read the editor state") { loadedStates == 2 }
      try await waitUntil("a text field becomes first responder") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      #expect(descendants(of: document).filter { $0 is UITextField }.count == 1)
      #expect(label.isHidden)
    }

    @Test func aTapOnTheInputOutsideItsTextKeepsTheEditorAndCaret() async throws {
      let caretOffset = 2
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let input = try #require(editor.superview)
      placeCaret(in: editor, atOffset: caretOffset)
      let besideTheText = CGPoint(x: input.bounds.maxX - 1, y: input.bounds.midY)
      #expect(!editor.frame.contains(besideTheText))

      document.handleTap(at: try pointInRoot(besideTheText, of: input, in: document))

      #expect(editor.isFirstResponder)
      #expect(editor.superview === input)
      #expect(self.caretOffset(in: editor) == caretOffset)
    }

    @Test func aTapOnTheOpenInputStillReachesTheClickAreaOverIt() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(clickAreaOverInput: true))
      defer { window.isHidden = true }
      let label = try label(in: document)
      #expect(try idleElement(in: document).accessibilityActivate())
      try await waitUntil("activation opens the editor") { label.isHidden }
      var clickAreaTaps = 0
      view.onInputApplied = { input in
        if case .clickAreas = input { clickAreaTaps += 1 }
      }

      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the click area takes the tap") { clickAreaTaps == 1 }
      #expect(label.isHidden)
    }

    @Test func aTapOnAnIdleInputUnderAClickAreaRunsTheClickAreaAndOpensTheEditor() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(clickAreaOverInput: true))
      defer { window.isHidden = true }
      let label = try label(in: document)
      var clickAreaTaps = 0
      view.onInputApplied = { input in
        if case .clickAreas = input { clickAreaTaps += 1 }
      }

      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the click area runs and the editor opens") {
        clickAreaTaps == 1 && label.isHidden
      }
    }

    @Test func aTapOnAnInputInsideAClickableBoxOpensOnlyTheEditor() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInsideClickableBox())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let box = try #require(document.componentView.descendant(withID: Document.clickableBoxID))
      var boxTaps = 0
      view.onInputApplied = { input in
        if case .gesture(.tap, Document.clickableBoxID, _) = input { boxTaps += 1 }
      }

      box.performTap(at: label.convert(center(of: label), to: box))
      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the editor opens and the input is idle") {
        label.isHidden && !view.hasOutstandingInput
      }
      #expect(boxTaps == 0)
    }

    @Test func aTapOnTheOpenFieldInsideAClickableBoxSkipsTheBox() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInsideClickableBox())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let box = try #require(document.componentView.descendant(withID: Document.clickableBoxID))
      var boxTaps = 0
      view.onInputApplied = { input in
        if case .gesture(.tap, Document.clickableBoxID, _) = input { boxTaps += 1 }
      }

      box.performTap(at: editor.convert(center(of: editor), to: box))

      try await waitUntil("the queue is idle") { !view.hasOutstandingInput }
      #expect(boxTaps == 0)
      #expect(editor.isFirstResponder)
    }

    @Test func withEditingOffATapOnAnInputInsideAClickableBoxRunsTheBoxsClick() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.inputInsideClickableBox())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let box = try #require(document.componentView.descendant(withID: Document.clickableBoxID))
      var boxTaps = 0
      view.onInputApplied = { input in
        if case .gesture(.tap, Document.clickableBoxID, _) = input { boxTaps += 1 }
      }
      view.allowsDocumentTextEditing = false

      box.performTap(at: label.convert(center(of: label), to: box))

      try await waitUntil("the box's click is applied") { boxTaps == 1 }
    }

    @Test func aTapInsideTheFieldReachesItWhenTheInputGainsALaterSubview() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let input = try #require(editor.superview)
      input.addSubview(UIView())

      let hit = input.hitTest(editor.convert(center(of: editor), to: input), with: nil)

      #expect(hit?.isDescendant(of: editor) == true)
    }

    @Test func aComponentActionIsQueuedBehindTheNewestDraft() async throws {
      let actionComponentID = 10
      let (view, window, document) = try await openEditable(
        data: Document.named(actionComponentID: actionComponentID))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      var applied: [String] = []
      view.onInputApplied = { input in
        switch input {
        case .textInput(let text, _): applied.append(text)
        case .gesture(_, let componentID, _): applied.append("action \(componentID)")
        default: break
        }
      }
      let heldReplies = try holdReplies(of: view)
      type("first", into: editor)
      try await waitUntil("the first edit is applied while its reply is held") {
        applied == ["first"]
      }
      type("newest", into: editor)
      let action = try #require(
        accessibilityElement(in: document, forComponentID: actionComponentID))

      #expect(action.accessibilityActivate())

      try await waitUntil("the action is applied") { applied.count == 3 }
      heldReplies.release()
      try await waitUntil("the released replies settle") { !view.hasOutstandingInput }
      #expect(applied == ["first", "newest", "action \(actionComponentID)"])
    }

    @Test func anActionsChangeStaysOnScreenWhenTheDraftQueuedBehindItIsRefused() async throws {
      let draftPastTheStringLimit = String(
        repeating: "x", count: nativeSwiftMaximumStringBytes + 1)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.statusButton(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let button = try #require(
        accessibilityElement(in: document, forComponentID: Document.statusButtonID))
      view.onInputApplied = { input in
        if case .gesture = input { type(draftPastTheStringLimit, into: editor) }
      }

      #expect(button.accessibilityActivate())

      try await waitUntil("the action applies and the draft is refused") {
        !errors.isEmpty && !view.hasOutstandingInput
      }
      let status = textLabel(
        in: try mountedDocument(in: view), componentID: Document.statusComponentID)
      #expect(status?.text == Document.tappedStatus)
    }

    // MARK: - Test utilities

    /// Opens `data` editable in a key window and returns the player, its window (hide it when
    /// done) and the mounted document view.
    func openEditable(
      data: Data, limits: RemoteComposeNativeExecutionLimits = .init(),
      customComponents: RemoteComposeNativeCustomComponentRegistry? = nil,
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { _ in }
    ) async throws -> (RemoteComposeNativePlayerView, UIWindow, NativeDocumentView) {
      let view = RemoteComposeNativePlayerView(
        data: data, executionLimits: limits, customComponents: customComponents,
        resourceResolver: nil, onError: onError)
      view.allowsDocumentTextEditing = true
      let window = UIWindow(frame: documentBounds)
      let controller = UIViewController()
      controller.view = view
      window.rootViewController = controller
      window.makeKeyAndVisible()
      try await waitUntil("editable document opens") { view.installedFrameCount > 0 }
      view.layoutIfNeeded()
      let document = try mountedDocument(in: view)
      document.layoutIfNeeded()
      return (view, window, document)
    }

    /// Taps the centre of `label` and returns the text field that opens over it.
    func startEditing(_ document: NativeDocumentView, on label: UILabel) async throws
      -> UITextField
    {
      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))
      try await waitUntil("UIKit text field becomes first responder") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      return try #require(
        descendants(of: document).compactMap { $0 as? UITextField }.first { $0.isFirstResponder })
    }

    /// Replaces all of the field's text through `UITextInput`, as the keyboard does.
    func type(_ text: String, into editor: UITextField) {
      editor.selectedTextRange = editor.textRange(
        from: editor.beginningOfDocument, to: editor.endOfDocument)
      editor.insertText(text)
      deliverEditingChanged(of: editor)
    }

    /// Runs the field's `.editingChanged` actions. UIKit sends that event for typing, undo and
    /// redo through `UIApplication.sendAction`, which delivers nothing in this hostless process.
    func deliverEditingChanged(of editor: UITextField) {
      for case let target as NSObject in editor.allTargets {
        for action in editor.actions(forTarget: target, forControlEvent: .editingChanged) ?? [] {
          target.perform(NSSelectorFromString(action))
        }
      }
    }

    /// Selects all of the field's text and replaces it with marked (uncommitted IME) `text`, the
    /// caret after its first character.
    func markText(_ text: String, in editor: UITextField) {
      editor.selectedTextRange = editor.textRange(
        from: editor.beginningOfDocument, to: editor.endOfDocument)
      editor.setMarkedText(text, selectedRange: NSRange(location: 1, length: 0))
      deliverEditingChanged(of: editor)
    }

    /// Commits the marked text, as the IME does when the user confirms it.
    private func commitComposition(in editor: UITextField) {
      editor.unmarkText()
      deliverEditingChanged(of: editor)
    }

    private func expectOpenComposition(
      in editor: UITextField, mountedIn document: NativeDocumentView
    ) throws {
      #expect(editor.isDescendant(of: document))
      #expect(editor.isFirstResponder)
      #expect(editor.text == compositionText)
      #expect(editor.markedTextRange != nil)
      #expect(caretOffset(in: editor) == 1)
    }

    private func placeCaret(in editor: UITextField, atOffset offset: Int) {
      select(in: editor, offsets: offset..<offset)
    }

    /// Selects the UTF-16 `offsets` of the editor's text.
    private func select(in editor: UITextField, offsets: Range<Int>) {
      let start = editor.position(from: editor.beginningOfDocument, offset: offsets.lowerBound)
      let end = editor.position(from: editor.beginningOfDocument, offset: offsets.upperBound)
      #expect(start != nil && end != nil, "offsets \(offsets) lie outside \(editor.text ?? "")")
      if let start, let end { editor.selectedTextRange = editor.textRange(from: start, to: end) }
    }

    private func caretOffset(in editor: UITextField) -> Int? {
      selectedOffsets(in: editor)?.lowerBound
    }

    /// The UTF-16 offsets of the editor's selection.
    private func selectedOffsets(in editor: UITextField) -> Range<Int>? {
      guard let selection = editor.selectedTextRange else { return nil }
      let start = editor.offset(from: editor.beginningOfDocument, to: selection.start)
      let end = editor.offset(from: editor.beginningOfDocument, to: selection.end)
      return start..<end
    }

    /// The editor's draft replies, held until ``release()`` so a test can act while a draft is
    /// still in flight.
    final class HeldReplies {
      fileprivate var replies: [() -> Void] = []
      var count: Int { replies.count }

      func release() {
        for reply in replies { reply() }
        replies.removeAll()
      }
    }

    func holdReplies(of view: RemoteComposeNativePlayerView) throws -> HeldReplies {
      let submitDraft = try #require(view.textEditor.submitDraft)
      let held = HeldReplies()
      view.textEditor.submitDraft = { draft, componentID, reply in
        submitDraft(draft, componentID) { admission, textInput in
          held.replies.append { reply(admission, textInput) }
        }
      }
      return held
    }

    func mountedDocument(in view: RemoteComposeNativePlayerView) throws
      -> NativeDocumentView
    {
      try #require(view.subviews.compactMap { $0 as? NativeDocumentView }.first)
    }

    func label(in document: NativeDocumentView) throws -> UILabel {
      try #require(textLabel(in: document, componentID: Document.labelComponentID))
    }

    func mirror(in document: NativeDocumentView) throws -> UILabel {
      try #require(textLabel(in: document, componentID: Document.mirrorComponentID))
    }

    /// The VoiceOver element of the idle input `componentID` in `document`.
    func idleElement(
      in document: NativeDocumentView, inputID componentID: Int = Document.inputComponentID
    ) throws -> UIAccessibilityElement {
      try #require(
        readingOrder(of: document).lazy.compactMap { $0 as? UIAccessibilityElement }
          .first {
            $0.accessibilityIdentifier == NativeTextInputElement.identifierPrefix
              + String(componentID)
          })
    }

    /// The elements VoiceOver reads in `document`, in order.
    func readingOrder(of document: NativeDocumentView) -> [AnyObject] {
      (document.accessibilityElements ?? []).map { $0 as AnyObject }
    }

    func accessibilityElement(
      in document: NativeDocumentView, forComponentID componentID: Int
    ) -> UIAccessibilityElement? {
      (document.accessibilityElements ?? []).lazy.compactMap { $0 as? UIAccessibilityElement }
        .first { $0.accessibilityIdentifier?.hasSuffix("-\(componentID)") == true }
    }

    /// The message `onError` carries when the core's text input rule refuses `text`.
    private func refusal(of text: String) throws -> String? {
      let reason = try #require(NativeSwiftDocumentSession.textInputRefusal(text))
      return RemoteComposeNativePlayerError.decode(reason).errorDescription
    }

    func center(of view: UIView) -> CGPoint {
      CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    }

    /// `point` in `view`'s coordinates, converted to the root component's, where taps arrive.
    func pointInRoot(
      _ point: CGPoint, of view: UIView, in document: NativeDocumentView
    ) throws -> CGPoint {
      view.convert(point, to: try #require(document.subviews.first))
    }

    func textLabel(in view: UIView, componentID: Int) -> UILabel? {
      textLabels(in: view).first {
        $0.accessibilityIdentifier?.hasPrefix(
          "\(NativeTextLabel.identifierPrefix)\(componentID)-") == true
      }
    }

    private func textLabels(in view: UIView) -> [UILabel] {
      descendants(of: view).compactMap { $0 as? UILabel }
        .filter {
          $0.accessibilityIdentifier?.hasPrefix(NativeTextLabel.identifierPrefix) == true
        }
    }

    /// The component views that contain `view`, nearest first.
    func enclosingComponents(of view: UIView) -> [NativeComponentView] {
      sequence(first: view, next: \.superview).compactMap { $0 as? NativeComponentView }
    }

    func descendants(of view: UIView) -> [UIView] {
      view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
  }
#endif
