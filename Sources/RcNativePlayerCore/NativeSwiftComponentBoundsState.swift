import Foundation

/// One component's size and position animation, kept by the view that shows it, as AndroidX keeps
/// `mAnimateMeasure` on the component (Component.java:776-821 at eea249910d72).
@_spi(LayoutAnimation) public struct NativeSwiftComponentBoundsState: Sendable {
  /// What the state remembers about the component after a frame.
  struct Track: Equatable, Sendable {
    /// The bounds shown on the frame.
    var shownBounds: NativeSwiftComponentBounds
    /// Where layout put the component on the frame.
    var laidOutBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden, or not laid out, on the frame.
    var isHidden: Bool
    var motion: Motion?

    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil }
  }

  /// A track and the frame that laid it out.
  struct LaidOutTrack: Sendable {
    var track: Track
    var frameNumber: UInt64
  }

  /// The component it animates: a view reused for another one starts afresh.
  public let componentID: Int
  /// The track after the last frame that laid the component out.
  private var current: LaidOutTrack
  /// The track before that frame, which a second layout pass of the same frame starts from again.
  private var beforeFrame: LaidOutTrack?
  /// Whether it showed its laid-out bounds at once in `current`'s frame.
  private var isShownAtOnceInCurrentFrame: Bool

  /// The bounds shown on the last frame that laid it out.
  public var shownBounds: NativeSwiftComponentBounds { current.track.shownBounds }

  /// Whether a later frame would show other bounds with nothing new laid out.
  public var isMoving: Bool { current.track.isMoving }

  /// The frame that last laid it out or hid it.
  public var frameNumber: UInt64 { current.frameNumber }

  /// Whether it showed its laid-out bounds at once in `frame`.
  public func isShownAtOnce(in frame: NativeSwiftLayoutFrame) -> Bool {
    current.frameNumber == frame.number && isShownAtOnceInCurrentFrame
  }

  /// The state after `frame` laid the component out as `component`, from `previous`, its state
  /// before; nil for bounds that are not finite, which show as laid out and never animate.
  ///
  /// - Parameter containerShownAtOnce: Whether its container showed its own bounds at once in this
  ///   frame; its children then do too.
  public static func next(
    after previous: Self?, laidOut component: NativeSwiftLaidOutComponent,
    in frame: NativeSwiftLayoutFrame, containerShownAtOnce: Bool = false
  ) -> Self? {
    guard component.bounds.isFinite else { return nil }
    guard var state = previous, state.componentID == component.componentID else {
      return Self(
        componentID: component.componentID,
        current: LaidOutTrack(track: Track(settledAt: component), frameNumber: frame.number),
        beforeFrame: nil, isShownAtOnceInCurrentFrame: true)
    }

    if state.current.frameNumber != frame.number { state.beforeFrame = state.current }
    var previousTrack = state.beforeFrame?.track
    // Not placed on the last frame means it was gone or hidden there: it shows again at once.
    if let previousFrame = state.beforeFrame?.frameNumber, previousFrame + 1 < frame.number {
      previousTrack?.isHidden = true
    }
    let landsAtOnce = frame.landsAtOnce || containerShownAtOnce
    state.isShownAtOnceInCurrentFrame = showsAtOnce(
      after: previousTrack, laidOut: component, landsAtOnce: landsAtOnce)
    state.current = LaidOutTrack(
      track: nextTrack(
        after: previousTrack, laidOut: component, in: frame, landsAtOnce: landsAtOnce),
      frameNumber: frame.number)
    return state
  }

  /// Records that the component, laid out in `frame`, then hid itself (a collapsible container or
  /// an empty FitBox): it shows again at once.
  public mutating func hideInCurrentFrame(_ frame: NativeSwiftLayoutFrame) {
    guard current.frameNumber == frame.number else { return }

    let laidOut = current.track.laidOutBounds
    current.track = Track(shownBounds: laidOut, laidOutBounds: laidOut, isHidden: true, motion: nil)
    isShownAtOnceInCurrentFrame = true
  }

  /// Records that the component is hidden and not placed in `frame`: it shows again at once.
  public mutating func hideUnplaced(_ frame: NativeSwiftLayoutFrame) {
    guard current.frameNumber != frame.number else {
      hideInCurrentFrame(frame)
      return
    }

    var hidden = current.track
    hidden.isHidden = true
    hidden.motion = nil
    hidden.shownBounds = hidden.laidOutBounds
    beforeFrame = current
    current = LaidOutTrack(track: hidden, frameNumber: frame.number)
    isShownAtOnceInCurrentFrame = true
  }

  /// Whether a component shows its laid-out bounds at once: on its first layout, when the host
  /// changed the layout itself, and when it is hidden on this frame or was on the last.
  static func showsAtOnce(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent, landsAtOnce: Bool
  ) -> Bool {
    guard let previous else { return true }

    return landsAtOnce || component.isHidden || previous.isHidden
  }

  /// One component's track after `frame` laid it out as `component`.
  static func nextTrack(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent,
    in frame: NativeSwiftLayoutFrame, landsAtOnce: Bool
  ) -> Track {
    let laidOut = component.bounds
    guard var track = previous,
      !showsAtOnce(after: previous, laidOut: component, landsAtOnce: landsAtOnce)
    else {
      return Track(settledAt: component)
    }

    let timeSeconds = frame.timeSeconds
    track.laidOutBounds = laidOut
    let mayAnimate =
      frame.startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = track.motion
    if motion?.startSeconds == nil { motion?.startSeconds = frame.motionStartSeconds }
    switch motion {
    case .some(let running) where running.target == laidOut || !mayAnimate:
      // A running motion plays on to its target when the change may not animate, as AndroidX keeps
      // applying its AnimateMeasure (Component.java:776-821 at eea249910d72).
      break
    case .some(let running):
      motion = running.restarted(
        towards: laidOut, at: timeSeconds, shownBounds: track.shownBounds,
        clockWentBackSinceShown: frame.clockWentBack, startingAt: frame.motionStartSeconds,
        spec: component.animationSpec)
    case .none where mayAnimate && laidOut != track.shownBounds:
      motion = Motion(
        origin: track.shownBounds, target: laidOut, startSeconds: frame.motionStartSeconds,
        spec: component.animationSpec ?? .default)
    case .none:
      // Nothing to animate, or animations are off: the change shows on this frame.
      break
    }
    // A finished motion shows the latest layout, which differs from its target when it played on.
    let running = motion.flatMap { $0.isDone(at: timeSeconds) ? nil : $0 }
    track.shownBounds = running?.bounds(at: timeSeconds) ?? laidOut
    track.motion = running
    return track
  }
}

extension NativeSwiftComponentBoundsState.Track {
  /// A component shown where `component` is laid out, with nothing running.
  init(settledAt component: NativeSwiftLaidOutComponent) {
    self.init(
      shownBounds: component.bounds, laidOutBounds: component.bounds,
      isHidden: component.isHidden, motion: nil)
  }
}
