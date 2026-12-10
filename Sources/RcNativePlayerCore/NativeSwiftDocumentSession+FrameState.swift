import Foundation

/// What one frame walk keeps until its caller accepts or rejects it.
extension NativeSwiftDocumentSession {
  /// The animation and particle runtimes a frame advances, copied, so a frame that throws leaves
  /// them as it found them.
  struct FrameRuntimes {
    private let floatAnimations: [Int: NativeSwiftFloatAnimationRuntime]
    private let particleSystems: [Int: NativeSwiftParticleSystemRuntime]
    private let lastParticleFrameTime: TimeInterval?
    private let particleCompareFired: Bool

    /// What `session` holds now.
    init(of session: NativeSwiftDocumentSession) {
      floatAnimations = session.floatAnimationRuntimes.mapValues { $0.detachedCopy() }
      particleSystems = session.particleSystems.mapValues { $0.detachedCopy() }
      lastParticleFrameTime = session.lastParticleFrameTime
      particleCompareFired = session.particleCompareFired
    }

    /// Gives `session` these runtimes.
    func restore(into session: NativeSwiftDocumentSession) {
      session.floatAnimationRuntimes = floatAnimations
      session.particleSystems = particleSystems
      session.lastParticleFrameTime = lastParticleFrameTime
      session.particleCompareFired = particleCompareFired
    }
  }

  /// A frame `resolveFrame` walked, until its caller accepts or rejects it.
  struct ResolvedFrame {
    let timeSeconds: TimeInterval
    /// The walk state before the frame, which `reject` gives back.
    let before: WalkState
    /// The runtimes before the frame, which `reject` gives back.
    let runtimesBefore: FrameRuntimes
    /// The walk state the frame's walk started from; nil for a resolution that does not run the
    /// document (a probe, a scroll release), which leaves the paint passes the frame's.
    let start: WalkState?
    /// The frame's `RUN_ACTION` state; nil when it ran none.
    let actions: FrameActions?
  }

  /// One frame walk's or paint pass's `RUN_ACTION` state: what each action's runs change, before
  /// its first run, and the effects of the first runs.
  struct FrameActions {
    /// For each of `document.runActions`, nil until a run of it finishes.
    var writesBeforeFirstRun: [RunActionWrites?]
    /// The effects of each action's first finished run, in run order.
    var effects: [NativeSwiftEvent] = []
    /// Whether runs build effects: only in the first walk of an instant, never in a paint pass.
    let producesEffects: Bool

    /// Nil for a document without `RUN_ACTION`.
    init?(of document: ParsedDocument, producesEffects: Bool) {
      guard !document.runActions.isEmpty else { return nil }

      writesBeforeFirstRun = Array(repeating: nil, count: document.runActions.count)
      self.producesEffects = producesEffects
    }

    /// Gives `session` back what every action's first run wrote over, the last action's first.
    func restoreBeforeFirstRuns(into session: NativeSwiftDocumentSession) {
      for writes in writesBeforeFirstRun.reversed() { writes?.restore(into: session) }
    }
  }
}
