#if canImport(UIKit)
  import Foundation
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  @MainActor @Suite(.serialized) struct NativeUIKitTextInputTests {
    private typealias Document = TextInputTestDocument

    private let inputQueueCapacity = nativePlayerInputCapacity
    /// Writes queued past a full queue, so some wait for room while the edit is offered.
    private let writesBeyondQueueCapacity = 44
    /// Writes that keep a draft queued behind outstanding work, with room left in the queue.
    private let writesThatKeepADraftQueued = 32
    /// Below every component of both documents, so a tap there closes the editor.
    private let pointOutsideEveryComponent = CGPoint(x: 150, y: 96)
    private let compositionText = "漢字"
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
      #expect(editor.superview == nil)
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

    @Test func budgetRefusalLeavesEveryFixedTextPlacementUntouched() async throws {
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

    @Test func anInputHoldingMultilineTextReportsWhyItDoesNotOpen() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, _) = try await openEditable(
        data: Document.named(), onError: { errors.append($0) })
      defer { window.isHidden = true }
      #expect(await view.setString("two\nlines", for: Document.messageName))
      view.layoutIfNeeded()
      let document = try mountedDocument(in: view)
      let label = try label(in: document)

      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))

      try await waitUntil("the refusal is reported through onError") { !errors.isEmpty }
      #expect(try errors.first?.errorDescription == refusal(of: "two\nlines"))
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    @Test func aHostWriteTheFieldCannotHoldClosesTheEditor() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      #expect(await view.setString("two\nlines", for: Document.messageName))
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
      #expect(editor.superview == nil)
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
      #expect(editor.superview == nil)
      try await waitUntil("the hidden input's committed composition reaches the document") {
        textLabel(in: document, componentID: Document.mirrorComponentID)?.text == compositionText
      }
    }

    @Test func aFrameThatRemountsTheRootKeepsTheEditorAndItsPendingText() async throws {
      let siblingDrawTime: Float = 10_000
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let heldReplies = try holdReplies(of: document)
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

      #expect(editor.superview == nil)
      #expect(!editor.isFirstResponder)
      try await waitUntil("the replacement document opens") { !view.isOpeningDocument }
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    // MARK: Taps

    @Test func aTapWaitingForTheEditorOpensItAfterTheTreeIsRemounted() async throws {
      let siblingDrawTime: Float = 10_000
      let (view, window, document) = try await openEditable(
        data: Document.named(siblingDrawTime: siblingDrawTime))
      defer { window.isHidden = true }
      let loadEditorState = try #require(document.textEditor.loadEditorState)
      var heldOpen: CheckedContinuation<Void, Never>?
      document.textEditor.loadEditorState = { componentID in
        await withCheckedContinuation { heldOpen = $0 }
        return await loadEditorState(componentID)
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

    @Test func activatingTheInputsLabelForAccessibilityOpensTheEditor() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      #expect(readingOrder(of: document).contains { $0 === label })

      #expect(label.accessibilityActivate())

      try await waitUntil("activation opens the editor") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      #expect(label.isHidden)
    }

    @Test func activatingAnotherInputsLabelMovesTheEditorAndKeepsTheFirstDraft() async throws {
      let (_, window, document) = try await openEditable(data: Document.twoInputs())
      defer { window.isHidden = true }
      let firstLabel = try label(in: document)
      let secondLabel = try #require(
        textLabel(in: document, componentID: Document.secondLabelComponentID))
      let firstEditor = try await startEditing(document, on: firstLabel)
      firstEditor.text = "first draft"

      #expect(secondLabel.accessibilityActivate())

      try await waitUntil("the editor opens over the second input") { secondLabel.isHidden }
      let fields = descendants(of: document).compactMap { $0 as? UITextField }
      #expect(fields.count == 1)
      #expect(fields.first?.text == Document.secondInitialText)
      #expect(!firstLabel.isHidden)
      try await waitUntil("the first input's draft reaches the document") {
        firstLabel.text == "first draft"
      }
    }

    @Test func activatingALabelOutsideAnInputKeepsUIKitsDefault() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }

      #expect(try !mirror(in: document).accessibilityActivate())

      #expect(!descendants(of: document).contains { $0 is UITextField })
    }

    @Test func activatingALabelInsideAClickableBoxInTheInputKeepsUIKitsDefault() async throws {
      let (_, window, document) = try await openEditable(data: Document.labelInsideClickableBox())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let enclosing = enclosingComponents(of: label)
      let boxDepth = try #require(enclosing.firstIndex { $0.handlesTap })
      let inputDepth = try #require(enclosing.firstIndex { $0.isTextInput })
      #expect(boxDepth < inputDepth)

      #expect(!label.accessibilityActivate())

      #expect(!descendants(of: document).contains { $0 is UITextField })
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

    @Test func anIdleInputTakesKeyboardFocusUntilItsFieldOpens() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let input = try #require(enclosingComponents(of: label).first { $0.isTextInput })
      #expect(input.canBecomeFocused)

      _ = try await startEditing(document, on: label)

      #expect(!input.canBecomeFocused)
    }

    @Test func turningEditingOffTakesTheInputOutOfKeyboardFocus() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let input = try #require(
        enclosingComponents(of: try label(in: document)).first { $0.isTextInput })

      view.allowsDocumentTextEditing = false

      #expect(!input.canBecomeFocused)
    }

    @Test func anInputWithItsOwnClickTakesNoKeyboardFocus() async throws {
      let (_, window, document) = try await openEditable(data: Document.inputWithItsOwnClick())
      defer { window.isHidden = true }

      let input = try #require(
        enclosingComponents(of: try label(in: document)).first { $0.isTextInput })

      #expect(input.handlesTap)
      #expect(!input.canBecomeFocused)
    }

    @Test func aFieldUIKitEndsClosesNowAndLeavesItsInputAfterTheTurn() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let input = try #require(enclosingComponents(of: label).first { $0.isTextInput })
      let editor = try await startEditing(document, on: label)

      // UIKit ends editing this way when Tab moves focus off the field, inside a focus update.
      _ = editor.resignFirstResponder()

      #expect(editor.superview === input)
      #expect(input.activeTextField == nil)
      #expect(input.canBecomeFocused)
      #expect(!label.isHidden)
      #expect(!readingOrder(of: document).contains { $0 === editor })
      try await waitUntil("the closed field leaves its input") { editor.superview == nil }
    }

    @Test func aFieldUIKitEndsQueuesItsDraft() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      type("typed", into: editor)
      try await waitUntil("the typed draft is answered") { !view.hasOutstandingInput }

      editor.insertText(" more")
      _ = editor.resignFirstResponder()

      try await waitUntil("the closing draft reaches the document") { mirror.text == "typed more" }
    }

    @Test func aSecondOpenRequestReplacesTheFirstAndOpensOneField() async throws {
      let (_, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let label = try label(in: document)
      let labelCenter = try pointInRoot(center(of: label), of: label, in: document)
      let loadEditorState = try #require(document.textEditor.loadEditorState)
      var loadedStates = 0
      document.textEditor.loadEditorState = { componentID in
        let state = await loadEditorState(componentID)
        loadedStates += 1
        return state
      }

      document.textEditor.beginEditing(at: labelCenter)
      document.textEditor.beginEditing(at: labelCenter)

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
      let heldReplies = try holdReplies(of: document)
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

    // MARK: Queued input

    @Test(arguments: [false, true])
    func turningEditingOffAppliesNoDraftThatIsAlreadyQueued(turnedBackOn: Bool) async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let writes = switchBranches(of: view, times: writesThatKeepADraftQueued)

      let queuedAtDisable = await Task { @MainActor in
        let queued = view.queuedInputCount
        type("queued draft", into: editor)
        view.allowsDocumentTextEditing = false
        if turnedBackOn { view.allowsDocumentTextEditing = true }
        return queued
      }.value

      #expect(queuedAtDisable > 0)
      for write in writes { #expect(await write.value) }
      try await waitUntil("the queue drains") { !view.hasOutstandingInput }
      #expect(try mirror(in: mountedDocument(in: view)).text == Document.initialText)
      #expect(!descendants(of: view).contains { $0 is UITextField })
    }

    @Test func aDeferredEditKeepsItsDraftUntilTheQueueHasRoom() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let mirror = try mirror(in: document)
      let writes = switchBranches(of: view, times: inputQueueCapacity + writesBeyondQueueCapacity)

      let queuedAtEdit = await Task { @MainActor in
        let queued = view.queuedInputCount
        type("typed into a full queue", into: editor)
        return queued
      }.value

      #expect(queuedAtEdit == inputQueueCapacity)
      for write in writes { _ = await write.value }
      try await waitUntil("the deferred draft reaches the document as the queue drains") {
        mirror.text == "typed into a full queue"
      }
      #expect(editor.text == "typed into a full queue")
      #expect(editor.isFirstResponder)
    }

    @Test func closingWithAFullQueueRetainsTheFinalDraftUntilItIsAdmitted() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let mirror = try mirror(in: document)
      let writes = switchBranches(of: view, times: inputQueueCapacity + writesBeyondQueueCapacity)

      let queuedAtDismissal = await Task { @MainActor in
        let queued = view.queuedInputCount
        editor.text = "last draft"
        document.handleTap(at: pointOutsideEveryComponent)
        return queued
      }.value

      #expect(queuedAtDismissal == inputQueueCapacity)
      #expect(!editor.isFirstResponder)
      #expect(editor.superview == nil)
      for write in writes { _ = await write.value }
      try await waitUntil("the closing draft reaches the document as the queue drains") {
        mirror.text == "last draft"
      }
    }

    @Test(arguments: [false, true])
    func reopeningWaitsForThePreviousEditorWrite(alreadyOffered: Bool) async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let label = try label(in: document)
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label)
      let loadEditorState = try #require(document.textEditor.loadEditorState)
      var textAtReopen: String?
      var mirrorAtReopen: String?
      document.textEditor.loadEditorState = { componentID in
        let state = await loadEditorState(componentID)
        textAtReopen = state?.currentText
        mirrorAtReopen = mirror.text
        return state
      }
      let writes = switchBranches(of: view, times: writesThatKeepADraftQueued)

      let queuedAtDismissal = await Task { @MainActor in
        let queued = view.queuedInputCount
        editor.text = "final draft"
        if alreadyOffered { deliverEditingChanged(of: editor) }
        document.handleTap(at: pointOutsideEveryComponent)
        if let labelCenter = try? pointInRoot(center(of: label), of: label, in: document) {
          document.handleTap(at: labelCenter)
        }
        return queued
      }.value

      #expect(queuedAtDismissal > 0 && queuedAtDismissal < inputQueueCapacity)
      #expect(!editor.isFirstResponder)
      for write in writes { #expect(await write.value) }
      try await waitUntil("the second editor opens") { textAtReopen != nil }
      #expect(textAtReopen == "final draft")
      #expect(mirrorAtReopen == "final draft")
      #expect(descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder })
    }

    // MARK: Fixed text placements

    @Test(arguments: [TextInputTestDocument.Mirror.fixedSize, .wrapping])
    func successiveEditsPreserveUnrelatedLayoutOnlyForFixedText(
      mirror mirrorLayout: TextInputTestDocument.Mirror
    ) async throws {
      let (view, window, document) = try await openEditable(
        data: Document.fixedText(mirror: mirrorLayout))
      defer { window.isHidden = true }
      let label = try label(in: document)
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label)
      let root = try #require(document.subviews.first as? NativeComponentView)
      let unrelated = try #require(root.descendant(withID: Document.unrelatedBoxID))
      let originalFrame = unrelated.frame
      let originalMirrorWidth = try #require(mirror.superview).frame.width
      let unusedProposal = CGSize(width: 3_141, height: 2_718)
      let cachedSize = CGSize(width: 12, height: 34)
      let keepsLayout = mirrorLayout == .fixedSize

      for draft in ["s", "longer draft"] {
        unrelated.layoutCache.store(cachedSize, for: unusedProposal)

        type(draft, into: editor)

        try await waitUntil("the ordinary text input path admits this edit") {
          mirror.text == draft && !view.hasOutstandingInput
        }
        view.layoutIfNeeded()
        #expect(editor.isFirstResponder)
        #expect(label.isHidden)
        #expect(document.accessibilityElements?.contains { ($0 as? UIView) === mirror } == true)
        #expect(unrelated.layoutCache.size(for: unusedProposal) == (keepsLayout ? cachedSize : nil))
        if keepsLayout {
          #expect(unrelated.frame == originalFrame)
          #expect(mirror.superview?.frame.width == originalMirrorWidth)
        }
      }
      if !keepsLayout {
        #expect(mirror.superview?.frame.width != originalMirrorWidth)
      }
    }

    // MARK: - Test utilities

    /// Opens `data` editable in a key window and returns the player, its window (hide it when
    /// done) and the mounted document view.
    private func openEditable(
      data: Data, limits: RemoteComposeNativeExecutionLimits = .init(),
      onError: @escaping (RemoteComposeNativePlayerError) -> Void = { _ in }
    ) async throws -> (RemoteComposeNativePlayerView, UIWindow, NativeDocumentView) {
      let view = RemoteComposeNativePlayerView(
        data: data, executionLimits: limits, resourceResolver: nil, onError: onError)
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
    private func startEditing(_ document: NativeDocumentView, on label: UILabel) async throws
      -> UITextField
    {
      document.handleTap(at: try pointInRoot(center(of: label), of: label, in: document))
      try await waitUntil("UIKit text field becomes first responder") {
        descendants(of: document).contains { $0 is UITextField && $0.isFirstResponder }
      }
      return try #require(descendants(of: document).compactMap { $0 as? UITextField }.first)
    }

    /// Replaces all of the field's text through `UITextInput`, as the keyboard does.
    private func type(_ text: String, into editor: UITextField) {
      editor.selectedTextRange = editor.textRange(
        from: editor.beginningOfDocument, to: editor.endOfDocument)
      editor.insertText(text)
      deliverEditingChanged(of: editor)
    }

    /// Runs the field's `.editingChanged` actions. UIKit sends that event for typing, undo and
    /// redo through `UIApplication.sendAction`, which delivers nothing in this hostless process.
    private func deliverEditingChanged(of editor: UITextField) {
      for case let target as NSObject in editor.allTargets {
        for action in editor.actions(forTarget: target, forControlEvent: .editingChanged) ?? [] {
          target.perform(NSSelectorFromString(action))
        }
      }
    }

    /// Selects all of the field's text and replaces it with marked (uncommitted IME) `text`, the
    /// caret after its first character.
    private func markText(_ text: String, in editor: UITextField) {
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
      guard let caret = editor.position(from: editor.beginningOfDocument, offset: offset) else {
        return
      }
      editor.selectedTextRange = editor.textRange(from: caret, to: caret)
    }

    private func caretOffset(in editor: UITextField) -> Int? {
      editor.selectedTextRange.map { editor.offset(from: editor.beginningOfDocument, to: $0.start) }
    }

    /// The editor's draft replies, held until ``release()`` so a test can act while a draft is
    /// still in flight.
    private final class HeldReplies {
      fileprivate var replies: [() -> Void] = []
      var count: Int { replies.count }

      func release() {
        for reply in replies { reply() }
        replies.removeAll()
      }
    }

    private func holdReplies(of document: NativeDocumentView) throws -> HeldReplies {
      let submitDraft = try #require(document.textEditor.submitDraft)
      let held = HeldReplies()
      document.textEditor.submitDraft = { draft, componentID, reply in
        submitDraft(draft, componentID) { admission in held.replies.append { reply(admission) } }
      }
      return held
    }

    /// Writes `branch` `times` times, alternating 0 and 1, each as its own task, to fill the
    /// input queue ahead of an edit.
    private func switchBranches(
      of view: RemoteComposeNativePlayerView, times: Int
    ) -> [Task<Bool, Never>] {
      (0..<times).map { index in
        Task { @MainActor in await view.setInteger(index % 2, for: Document.branchName) }
      }
    }

    private func mountedDocument(in view: RemoteComposeNativePlayerView) throws
      -> NativeDocumentView
    {
      try #require(view.subviews.compactMap { $0 as? NativeDocumentView }.first)
    }

    private func label(in document: NativeDocumentView) throws -> UILabel {
      try #require(textLabel(in: document, componentID: Document.labelComponentID))
    }

    private func mirror(in document: NativeDocumentView) throws -> UILabel {
      try #require(textLabel(in: document, componentID: Document.mirrorComponentID))
    }

    /// The elements VoiceOver reads in `document`, in order.
    private func readingOrder(of document: NativeDocumentView) -> [AnyObject] {
      (document.accessibilityElements ?? []).map { $0 as AnyObject }
    }

    private func accessibilityElement(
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

    private func center(of view: UIView) -> CGPoint {
      CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    }

    /// `point` in `view`'s coordinates, converted to the root component's, where taps arrive.
    private func pointInRoot(
      _ point: CGPoint, of view: UIView, in document: NativeDocumentView
    ) throws -> CGPoint {
      view.convert(point, to: try #require(document.subviews.first))
    }

    private func textLabel(in view: UIView, componentID: Int) -> UILabel? {
      textLabels(in: view).first {
        $0.accessibilityIdentifier?.hasPrefix("rc-native-text-\(componentID)-") == true
      }
    }

    private func textLabels(in view: UIView) -> [UILabel] {
      descendants(of: view).compactMap { $0 as? UILabel }
        .filter { $0.accessibilityIdentifier?.hasPrefix("rc-native-text-") == true }
    }

    /// The component views that contain `view`, nearest first.
    private func enclosingComponents(of view: UIView) -> [NativeComponentView] {
      sequence(first: view, next: \.superview).compactMap { $0 as? NativeComponentView }
    }

    private func descendants(of view: UIView) -> [UIView] {
      view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
  }
#endif
