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
  /// Whether every component shows its laid-out bounds at once: the host changed the layout.
  public let landsAtOnce: Bool
  /// Whether a layout change may start or retarget a motion (AndroidX `isAnimationEnabled`).
  let startsMotion: Bool
}

/// The frames of one document's layout animations. A host calls `beginFrame(at:)` once per frame,
/// then takes `frameForLayout()` for each container it lays out; the animations themselves live
/// on the views, as `NativeSwiftComponentBoundsState`.
@_spi(LayoutAnimation) public struct NativeSwiftLayoutFrameClock: Sendable {
  /// The frame being laid out.
  private var frameNumber: UInt64 = 0
  /// Whether a layout pass used the current frame. A frame no pass used is not counted, so a
  /// component laid out on the last used frame still counts as laid out.
  private var hasLaidOutCurrentFrame = false
  /// The current frame's time; the last finite one when the host passed a non-finite time.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether the current frame's time is finite: only then can a motion start on it.
  private var frameTimeIsFinite = true
  /// Whether, and on which frame, layouts land at once.
  private var landing = Landing.none

  /// Whether a layout change may start or retarget a motion; off under Reduce Motion. A new target
  /// then shows at once, and the host lands the running motions when the setting turns on.
  public var animationsEnabled = true

  public init() {}

  /// Starts the next frame at `timeSeconds`.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    frameTimeIsFinite = timeSeconds.isFinite
    if frameTimeIsFinite { frameTimeSeconds = timeSeconds }
    guard hasLaidOutCurrentFrame else { return }

    hasLaidOutCurrentFrame = false
    frameNumber += 1
  }

  /// Shows every component placed from now until the next frame at its new bounds without
  /// animating: the host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landing = .requested
  }

  /// The current frame, for a layout pass; one that places a component takes up a landing request.
  public mutating func frameForLayout(placesComponents: Bool) -> NativeSwiftLayoutFrame {
    hasLaidOutCurrentFrame = true
    if placesComponents, case .requested = landing { landing = .onFrame(frameNumber) }
    return currentFrame
  }

  /// Whether a component laid out in frame `number` was laid out on this frame or the last one
  /// that laid anything out: a component no container lays out any more stops asking for frames.
  public func isCurrent(laidOutIn number: UInt64) -> Bool {
    number + 1 >= frameNumber
  }

  /// The current frame, without marking it used.
  public var currentFrame: NativeSwiftLayoutFrame {
    NativeSwiftLayoutFrame(
      number: frameNumber, timeSeconds: frameTimeSeconds,
      motionStartSeconds: frameTimeIsFinite ? frameTimeSeconds : nil,
      landsAtOnce: landing == .onFrame(frameNumber),
      startsMotion: animationsEnabled)
  }
}

extension NativeSwiftLayoutFrameClock {
  /// A host's request to land layouts at once.
  private enum Landing: Equatable, Sendable {
    case none
    /// Asked by `landUntilNextFrame()`; taken up by the next pass that places a component.
    case requested
    /// Every pass of this frame lands.
    case onFrame(UInt64)
  }
}
