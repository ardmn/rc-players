import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

@MainActor @Suite struct NativeTextDraftLedgerTests {
  private let documentText = "document"
  /// The session revision when the field opened, and after its next reply.
  private let revisionAtOpen: UInt64 = 3
  private var revisionAtReply: UInt64 { revisionAtOpen + 1 }

  private func ledgerShowingDocumentText() -> NativeTextDraftLedger {
    let ledger = NativeTextDraftLedger()
    ledger.fieldShows(.init(text: documentText, revision: revisionAtOpen))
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
      .accepted, textInput: .init(text: "draft", revision: revisionAtReply))

    #expect(showsDocumentText)
    #expect(ledger.confirmed.text == "draft")
    #expect(!ledger.holdsUnacceptedText("draft"))
  }

  @Test func aFrameIsCurrentFromTheOpenUntilADraftIsAcceptedPastIt() {
    let ledger = ledgerShowingDocumentText()

    #expect(!ledger.isCurrent(revision: revisionAtOpen - 1))
    #expect(ledger.isCurrent(revision: revisionAtOpen))
    _ = ledger.queue("draft")
    _ = ledger.record(.accepted, textInput: .init(text: "draft", revision: revisionAtReply))

    #expect(!ledger.isCurrent(revision: revisionAtOpen))
    #expect(ledger.isCurrent(revision: revisionAtReply))
  }

  @Test func aRefusedDraftMovesTheFieldToTheRestoredSessionRevision() {
    let ledger = ledgerShowingDocumentText()
    let hostText = "new host text"
    _ = ledger.queue("refused")

    _ = ledger.record(.refused, textInput: .init(text: hostText, revision: revisionAtReply))

    #expect(ledger.confirmed.text == hostText)
    #expect(!ledger.isCurrent(revision: revisionAtOpen))
    #expect(ledger.isCurrent(revision: revisionAtReply))
  }

  @Test func aRefusedLastDraftGivesWayAndCanBeQueuedAgain() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")

    let showsDocumentText = ledger.record(.refused, textInput: nil)

    #expect(showsDocumentText)
    #expect(ledger.confirmed.text == documentText)
    #expect(ledger.queue("refused"))
  }

  @Test func aRefusedDraftWithANewerOneQueuedDoesNotGiveWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("refused")
    _ = ledger.queue("newer")

    let showsDocumentText = ledger.record(.refused, textInput: nil)

    #expect(!showsDocumentText)
    #expect(!ledger.queue("newer"))
  }

  @Test func aDeferredDraftNeverGivesWay() {
    let ledger = ledgerShowingDocumentText()
    _ = ledger.queue("replaced")

    #expect(!ledger.record(.deferred, textInput: nil))
    #expect(ledger.confirmed.text == documentText)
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

    _ = ledger.record(.accepted, textInput: .init(text: "first", revision: revisionAtReply))
    _ = ledger.record(.accepted, textInput: .init(text: "second", revision: revisionAtReply + 1))

    await waiter.value
    #expect(waitReturned)
    #expect(ledger.unansweredCount == 0)
  }
}
