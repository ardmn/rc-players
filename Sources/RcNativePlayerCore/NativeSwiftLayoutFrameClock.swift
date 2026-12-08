import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, Component.java
// `layout`, animation/AnimateMeasure.java) in our own words.

/// One frame as the bounds animations see it: which frame, at what time, and what the host asked.
@_spi(LayoutAnimation) public struct NativeSwiftLayoutFrame: Equatable, Sendable {
  /// Counts frames that laid something out; every layout pass of one frame shares it.
  public let number: UInt64
  /// The frame's time; the last finite one when the host passed a non-finite time.
  let timeSeconds: TimeInterval
  /// When a motion started on this frame starts; nil while no frame had a finite time.
  let motionStartSeconds: TimeInterval?
  /// Whether `timeSeconds` is earlier than the last frame a layout pass used.
  let clockWentBack: Bool
  /// Whether every component shows its laid-out bounds at once: the host changed the layout.
  let landsAtOnce: Bool
  /// Whether a layout change may start or retarget a motion (AndroidX `isAnimationEnabled`).
  let startsMotion: Bool
}

/// The frames of one document's layout animations. A host calls `beginFrame(at:)` once per frame,
/// then takes `frameForPlacement()` for each container it lays out; the animations themselves live
/// on the views, as `NativeSwiftComponentBoundsState`.
@_spi(LayoutAnimation) public struct NativeSwiftLayoutFrameClock: Sendable {
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's time; the last finite one when the host passed a non-finite time.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether the current frame's time is finite: only then can a motion start on it.
  private var frameTimeIsFinite = true
  /// The time of the last frame a layout pass used, before the current one.
  private var shownFrameTimeSeconds: TimeInterval?
  /// Set by `landUntilNextFrame()`: every component shows its new bounds at once until the frame
  /// after one that placed a component.
  private var landsAtOnce = false
  /// Whether a placement showed `landsAtOnce` in the current frame, so the next frame ends it.
  private var hasLandedCurrentFrame = false
  /// Whether a layout pass used the current frame; an unused frame is not counted.
  private var hasLaidOutCurrentFrame = false

  /// Whether a layout change may start or retarget a motion. Off, a running motion plays on to its
  /// old target, as AndroidX keeps applying its `AnimateMeasure` (Component.java:776-821).
  public var animationsEnabled = true

  public init() {}

  /// Starts the next frame at `timeSeconds`.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    if hasLaidOutCurrentFrame { shownFrameTimeSeconds = frameTimeSeconds }
    frameTimeIsFinite = timeSeconds.isFinite
    if frameTimeIsFinite { frameTimeSeconds = timeSeconds }
    guard hasLaidOutCurrentFrame else { return }

    hasLaidOutCurrentFrame = false
    frameNumber += 1
    if hasLandedCurrentFrame { landsAtOnce = false }
    hasLandedCurrentFrame = false
  }

  /// Shows every component placed until the next frame at its new bounds without animating: the
  /// host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landsAtOnce = true
    // A pass that landed an earlier request must not end this one at the next frame.
    hasLandedCurrentFrame = false
  }

  /// The current frame, for a layout pass that places components.
  public mutating func frameForPlacement() -> NativeSwiftLayoutFrame {
    hasLaidOutCurrentFrame = true
    if landsAtOnce { hasLandedCurrentFrame = true }
    return currentFrame
  }

  /// The current frame, for a pass that only hides components: it does not end a landing request.
  public mutating func frameForHiding() -> NativeSwiftLayoutFrame {
    hasLaidOutCurrentFrame = true
    return currentFrame
  }

  /// Whether a motion laid out in frame `number` still runs: it was laid out on this frame or the
  /// last one that laid anything out. A component no container lays out stops asking for frames.
  public func isCurrent(laidOutIn number: UInt64) -> Bool {
    number + 1 >= frameNumber
  }

  /// The current frame, without marking it used.
  public var currentFrame: NativeSwiftLayoutFrame {
    NativeSwiftLayoutFrame(
      number: frameNumber, timeSeconds: frameTimeSeconds,
      motionStartSeconds: frameTimeIsFinite ? frameTimeSeconds : nil,
      clockWentBack: shownFrameTimeSeconds.map { frameTimeSeconds < $0 } ?? false,
      landsAtOnce: landsAtOnce, startsMotion: animationsEnabled)
  }
}
