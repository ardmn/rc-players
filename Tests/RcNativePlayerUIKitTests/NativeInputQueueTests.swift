import Foundation
import Testing

@testable import RcNativePlayerUIKit

/// The input queue's contract: what joins it, what merges, and what it says about its contents.
@Suite struct NativeInputQueueTests {
  /// Small enough to fill by hand; the rules do not depend on the size.
  private let capacity = 2
  private let inputComponentID = 3
  private let otherInputComponentID = 4
  private let variableName = "label"

  @Test func scrollLayoutsNobodyAwaitsMergeIntoOne() {
    var queue = NativeInputQueue(capacity: capacity)

    _ = queue.append(pending(.scrollLayout(scrollLayout)))
    _ = queue.append(pending(.scrollLayout(scrollLayout)))

    #expect(queue.count == 1)
  }

  @Test func aNewerDraftOfTheSameInputReplacesTheQueuedOne() {
    var queue = NativeInputQueue(capacity: capacity)
    _ = queue.append(pending(draft("a", of: inputComponentID)))

    let admission = queue.append(pending(draft("ab", of: inputComponentID)))

    #expect(queue.count == 1)
    #expect(draftText(of: replacedDraft(admission)) == "a")
    #expect(draftText(of: queue.popFirst()) == "ab")
  }

  @Test func aDraftOfAnotherInputQueuesBehindTheFirst() {
    var queue = NativeInputQueue(capacity: capacity)
    _ = queue.append(pending(draft("a", of: inputComponentID)))

    let admission = queue.append(pending(draft("b", of: otherInputComponentID)))

    #expect(replacedDraft(admission) == nil)
    #expect(queue.count == 2)
  }

  @Test func aFullQueueDefersInputButNotADraft() {
    var queue = NativeInputQueue(capacity: capacity)
    for _ in 0..<capacity { _ = queue.append(pending(tap)) }

    let deferred = queue.append(pending(tap))
    let draftAdmission = queue.append(pending(draft("a", of: inputComponentID)))

    #expect(isFull(deferred))
    #expect(!isFull(draftAdmission))
    #expect(queue.count == capacity + 1)
    #expect(!queue.hasRoom)
  }

  @Test func onlyInputOtherThanDraftsAndScrollLayoutsInstallsAFrame() {
    var queue = NativeInputQueue(capacity: capacity + 1)
    _ = queue.append(pending(draft("a", of: inputComponentID)))
    _ = queue.append(pending(.scrollLayout(scrollLayout)))
    let installsBeforeTap = queue.holdsInputThatInstallsAFrame

    _ = queue.append(pending(tap))

    #expect(!installsBeforeTap)
    #expect(queue.holdsInputThatInstallsAFrame)
  }

  @Test func aDraftIsInputOtherThanAScrollLayout() {
    var queue = NativeInputQueue(capacity: capacity)
    _ = queue.append(pending(.scrollLayout(scrollLayout)))
    let otherBeforeDraft = queue.holdsInputOtherThanScrollLayout

    _ = queue.append(pending(draft("a", of: inputComponentID)))

    #expect(!otherBeforeDraft)
    #expect(queue.holdsInputOtherThanScrollLayout)
  }

  @Test func namedWritesAndDraftsJudgeTheirOwnFrame() {
    let judged: [NativePlayerEngine.Input] = [
      .setNamed(variableName, value: .text("edited")), .clearNamed(variableName),
      draft("a", of: inputComponentID),
    ]

    #expect(judged.allSatisfy(NativeInputQueue.judgesItsOwnFrame))
    #expect(!NativeInputQueue.judgesItsOwnFrame(tap))
  }

  // MARK: - Helpers

  private let scrollLayout = NativeScrollLayoutHandOff(measurements: [:], isShown: true)
  private var tap: NativePlayerEngine.Input {
    .gesture(.tap, componentID: inputComponentID, sample: nil)
  }

  private func draft(_ text: String, of componentID: Int) -> NativePlayerEngine.Input {
    .textInput(text, componentID: componentID)
  }

  /// A queued input with a writer awaiting its answer, unless it is a scroll layout.
  private func pending(_ input: NativePlayerEngine.Input) -> NativePendingInput {
    let reply: NativeInputReply = { _, _ in }
    return NativePendingInput(
      input: input, reply: input.isScrollLayout ? nil : reply, hostWrite: nil)
  }

  private func replacedDraft(_ admission: NativeInputQueue.Admission) -> NativePendingInput? {
    if case .queued(let replaced) = admission { replaced } else { nil }
  }

  private func isFull(_ admission: NativeInputQueue.Admission) -> Bool {
    if case .full = admission { true } else { false }
  }

  private func draftText(of pending: NativePendingInput?) -> String? {
    if case .textInput(let text, _) = pending?.input { text } else { nil }
  }
}
