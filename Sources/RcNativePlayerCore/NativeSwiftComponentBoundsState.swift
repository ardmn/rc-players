import Foundation

/// One component's size and position animation, kept by the view that shows it, as AndroidX keeps
/// `mAnimateMeasure` on the component (Component.java:776-821 at eea249910d72).
@_spi(LayoutAnimation) public struct NativeSwiftComponentBoundsState: Sendable {
  /// The component it animates: a view reused for another one starts afresh.
  public let componentID: Int
  /// Where layout last put it; nil while hidden, so its next layout shows at once.
  private var laidOutBounds: NativeSwiftComponentBounds?
  /// The bounds shown on the last frame that laid it out.
  public private(set) var shownBounds: NativeSwiftComponentBounds
  /// When `shownBounds` was shown: a clock that went back since keeps them instead of replaying.
  private var shownAtSeconds: TimeInterval
  private var motion: Motion?
  /// The frame in which it last showed its laid-out bounds at once; later passes of that frame,
  /// and its children, show theirs at once too.
  private var shownAtOnceFrameNumber: UInt64
  /// The last frame that laid it out or hid it.
  public private(set) var frameNumber: UInt64

  /// Whether a later frame would show other bounds with nothing new laid out.
  public var isMoving: Bool { motion != nil }

  /// Whether it showed its laid-out bounds at once in `frame`.
  public func isShownAtOnce(in frame: NativeSwiftLayoutFrame) -> Bool {
    shownAtOnceFrameNumber == frame.number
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
    let target = component.bounds
    guard target.isFinite else { return nil }
    guard var state = previous, state.componentID == component.componentID,
      state.laidOutBounds != nil, !state.isShownAtOnce(in: frame), !frame.landsAtOnce,
      !containerShownAtOnce, !component.isHidden
    else {
      var settled = Self(settledAt: component, in: frame)
      if component.isHidden { settled.hide(in: frame) }
      return settled
    }

    let now = frame.timeSeconds
    let componentAnimates =
      component.allowsAnimation && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = state.motion
    if motion?.startSeconds == nil { motion?.startSeconds = frame.motionStartSeconds }
    switch motion {
    case .some(let running) where running.target == target:
      break
    case .some where !frame.startsMotion:
      // Reduce Motion: the change shows now, though AndroidX would play the old motion on.
      motion = nil
    case .some where !componentAnimates:
      // The component may not animate this change: the running motion plays on to its target, as
      // AndroidX keeps applying its AnimateMeasure (Component.java:776-821 at eea249910d72).
      break
    case .some(let running):
      motion = running.restarted(
        towards: target, at: now, shownBounds: state.shownBounds,
        clockWentBackSinceShown: now < state.shownAtSeconds,
        startingAt: frame.motionStartSeconds, spec: component.animationSpec)
    case .none where frame.startsMotion && componentAnimates && target != state.shownBounds:
      motion = Motion(
        origin: state.shownBounds, target: target, startSeconds: frame.motionStartSeconds,
        spec: component.animationSpec ?? .default)
    case .none:
      // Nothing to animate, or animations are off: the change shows on this frame.
      break
    }
    // A finished motion, or one restarted back to where it shows, ends. Its end shows the latest
    // layout, which differs from its target when it played on.
    state.motion = motion.flatMap { $0.isDone(at: now) || $0.origin == $0.target ? nil : $0 }
    state.shownBounds = state.motion?.bounds(at: now) ?? target
    state.shownAtSeconds = now
    state.laidOutBounds = target
    state.frameNumber = frame.number
    return state
  }

  /// Records that the component is hidden in `frame`, placed or not (a collapsible container, an
  /// empty FitBox, a gone component): it stops moving and shows its next layout at once.
  public mutating func hide(in frame: NativeSwiftLayoutFrame) {
    motion = nil
    shownBounds = laidOutBounds ?? shownBounds
    laidOutBounds = nil
    shownAtOnceFrameNumber = frame.number
    frameNumber = frame.number
  }

  /// A component shown where `component` is laid out in `frame`, with nothing running.
  private init(settledAt component: NativeSwiftLaidOutComponent, in frame: NativeSwiftLayoutFrame) {
    componentID = component.componentID
    laidOutBounds = component.bounds
    shownBounds = component.bounds
    shownAtSeconds = frame.timeSeconds
    motion = nil
    shownAtOnceFrameNumber = frame.number
    frameNumber = frame.number
  }
}
