import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

@MainActor @Suite struct NativeTextDraftLedgerTests {
  private let documentText = "document"

  private func ledgerShowingDocumentText() -> NativeTextDraftLedger {
    let ledger = NativeTextDraftLedger()
    ledger.fieldShows(documentText: documentText)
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

    let showsDocumentText = ledger.record(.accepted, to: "draft")

    #expect(!showsDocumentText)
    #expect(ledger.acceptedText == "draft")
    #expect(!ledger.holdsUnacceptedText("draft"))
  }

  @Test func aRefusedLastDraftGivesWayAndCanBeQueuedAgain() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")

    let showsDocumentText = ledger.record(.refused, to: "refused")

    #expect(showsDocumentText)
    #expect(ledger.acceptedText == documentText)
    #expect(ledger.queue("refused"))
  }

  @Test func aRefusedDraftWithANewerOneQueuedDoesNotGiveWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")
    _ = ledger.queue("newer")

    let showsDocumentText = ledger.record(.refused, to: "refused")

    #expect(!showsDocumentText)
    #expect(!ledger.queue("newer"))
  }

  @Test func aDeferredDraftNeverGivesWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("replaced")

    #expect(!ledger.record(.deferred, to: "replaced"))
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

    _ = ledger.record(.accepted, to: "first")
    _ = ledger.record(.accepted, to: "second")

    await waiter.value
    #expect(waitReturned)
    #expect(ledger.unansweredCount == 0)
  }
}
