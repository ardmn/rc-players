#if canImport(UIKit)
  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// Editor drafts in the player's input queue: order, merging, capacity, refusal and the reopen
  /// fence.
  extension NativeUIKitTextInputTests {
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
      // Later frames resolve the session again, so they show whatever the session kept.
      for write in switchBranches(of: view, times: 2) { #expect(await write.value) }
      try await waitUntil("the later frames are shown") { !view.hasOutstandingInput }
      #expect(try mirror(in: mountedDocument(in: view)).text == Document.initialText)
    }

    @Test func turningEditingOffWhileADraftsFrameIsValidatedAppliesNoDraft() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      view.onDiagnostics = { _ in view.allowsDocumentTextEditing = false }

      type("draft validated as editing turns off", into: editor)

      try await waitUntil("the draft is answered") {
        !view.allowsDocumentTextEditing && !view.hasOutstandingInput
      }
      view.onDiagnostics = { _ in }
      // A later frame resolves the session again, so it shows whatever the session kept.
      #expect(await view.setInteger(1, for: Document.branchName))
      try await waitUntil("the branch frame is shown") { !view.hasOutstandingInput }
      #expect(try mirror(in: mountedDocument(in: view)).text == Document.initialText)
    }

    @Test func aDraftPastTheLimitWithWritesQueuedBehindItIsRefusedAlone() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: textLimitBytes)
      let draftOverTheLimit = String(repeating: "x", count: 2 * textLimitBytes)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let writesAhead = switchBranches(of: view, times: writesThatKeepADraftQueued)

      let writesBehind = await Task { @MainActor in
        type(draftOverTheLimit, into: editor)
        return switchBranches(of: view, times: 2)
      }.value

      for write in writesAhead { _ = await write.value }
      for write in writesBehind { #expect(await write.value) }
      try await waitUntil("the queue drains") { !view.hasOutstandingInput }
      #expect(errors.count == 1)
      #expect(try mirror(in: mountedDocument(in: view)).text == Document.initialText)
    }

    @Test func anAcceptedDraftStaysVisibleWhenTheNextWriteFails() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: textLimitBytes)
      let rejectedWrite = String(repeating: "x", count: 2 * textLimitBytes)
      let acceptedDraft = "saved"
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))

      type(acceptedDraft, into: editor)
      #expect(view.enqueueForTesting(.setNamed(Document.messageName, value: .text(rejectedWrite))))
      try await waitUntil("the rejected write is reported and the queue drains") {
        !errors.isEmpty && !view.hasOutstandingInput
      }

      #expect(errors.count == 1)
      #expect(editor.text == acceptedDraft)
      let shownText = try mirror(in: mountedDocument(in: view)).text
      #expect(shownText == acceptedDraft)
    }

    @Test func anEditIntoAFullQueueIsQueuedOneBeyondItsCapacity() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let mirror = try mirror(in: document)
      let writes = switchBranches(of: view, times: inputQueueCapacity + writesBeyondQueueCapacity)

      let (queuedAtEdit, queuedAfterEdits) = await Task { @MainActor in
        let queued = view.queuedInputCount
        type("typed", into: editor)
        type("typed into a full queue", into: editor)
        return (queued, view.queuedInputCount)
      }.value

      #expect(queuedAtEdit == inputQueueCapacity)
      #expect(queuedAfterEdits == inputQueueCapacity + 1)
      for write in writes { _ = await write.value }
      try await waitUntil("the deferred draft reaches the document as the queue drains") {
        mirror.text == "typed into a full queue"
      }
      #expect(editor.text == "typed into a full queue")
      #expect(editor.isFirstResponder)
    }

    @Test func aDraftTypedIntoAFullQueueIsAppliedBeforeInputQueuedAfterIt() async throws {
      let actionComponentID = 10
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput, actionComponentID: actionComponentID))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let writes = switchBranches(of: view, times: inputQueueCapacity + writesBeyondQueueCapacity)
      var applied: [String] = []
      view.onInputApplied = { input in
        switch input {
        case .textInput(let text, _): applied.append(text)
        case .gesture: applied.append("action")
        default: break
        }
      }

      let offering = await Task { @MainActor in
        // Created first, so it is the first to wait for room and takes the first freed slot.
        let offering = Task { @MainActor in
          await self.offerAction(
            componentID: actionComponentID, in: view,
            maximumOffers: inputQueueCapacity + writesBeyondQueueCapacity)
        }
        type("typed into a full queue", into: editor)
        return offering
      }.value

      #expect(await offering.value)
      for write in writes { _ = await write.value }
      try await waitUntil("the queue drains") { !view.hasOutstandingInput }
      #expect(applied == ["typed into a full queue", "action"])
    }

    @Test func draftsTypedWhileOneIsQueuedMergeIntoTheNewest() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let label = try label(in: document)
      let editor = try await startEditing(document, on: label)
      var appliedDrafts: [String] = []
      view.onInputApplied = { input in
        if case .textInput(let text, _) = input { appliedDrafts.append(text) }
      }
      let writes = switchBranches(of: view, times: writesThatKeepADraftQueued)

      let (queuedBefore, queuedAfter) = await Task { @MainActor in
        let queued = view.queuedInputCount
        for draft in ["a", "ab", "abc"] { type(draft, into: editor) }
        return (queued, view.queuedInputCount)
      }.value

      #expect(queuedAfter == queuedBefore + 1)
      for write in writes { #expect(await write.value) }
      try await waitUntil("the newest draft is answered") { !view.hasOutstandingInput }
      #expect(appliedDrafts == ["abc"])

      document.handleTap(at: pointOutsideEveryComponent)
      let reopened = try await startEditing(document, on: label)

      #expect(reopened.text == "abc")
      #expect(appliedDrafts == ["abc"])
    }

    @Test func aRefusedDraftKeepsTheNewerDraftQueuedBehindIt() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let mirror = try mirror(in: document)
      let editor = try await startEditing(document, on: label(in: document))
      view.onInputApplied = { input in
        guard case .textInput(let text, _) = input, text == draftOverTheLimit else { return }
        type("newer", into: editor)
      }

      type(draftOverTheLimit, into: editor)

      try await waitUntil("the refusal is reported and the newer draft is answered") {
        !errors.isEmpty && !view.hasOutstandingInput
      }
      #expect(editor.text == "newer")
      #expect(mirror.text == "newer")
    }

    @Test func aRefusedDraftLeavesTheFieldAloneWhileANewerDraftIsUnanswered() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      let (view, window, document) = try await openEditable(
        data: Document.named(), limits: limits)
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let submitDraft = try #require(view.textEditor.submitDraft)
      var heldReplies: [(admission: RemoteComposeNativeInputAdmission, release: () -> Void)] = []
      view.textEditor.submitDraft = { draft, componentID, reply in
        submitDraft(draft, componentID) { admission, textInput in
          heldReplies.append((admission, { reply(admission, textInput) }))
        }
      }
      view.onInputApplied = { input in
        guard case .textInput(let text, _) = input, text == draftOverTheLimit else { return }
        view.onInputApplied = nil
        type("newer", into: editor)
        type(draftOverTheLimit, into: editor)
      }
      type(draftOverTheLimit, into: editor)
      try await waitUntil("all three drafts are answered, their replies held") {
        heldReplies.count == 3
      }
      let firstRefusal = try #require(heldReplies.firstIndex { $0.admission == .refused })

      heldReplies.remove(at: firstRefusal).release()

      #expect(editor.text == draftOverTheLimit)
      for held in heldReplies { held.release() }
      #expect(editor.text == Document.initialText)
    }

    @Test func aHostWriteAppliedAheadOfAQueuedDraftLeavesTheFieldAlone() async throws {
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      type("a", into: editor)
      try await waitUntil("the first draft is answered") { !view.hasOutstandingInput }
      var hostWriteApplied = false
      var fieldTextWhenTheDraftApplies: String?
      view.onInputApplied = { input in
        if input.isTextInput {
          fieldTextWhenTheDraftApplies = hostWriteApplied ? editor.text : nil
        } else {
          hostWriteApplied = true
        }
      }
      let hostWriteQueued = await Task { @MainActor in
        let hostWrite = NativePlayerEngine.Input.setNamed(
          Document.messageName, value: .text("from host"))
        let queued = view.enqueueForTesting(hostWrite)
        // Back to the accepted text, with that draft queued behind the host's write.
        type("ab", into: editor)
        type("a", into: editor)
        return queued
      }.value

      #expect(hostWriteQueued)
      try await waitUntil("the queued draft is answered") { !view.hasOutstandingInput }
      #expect(fieldTextWhenTheDraftApplies == "a")
      #expect(editor.text == "a")
      #expect(try mirror(in: mountedDocument(in: view)).text == "a")
    }

    @Test func retypingARefusedDraftQueuesItAgain() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      var errors: [RemoteComposeNativePlayerError] = []
      let (_, window, document) = try await openEditable(
        data: Document.named(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      type(draftOverTheLimit, into: editor)
      try await waitUntil("the refused draft gives way to the document's text") {
        errors.count == 1 && editor.text == Document.initialText
      }

      type(draftOverTheLimit, into: editor)

      try await waitUntil("the retyped draft is refused again and gives way again") {
        errors.count == 2 && editor.text == Document.initialText
      }
    }

    @Test func aWriteWaitingForRoomIsNotWokenWhileADraftKeepsTheQueueFull() async throws {
      let (view, window, document) = try await openEditable(
        data: Document.named(branches: .besideInput))
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let writes = switchBranches(of: view, times: inputQueueCapacity + writesBeyondQueueCapacity)

      let queuedAtWake = await Task { @MainActor in
        let availability = view.inputAvailability
        let mark = availability.mark
        type("typed into a full queue", into: editor)
        return Task { @MainActor in
          await availability.wait(after: mark)
          return view.queuedInputCount
        }
      }.value.value

      #expect(queuedAtWake < inputQueueCapacity)
      for write in writes { _ = await write.value }
      try await waitUntil("the queue drains") { !view.hasOutstandingInput }
    }

    @Test func aDraftIsWrittenToTheLiveSessionWithoutCopyingIt() async throws {
      let drafts = ["a", "ab", "abc"]
      let (view, window, document) = try await openEditable(data: Document.named())
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let workCount = try #require(view.sessionWorkCount)
      let copiesBefore = workCount.copies

      for draft in drafts {
        type(draft, into: editor)
        try await waitUntil("the draft is answered") { !view.hasOutstandingInput }
      }

      #expect(workCount.copies == copiesBefore)
      #expect(try mirror(in: mountedDocument(in: view)).text == "abc")
    }

    @Test func aDraftRefusedDuringACompositionIsQueuedAgainWhenRetyped() async throws {
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 40)
      let draftOverTheLimit = String(repeating: "x", count: 64)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(), limits: limits, onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let heldReplies = try holdReplies(of: view)
      type(draftOverTheLimit, into: editor)
      try await waitUntil("the draft is refused, its reply held") { heldReplies.count == 1 }
      markText("漢", in: editor)
      heldReplies.release()

      type(draftOverTheLimit, into: editor)

      try await waitUntil("the retyped draft is refused again, its reply held") {
        errors.count == 2 && heldReplies.count == 1
      }
      heldReplies.release()
      #expect(editor.text == Document.initialText)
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
      let loadEditorText = try #require(view.textEditor.loadEditorText)
      var textAtReopen: String?
      var mirrorAtReopen: String?
      view.textEditor.loadEditorText = { componentID in
        let loaded = await loadEditorText(componentID)
        textAtReopen = loaded?.state.text
        mirrorAtReopen = mirror.text
        return loaded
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

    @Test func aRefinedFrameOlderThanAnAcceptedDraftLeavesTheFieldAlone() async throws {
      let actionComponentID = 10
      let (view, window, _) = try await openEditable(
        data: Document.named(actionComponentID: actionComponentID, bindsRootWidth: true))
      defer { window.isHidden = true }
      view.contentSizing = .wrapContent
      window.layoutIfNeeded()
      let document = try mountedDocument(in: view)
      let editor = try await startEditing(document, on: label(in: document))
      type("ab", into: editor)
      try await waitUntil("ab is shown") {
        !view.hasOutstandingInput && (try? mirror(in: mountedDocument(in: view)).text) == "ab"
      }
      var fieldTextAfterTheRefine: String?
      // The tap's frame is not installed yet, so the shown frame predates the accepted "abc".
      view.onInputApplied = { input in
        guard case .gesture = input, fieldTextAfterTheRefine == nil else { return }
        window.frame.size.width -= self.narrowingThatRefinesTheShownFrame
        window.layoutIfNeeded()
        view.layoutIfNeeded()
        try? self.mountedDocument(in: view).layoutIfNeeded()
        fieldTextAfterTheRefine = editor.text
        self.type((editor.text ?? "") + "d", into: editor)
      }
      let action = try #require(
        accessibilityElement(in: document, forComponentID: actionComponentID))

      type("abc", into: editor)
      #expect(action.accessibilityActivate())

      try await waitUntil("the tap and the drafts are answered") {
        fieldTextAfterTheRefine != nil && !view.hasOutstandingInput
      }
      #expect(fieldTextAfterTheRefine == "abc")
      #expect(editor.text == "abcd")
      #expect(try mirror(in: mountedDocument(in: view)).text == "abcd")
    }

    @Test func aDraftRefusedBeforeTheAcceptedDraftsFrameIsShownKeepsTheAcceptedText()
      async throws
    {
      let actionComponentID = 10
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: textLimitBytes)
      let draftOverTheLimit = String(repeating: "x", count: 2 * textLimitBytes)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(actionComponentID: actionComponentID), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let action = try #require(
        accessibilityElement(in: document, forComponentID: actionComponentID))
      type("ab", into: editor)
      try await waitUntil("ab is answered") { !view.hasOutstandingInput }
      // Two taps around the refused draft: the second keeps the first tap's frame, the first one
      // with "abc", off the screen until after the refusal. It is applied after the refusal.
      var tapsApplied = 0
      var fieldTextAfterTheRefusal: String?
      view.onInputApplied = { input in
        switch input {
        case .textInput("abc", _):
          _ = action.accessibilityActivate()
          self.type(draftOverTheLimit, into: editor)
          _ = action.accessibilityActivate()
        case .gesture:
          tapsApplied += 1
          if tapsApplied == 2 { fieldTextAfterTheRefusal = editor.text }
        default:
          break
        }
      }

      type("abc", into: editor)

      try await waitUntil("the refusal is reported and the taps are answered") {
        !errors.isEmpty && tapsApplied == 2 && !view.hasOutstandingInput
      }
      #expect(fieldTextAfterTheRefusal == "abc")
      #expect(editor.text == "abc")
    }

    @Test func aRefusedDraftRestoresAHostWriteBeforeItsFrameIsShown() async throws {
      let actionComponentID = 10
      let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: textLimitBytes)
      let draftOverTheLimit = String(repeating: "x", count: 2 * textLimitBytes)
      var errors: [RemoteComposeNativePlayerError] = []
      let (view, window, document) = try await openEditable(
        data: Document.named(actionComponentID: actionComponentID), limits: limits,
        onError: { errors.append($0) })
      defer { window.isHidden = true }
      let editor = try await startEditing(document, on: label(in: document))
      let action = try #require(
        accessibilityElement(in: document, forComponentID: actionComponentID))
      var textAfterRefusal: String?
      let continuedText = Self.hostText + "!"
      view.onInputApplied = { input in
        switch input {
        case .setNamed(Document.messageName, _):
          self.type(draftOverTheLimit, into: editor)
          #expect(action.accessibilityActivate())
        case .gesture:
          guard textAfterRefusal == nil else { return }
          textAfterRefusal = editor.text
          self.type((editor.text ?? "") + "!", into: editor)
        default:
          break
        }
      }

      #expect(await view.setString(Self.hostText, for: Document.messageName))
      try await waitUntil("the refusal is reported and the new draft is accepted") {
        !errors.isEmpty && !view.hasOutstandingInput
      }
      #expect(textAfterRefusal == Self.hostText)
      #expect(editor.text == continuedText)
      #expect(try mirror(in: mountedDocument(in: view)).text == continuedText)
    }

    // MARK: - Test utilities

    /// Activates `componentID`'s action each time the input queue gives up an input, until the
    /// action is queued. A full queue always has an input to give up, so this never waits on an
    /// idle player.
    ///
    /// - Returns: Whether the action was queued; false as soon as it is not queued into room.
    private func offerAction(
      componentID: Int, in view: RemoteComposeNativePlayerView, maximumOffers: Int
    ) async -> Bool {
      let availability = view.inputAvailability
      var mark = availability.mark
      for _ in 0..<maximumOffers where !availability.isClosed {
        await availability.wait(after: mark)
        mark = availability.mark
        guard let document = try? mountedDocument(in: view),
          let action = accessibilityElement(in: document, forComponentID: componentID)
        else { return false }
        let queuedBefore = view.queuedInputCount
        _ = action.accessibilityActivate()
        if view.queuedInputCount > queuedBefore { return true }
        if queuedBefore < inputQueueCapacity { return false }
      }
      return false
    }

    /// A string limit with room for the document's few short strings but not for a draft of twice
    /// this many bytes.
    private var textLimitBytes: Int { 40 }

    /// How much narrower the window gets, so the root's bound width changes and the shown frame is
    /// refined.
    private var narrowingThatRefinesTheShownFrame: CGFloat { 20 }

    /// Writes `branch` `times` times, alternating 0 and 1, each as its own task, to fill the
    /// input queue ahead of an edit.
    private func switchBranches(
      of view: RemoteComposeNativePlayerView, times: Int
    ) -> [Task<Bool, Never>] {
      (0..<times).map { index in
        Task { @MainActor in await view.setInteger(index % 2, for: Document.branchName) }
      }
    }
  }
#endif
