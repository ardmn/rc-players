#if canImport(Foundation)
  import Foundation

  /// Receives the document's answer to an input and, for an accepted editor draft, the number of
  /// drafts the session has taken with it (`NativePlayerEngine.Frame.textEditNumber`).
  typealias NativeInputReply = (
    _ admission: RemoteComposeNativeInputAdmission, _ textEditNumber: UInt64?
  ) -> Void

  struct NativePendingInput {
    let input: NativePlayerEngine.Input
    /// Receives the document's answer; nil for a gesture nobody awaits.
    let reply: NativeInputReply?
    /// For a write through `submit`, from the host that seeds reopens (`namedValueSeed`): which
    /// of that host's writes to the name it is (`hostWriteCounts`). Nil for a `set*` call or a
    /// gesture.
    let hostWrite: UInt64?
    /// How many times text editing had been turned off when this input was queued.
    var textEditingRevision: UInt64 = 0
  }

  /// The host input a presentation holds behind the one in flight, in arrival order, and the
  /// rules for what joins it: scroll layouts coalesce, a newer editor draft replaces a queued
  /// draft of the same input, and a draft is never deferred for room.
  struct NativeInputQueue {
    /// What ``append(_:)`` did with an input.
    enum Admission {
      /// Queued, possibly merged into the last input. `replacedDraft` is a draft of the same input
      /// that the new one took the place of; its writer is still to be answered.
      case queued(replacedDraft: NativePendingInput?)
      /// The queue is full; nothing changed.
      case full
    }

    private var inputs: NativeBoundedQueue<NativePendingInput>

    init(capacity: Int) {
      inputs = NativeBoundedQueue(capacity: capacity)
    }

    var count: Int { inputs.count }
    var isEmpty: Bool { inputs.isEmpty }
    /// Whether another input fits. A draft queued past the capacity can leave the queue full.
    var hasRoom: Bool { inputs.count < inputs.capacity }

    /// Whether input other than a scroll layout is queued.
    var holdsInputOtherThanScrollLayout: Bool { inputs.contains { !$0.input.isScrollLayout } }

    /// Whether queued input will install a frame of its own. A scroll layout may bring none, and a
    /// text draft may be refused or dropped, so a frame queued behind only those is installed
    /// rather than skipped.
    var holdsInputThatInstallsAFrame: Bool {
      inputs.contains { !$0.input.isScrollLayout && !$0.input.isTextInput }
    }

    /// Queues `pending` at the tail. One editor is open at a time and its drafts merge at the
    /// tail, so a draft, never deferred for room, takes the queue at most one input past its
    /// capacity.
    mutating func append(_ pending: NativePendingInput) -> Admission {
      var replacedDraft: NativePendingInput?
      let queued = inputs.append(pending, exceedingCapacity: pending.input.isTextInput) {
        last, next in
        if next.input.replacesDraft(last.input) {
          replacedDraft = last
          return next
        }
        return Self.coalescedScrollLayouts(last, next)
      }
      return queued ? .queued(replacedDraft: replacedDraft) : .full
    }

    mutating func popFirst() -> NativePendingInput? { inputs.popFirst() }

    /// Empties the queue, returning what it held in arrival order.
    mutating func removeAll() -> [NativePendingInput] { inputs.removeAll() }

    /// `earlier` and `later` as one queued input when both are scroll layouts, which nobody
    /// awaits: the engine then loads them in order with at most one resolve.
    private static func coalescedScrollLayouts(
      _ earlier: NativePendingInput, _ later: NativePendingInput
    ) -> NativePendingInput? {
      guard earlier.reply == nil, later.reply == nil,
        let input = earlier.input.coalescing(later.input)
      else { return nil }
      return NativePendingInput(input: input, reply: nil, hostWrite: nil)
    }

    /// Whether `input`'s frame is judged even when queued input will install a later one: a
    /// refused named write or draft is undone, so it must be the one refused.
    static func judgesItsOwnFrame(_ input: NativePlayerEngine.Input) -> Bool {
      switch input {
      case .setNamed, .clearNamed, .textInput: true
      default: false
      }
    }
  }

  extension NativePlayerEngine.Input {
    /// Whether this is a newer draft of the input `earlier` drafts, so it replaces `earlier` in the
    /// queue.
    func replacesDraft(_ earlier: Self) -> Bool {
      guard case .textInput(_, let componentID) = self,
        case .textInput(_, let earlierComponentID) = earlier
      else { return false }
      return componentID == earlierComponentID
    }
  }
#endif
