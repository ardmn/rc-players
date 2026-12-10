import Foundation

/// A frame's state: the frame a host shows, and the `RUN_ACTION` state of a walk.
extension NativeSwiftDocumentSession {
  /// The frame a host shows: everything a paint of it reads, its effects, and what tells a repeat
  /// of its instant. Built on a candidate copy and published once its snapshot succeeded.
  struct AcceptedFrame {
    let timeSeconds: TimeInterval
    let wallClock: NativeSwiftWallClock?
    /// The walk state the frame's walk started from, which its paint passes start from.
    let start: WalkState
    /// The walk state the frame left; a repeat of its instant replays the changes since.
    let end: WalkState
    /// The host's measurements the frame resolved with, which probes and releases reuse.
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    /// What the frame's `publishComponentValues` gave each of `document.componentValues`.
    let publishedComponentValues: [Float?]
    /// The particle variables as the frame's particles left them.
    let particleValues: [(variableID: Int, values: TableValues)]
    /// Each impulse's phase in the frame.
    let impulsePhases: [Int: NativeSwiftImpulsePhase]
    /// The frame's run action and frame effects; nil for a repeat of the instant before it.
    let effects: [NativeSwiftEvent]?
    let snapshot: NativeSwiftDocumentSnapshot
  }

  /// A frame `resolveFrame` walked.
  struct ResolvedFrame {
    /// The walk state the frame's walk started from.
    let start: WalkState
    /// The effects of its run actions; nil for a repeat of the accepted frame's instant.
    let runActionEffects: [NativeSwiftEvent]?
  }

  /// One frame walk's or paint pass's `RUN_ACTION` state: what each action's runs change, before
  /// its first run, and the effects of its run at its document position.
  struct FrameActions {
    /// For each of `document.runActions`, nil until a run of it finishes.
    var writesBeforeFirstRun: [RunActionWrites?]
    /// The effects of the runs in the wire-order walk, in document order.
    var effects: [NativeSwiftEvent] = []
    /// Whether runs build effects: only in the first walk of an instant, never in a paint pass.
    let producesEffects: Bool
    /// Whether the settle walk runs the actions now, for their values only.
    var isSettling = false

    /// Nil for a document without `RUN_ACTION`.
    init?(of document: ParsedDocument, producesEffects: Bool) {
      guard !document.runActions.isEmpty else { return nil }

      writesBeforeFirstRun = Array(repeating: nil, count: document.runActions.count)
      self.producesEffects = producesEffects
    }
  }
}
