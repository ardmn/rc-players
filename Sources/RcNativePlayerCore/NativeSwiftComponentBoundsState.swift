import Foundation

/// One component's size and position animation, kept by the view that shows it, as AndroidX keeps
/// `mAnimateMeasure` on the component (Component.java:776-821 at eea249910d72).
@_spi(LayoutAnimation) public struct NativeSwiftComponentBoundsState: Sendable {
  /// Where the component is laid out and what it shows.
  private struct Placement: Sendable {
    /// Where layout last put it; nil before its first layout and while hidden, so its next layout
    /// shows at once.
    var laidOutBounds: NativeSwiftComponentBounds?
    var shownBounds: NativeSwiftComponentBounds
    /// When `shownBounds` was shown: a clock that went back since keeps them instead of replaying.
    let shownAtSeconds: TimeInterval
    var motion: Motion?

    static let notLaidOut = Self(
      laidOutBounds: nil, shownBounds: NativeSwiftComponentBounds(x: 0, y: 0, width: 0, height: 0),
      shownAtSeconds: 0, motion: nil)
  }

  private var placement = Placement.notLaidOut
  /// The placement before the first pass of `frameNumber`: every pass of a frame starts from it,
  /// so the targets a host passes through on the way do not restart the motion.
  private var placementAtFrameStart = Placement.notLaidOut
  /// The frame in which its latest pass showed its laid-out bounds at once; its children then
  /// show theirs at once too.
  private var shownAtOnceFrameNumber: UInt64?
  /// The last frame that laid it out or hid it; nil before its first layout.
  public private(set) var frameNumber: UInt64?
  /// The component it last laid out; a view laid out as another component starts afresh.
  private var componentID: Int?

  /// A component not laid out yet: its first layout shows at once.
  public init() {}

  /// Whether a later frame would show other bounds with nothing new laid out.
  public var isMoving: Bool { placement.motion != nil }

  /// Whether a later frame of `clock` would advance its motion: it moves and was laid out on the
  /// current frame or the last one that laid anything out.
  public func asksForFrames(on clock: NativeSwiftLayoutFrameClock) -> Bool {
    guard isMoving, let frameNumber else { return false }

    return clock.isCurrent(laidOutIn: frameNumber)
  }

  /// Whether a layout has placed it since it was created or reset.
  public var hasLaidOut: Bool { frameNumber != nil }

  /// Whether it showed its laid-out bounds at once in `frame`.
  public func isShownAtOnce(in frame: NativeSwiftLayoutFrame) -> Bool {
    shownAtOnceFrameNumber == frame.number
  }

  /// Lays the component out as `component` in `frame` and returns the bounds to show. Bounds that
  /// are not finite show as laid out and reset the state, so they never animate; a component other
  /// than the one last laid out starts afresh, as a first layout.
  ///
  /// - Parameter containerShownAtOnce: Whether its container showed its own bounds at once in this
  ///   frame; its children then do too.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, in frame: NativeSwiftLayoutFrame,
    containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    guard component.bounds.isFinite else {
      self = Self()
      return component.bounds
    }

    if componentID != component.componentID { self = Self() }
    componentID = component.componentID
    if frameNumber != frame.number { placementAtFrameStart = placement }
    frameNumber = frame.number
    if placementAtFrameStart.laidOutBounds == nil || frame.landsAtOnce || containerShownAtOnce
      || component.isHidden
    {
      settle(at: component, in: frame)
    } else {
      placement = Self.placed(placementAtFrameStart, laidOut: component, in: frame)
      shownAtOnceFrameNumber = nil
    }
    return placement.shownBounds
  }

  /// Hides the component in `frame`, placed or not: it stops, and its next layout shows at once, as
  /// AndroidX snaps one entering from GONE (ComponentAnimation.java:316-345 at 02ee036d85c7).
  public mutating func hide(in frame: NativeSwiftLayoutFrame) {
    guard hasLaidOut else { return }

    if frameNumber != frame.number { placementAtFrameStart = placement }
    placement.motion = nil
    placement.shownBounds = placement.laidOutBounds ?? placement.shownBounds
    placement.laidOutBounds = nil
    shownAtOnceFrameNumber = frame.number
    frameNumber = frame.number
  }

  /// Shows `component` where it is laid out in `frame`, with nothing running; hidden, its next
  /// layout lands too.
  private mutating func settle(
    at component: NativeSwiftLaidOutComponent, in frame: NativeSwiftLayoutFrame
  ) {
    placement = Placement(
      laidOutBounds: component.isHidden ? nil : component.bounds, shownBounds: component.bounds,
      shownAtSeconds: frame.timeSeconds, motion: nil)
    shownAtOnceFrameNumber = frame.number
  }

  /// `start` after `frame` lays the visible, previously laid-out component out as `component`.
  private static func placed(
    _ start: Placement, laidOut component: NativeSwiftLaidOutComponent,
    in frame: NativeSwiftLayoutFrame
  ) -> Placement {
    let target = component.bounds
    let now = frame.timeSeconds
    let componentAnimates =
      component.allowsAnimation && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = start.motion
    if motion?.startSeconds == nil { motion?.startSeconds = frame.motionStartSeconds }
    switch motion {
    case .some(let running) where running.target == target:
      break
    case .some where !frame.startsMotion:
      // A new target under Reduce Motion shows now, though AndroidX would play the old motion on.
      motion = nil
    case .some where !componentAnimates:
      // The component may not animate this change: the running motion plays on to its target, as
      // AndroidX keeps applying its AnimateMeasure (Component.java:776-821 at eea249910d72).
      break
    case .some(let running):
      motion = running.restarted(
        towards: target, at: now, shownBounds: start.shownBounds,
        clockWentBackSinceShown: now < start.shownAtSeconds,
        startingAt: frame.motionStartSeconds, spec: component.animationSpec)
    case .none where frame.startsMotion && componentAnimates && target != start.shownBounds:
      motion = Motion(
        origin: start.shownBounds, target: target, startSeconds: frame.motionStartSeconds,
        spec: component.animationSpec ?? .default)
    case .none:
      // Nothing to animate, or animations are off: the change shows on this frame.
      break
    }
    // A finished motion, or one restarted back to where it shows, ends. Its end shows the latest
    // layout; AndroidX shows the played-on target until its next layout (Component.java:846-860).
    let running = motion.flatMap { $0.isDone(at: now) || $0.origin == $0.target ? nil : $0 }
    return Placement(
      laidOutBounds: target, shownBounds: running?.bounds(at: now) ?? target,
      shownAtSeconds: now, motion: running)
  }
}
