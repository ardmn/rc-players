import Foundation

/// The drafts a text editor queued and the document's answers: the text the document holds for the
/// open field, and whether an answer is outstanding. One serves every edit of one editor.
@MainActor
final class NativeTextDraftLedger {
  /// Drafts queued and not answered yet.
  private(set) var unansweredCount = 0
  /// The newest text received from the session or a displayed frame, and its revision.
  private(set) var confirmed = NativePlayerEngine.TextInputState(text: "", revision: 0)
  /// The newest text queued or confirmed, so an unchanged field is not queued twice.
  private(set) var newestDraft = ""
  /// Signalled whenever a draft is answered, for `waitUntilAnswered()`.
  private let answered = RemoteComposeNativeInputAvailability()

  /// The field now shows the document's text or has just opened on it.
  func fieldShows(_ state: NativePlayerEngine.TextInputState) {
    confirmed = state
    newestDraft = state.text
  }

  /// Whether the document's text at this revision is current enough for the field to show.
  func isCurrent(revision: UInt64) -> Bool {
    revision >= confirmed.revision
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

  /// Records the session's answer. After its last accepted or refused draft the field can show
  /// the current document text again. A deferred draft was replaced or dropped with the session.
  func record(
    _ admission: RemoteComposeNativeInputAdmission, textInput: NativePlayerEngine.TextInputState?
  ) -> Bool {
    unansweredCount -= 1
    answered.signal()
    guard admission != .deferred else { return false }
    if let textInput, isCurrent(revision: textInput.revision) { confirmed = textInput }
    guard unansweredCount == 0 else { return false }
    newestDraft = confirmed.text
    return true
  }

  /// Whether a field showing `fieldText` shows text the document has not accepted: a draft still
  /// unanswered, a composition (`fieldText` nil), or a draft the document did not take.
  func holdsUnacceptedText(_ fieldText: String?) -> Bool {
    guard unansweredCount == 0, let fieldText else { return true }
    return !NativeRedrawEquality.same(fieldText, confirmed.text)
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
