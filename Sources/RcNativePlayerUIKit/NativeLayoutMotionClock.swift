import Foundation

/// The time size animations run on, counted from 0 on the first frame: document steps, plus system
/// steps while the document clock stands still. AndroidX times them on the system clock
/// (RemoteComposeView.java:1351).
struct NativeLayoutMotionClock {
  private var lastDocumentSeconds: TimeInterval?
  private var lastSystemSeconds: TimeInterval?
  /// The motion time last handed out; nil until a frame had a finite time to hand out.
  private var motionSeconds: TimeInterval?
  /// A clock jump exceeded the precision of the animator's whole milliseconds.
  private(set) var rebased = false
  /// System time counted since the document clock last moved; its next step already covers it.
  private var countedStillSeconds: TimeInterval = 0

  /// The motion time of a frame at `documentSeconds`, read at `systemSeconds`.
  mutating func motionSeconds(documentSeconds: TimeInterval, systemSeconds: TimeInterval)
    -> TimeInterval
  {
    let systemStep = lastSystemSeconds.map { max(systemSeconds - $0, 0) } ?? 0
    lastSystemSeconds = systemSeconds
    let documentStep = documentSeconds - (lastDocumentSeconds ?? .nan)
    let documentClockTurnedFinite = documentSeconds.isFinite && lastDocumentSeconds == nil
    let stepOverflowed =
      documentSeconds.isFinite && lastDocumentSeconds != nil && !documentStep.isFinite
    if documentSeconds.isFinite { lastDocumentSeconds = documentSeconds }
    let next: TimeInterval?
    switch (motionSeconds, documentStep.isFinite && documentStep != 0) {
    case (.none, _):
      // Relative to the first frame: a step added to a huge document time would round away.
      next = documentSeconds.isFinite ? 0 : (systemStep > 0 ? systemStep : nil)
    case (.some(let last), true) where documentStep > 0:
      next = last + max(documentStep - countedStillSeconds, 0)
      countedStillSeconds = 0
    case (.some(let last), true):
      // The document clock went back: motions go back with it, as on AndroidX.
      next = last + documentStep
      countedStillSeconds = 0
    case (.some(let last), false):
      // The document clock stood still, was NaN or just turned finite: system time carries on.
      next = last + systemStep
      countedStillSeconds = documentClockTurnedFinite ? 0 : countedStillSeconds + systemStep
    }
    let hasMillisecondPrecision = next.map { $0.isFinite && $0.ulp <= 0.001 } ?? true
    rebased = stepOverflowed || !hasMillisecondPrecision
    if rebased {
      motionSeconds = 0
      countedStillSeconds = 0
      return 0
    }
    motionSeconds = next
    return next ?? documentSeconds
  }
}
