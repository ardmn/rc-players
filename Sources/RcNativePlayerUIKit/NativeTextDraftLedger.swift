import Foundation

/// The drafts a text editor queued for its document and the answers to them: the text the document
/// holds for the open field, and whether any answer is still outstanding.
///
/// An editor opens only once every draft is answered, so it reads the text its predecessor's last
/// draft left; one ledger therefore serves every edit of one editor.
@MainActor
final class NativeTextDraftLedger {
  /// Drafts queued and not answered yet.
  private(set) var unansweredCount = 0
  /// The newest text the document accepted from the field or showed in it.
  private(set) var acceptedText = ""
  /// The newest text queued or accepted, so an unchanged field is not queued twice.
  private(set) var newestDraft = ""
  /// Signalled whenever a draft is answered, for `waitUntilAnswered()`.
  private let answered = RemoteComposeNativeInputAvailability()

  /// The field now shows `documentText`, the document's own text: an open, or a host write.
  func fieldShows(documentText: String) {
    acceptedText = documentText
    newestDraft = documentText
  }

  /// Records `draft` as queued.
  ///
  /// - Returns: `false`, recording nothing, when `draft` is the newest draft already.
  func queue(_ draft: String) -> Bool {
    guard !NativeRedrawEquality.same(draft, newestDraft) else { return false }
    newestDraft = draft
    unansweredCount += 1
    return true
  }

  /// Records the document's answer to `draft`.
  ///
  /// - Returns: Whether the field should show the document's text again: the document refused
  ///   the draft and nothing newer is queued. The draft is then no longer the newest, so the same
  ///   text typed again is queued again.
  func record(_ admission: RemoteComposeNativeInputAdmission, to draft: String) -> Bool {
    unansweredCount -= 1
    answered.signal()
    if admission == .accepted { acceptedText = draft }
    guard admission == .refused, unansweredCount == 0 else { return false }
    newestDraft = acceptedText
    return true
  }

  /// Whether a field showing `fieldText` shows text the document has not accepted: a draft still
  /// unanswered, a composition (`fieldText` nil), or a draft the document did not take.
  func holdsUnacceptedText(_ fieldText: String?) -> Bool {
    guard unansweredCount == 0, let fieldText else { return true }
    return !NativeRedrawEquality.same(fieldText, acceptedText)
  }

  /// Returns once every queued draft is answered, or the calling task is cancelled.
  func waitUntilAnswered() async {
    var mark = answered.mark
    while unansweredCount > 0, !Task.isCancelled {
      await answered.wait(after: mark)
      mark = answered.mark
    }
  }
}
