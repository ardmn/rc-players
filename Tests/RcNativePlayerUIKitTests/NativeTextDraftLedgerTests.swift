import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

@MainActor @Suite struct NativeTextDraftLedgerTests {
  private let documentText = "document"
  /// The session's draft count when the field opened, and after the next accepted draft.
  private let editNumberAtOpen: UInt64 = 3
  private var editNumberOfTheNextDraft: UInt64 { editNumberAtOpen + 1 }

  private func ledgerShowingDocumentText() -> NativeTextDraftLedger {
    let ledger = NativeTextDraftLedger()
    ledger.fieldOpens(documentText: documentText, editNumber: editNumberAtOpen)
    return ledger
  }

  @Test func theFieldsUnchangedTextIsNotQueued() {
    let ledger = ledgerShowingDocumentText()

    #expect(!ledger.queue(documentText))
    #expect(ledger.unansweredCount == 0)
  }

  @Test func aDraftIsQueuedOnceUntilItChanges() {
    let ledger = ledgerShowingDocumentText()

    #expect(ledger.queue("draft"))
    #expect(!ledger.queue("draft"))
    #expect(ledger.queue("newer"))
    #expect(ledger.unansweredCount == 2)
  }

  @Test func anAcceptedDraftIsTheTextTheDocumentHolds() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("draft")

    let showsDocumentText = ledger.record(
      .accepted, to: "draft", editNumber: editNumberOfTheNextDraft)

    #expect(!showsDocumentText)
    #expect(ledger.acceptedText == "draft")
    #expect(!ledger.holdsUnacceptedText("draft"))
  }

  @Test func aFrameIsCurrentFromTheOpenUntilADraftIsAcceptedPastIt() {
    let ledger = ledgerShowingDocumentText()

    #expect(!ledger.isCurrent(frameEditNumber: editNumberAtOpen - 1))
    #expect(ledger.isCurrent(frameEditNumber: editNumberAtOpen))
    _ = ledger.queue("draft")
    _ = ledger.record(.accepted, to: "draft", editNumber: editNumberOfTheNextDraft)

    #expect(!ledger.isCurrent(frameEditNumber: editNumberAtOpen))
    #expect(ledger.isCurrent(frameEditNumber: editNumberOfTheNextDraft))
  }

  @Test func aRefusedDraftLeavesTheCurrentFramesAsTheyWere() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")

    _ = ledger.record(.refused, to: "refused", editNumber: nil)

    #expect(ledger.isCurrent(frameEditNumber: editNumberAtOpen))
  }

  @Test func aRefusedLastDraftGivesWayAndCanBeQueuedAgain() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")

    let showsDocumentText = ledger.record(.refused, to: "refused", editNumber: nil)

    #expect(showsDocumentText)
    #expect(ledger.acceptedText == documentText)
    #expect(ledger.queue("refused"))
  }

  @Test func aRefusedDraftWithANewerOneQueuedDoesNotGiveWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")
    _ = ledger.queue("newer")

    let showsDocumentText = ledger.record(.refused, to: "refused", editNumber: nil)

    #expect(!showsDocumentText)
    #expect(!ledger.queue("newer"))
  }

  @Test func aDeferredDraftNeverGivesWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("replaced")

    #expect(!ledger.record(.deferred, to: "replaced", editNumber: nil))
    #expect(ledger.acceptedText == documentText)
  }

  @Test func aFieldHoldsUnacceptedTextWhileADraftIsUnansweredOrComposing() {
    let ledger = ledgerShowingDocumentText()

    #expect(!ledger.holdsUnacceptedText(documentText))
    #expect(ledger.holdsUnacceptedText(nil))
    #expect(ledger.holdsUnacceptedText("typed"))
    _ = ledger.queue("typed")
    #expect(ledger.holdsUnacceptedText(documentText))
  }

  @Test func waitingReturnsOnceTheLastDraftIsAnswered() async {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("first")
    _ = ledger.queue("second")
    var waitReturned = false
    let waiter = Task { @MainActor in
      await ledger.waitUntilAnswered()
      waitReturned = true
    }

    _ = ledger.record(.accepted, to: "first", editNumber: editNumberOfTheNextDraft)
    _ = ledger.record(.accepted, to: "second", editNumber: editNumberOfTheNextDraft + 1)

    await waiter.value
    #expect(waitReturned)
    #expect(ledger.unansweredCount == 0)
  }
}
