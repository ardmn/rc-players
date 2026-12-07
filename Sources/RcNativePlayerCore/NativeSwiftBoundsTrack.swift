import Foundation

extension NativeSwiftBoundsAnimator {
  /// What the animator remembers about one component between layouts.
  struct Track: Equatable, Sendable {
    /// The bounds shown after its last layout.
    var shownBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden on its last layout.
    var isHidden: Bool
    var motion: Motion?

    /// Where layout last put the component.
    var laidOutBounds: NativeSwiftComponentBounds { motion?.target ?? shownBounds }
    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil }
  }

  /// One component's track, and what the current frame did with it.
  struct ComponentState: Sendable {
    private(set) var track: Track
    /// The track the frame `frameNumber` started from; nil in the frame that first laid it out.
    /// Every pass of a frame starts from it, as AndroidX sees only a frame's last layout.
    private(set) var trackBeforeFrame: Track?
    /// The last frame that laid it out or hid it.
    private(set) var frameNumber: UInt64
    /// Whether it showed its laid-out bounds at once in that frame.
    private(set) var isShownAtOnce: Bool

    /// Whether it showed its laid-out bounds at once in `frame`.
    func isShownAtOnce(in frame: Frame) -> Bool { frameNumber == frame.number && isShownAtOnce }
  }

  /// Each component's state by component id, and which components are still moving: AndroidX's
  /// `mAnimateMeasure` per component and its `needsBoundsAnimation` flag (Component.java:92-121).
  struct ComponentTable: Sendable {
    private var states: [Int: ComponentState] = [:]
    /// Ids whose track has a motion, so that `hasMovingComponent` is O(1).
    private var movingComponentIDs: Set<Int> = []

    /// Whether any component's motion runs on.
    var hasMovingComponent: Bool { !movingComponentIDs.isEmpty }

    /// Whether `componentID`'s motion runs on: a later frame would show it elsewhere.
    func isMoving(componentID: Int) -> Bool { movingComponentIDs.contains(componentID) }

    /// The state of `componentID`; nil before its first finite layout.
    subscript(componentID: Int) -> ComponentState? { states[componentID] }

    /// Applies `change` to `componentID`'s state (nil when it has none; set to nil to forget it)
    /// and records whether it moves now.
    mutating func update<Result>(
      componentID: Int, _ change: (inout ComponentState?) -> Result
    ) -> Result {
      let result = change(&states[componentID])
      if states[componentID]?.track.isMoving == true {
        movingComponentIDs.insert(componentID)
      } else {
        movingComponentIDs.remove(componentID)
      }
      return result
    }

    /// Ends every motion whose time is over at `timeSeconds`, laid out this frame or not, as
    /// AndroidX drops a done `AnimateMeasure` (Component.java:843-852).
    mutating func endMotionsDone(at timeSeconds: TimeInterval) {
      for componentID in movingComponentIDs
      where states[componentID]?.track.motion?.isDone(at: timeSeconds) != false {
        update(componentID: componentID) { state in state?.endMotion() }
      }
    }
  }
}

extension NativeSwiftBoundsAnimator.Track {
  /// A component shown where `component` is laid out, with nothing running.
  init(settledAt component: NativeSwiftLaidOutComponent) {
    self.init(shownBounds: component.bounds, isHidden: component.isHidden, motion: nil)
  }

  /// This track after `frame` laid the component out as `component`: at once when `showsAtOnce`,
  /// else through a motion when the host allows one. After the clock went back a retarget starts
  /// from the shown bounds, as AndroidX's does (AnimateMeasure.java:610-620).
  func next(
    laidOut component: NativeSwiftLaidOutComponent, in frame: NativeSwiftBoundsAnimator.Frame,
    showsAtOnce: Bool, startsMotion: Bool
  ) -> Self {
    guard !showsAtOnce else { return Self(settledAt: component) }

    let timeSeconds = frame.timeSeconds
    let laidOut = component.bounds
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    let spec = component.animationSpec ?? .default
    let nextMotion: NativeSwiftBoundsAnimator.Motion?
    switch motion {
    case .some(let running) where running.target == laidOut || !mayAnimate:
      // A running motion plays on to its target when the change may not animate, as AndroidX keeps
      // applying its AnimateMeasure (Component.java:776-821).
      nextMotion = running
    case .some(let running) where mayAnimate:
      nextMotion = running.restarted(
        towards: laidOut, at: timeSeconds, from: frame.clockWentBack ? shownBounds : nil,
        spec: spec)
    case .none where mayAnimate && laidOut != shownBounds:
      nextMotion = NativeSwiftBoundsAnimator.Motion(
        origin: shownBounds, target: laidOut, startSeconds: timeSeconds, spec: spec)
    default:
      // Nothing to animate, or animations are off: the change shows on this frame.
      nextMotion = nil
    }
    // A motion already at its target (done, or restarted back to where it shows) has ended.
    let running = nextMotion.flatMap {
      $0.isDone(at: timeSeconds) || $0.origin == $0.target ? nil : $0
    }
    return Self(
      shownBounds: running?.bounds(at: timeSeconds) ?? laidOut, isHidden: false, motion: running)
  }
}

extension NativeSwiftBoundsAnimator.ComponentState {
  /// A component laid out for the first time, as `component` in frame `frameNumber`.
  private init(firstLaidOut component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64) {
    self.init(
      track: .init(settledAt: component), trackBeforeFrame: nil, frameNumber: frameNumber,
      isShownAtOnce: true)
  }

  /// Shows the end of its motion, with nothing running.
  mutating func endMotion() {
    track = NativeSwiftBoundsAnimator.Track(
      shownBounds: track.laidOutBounds, isHidden: track.isHidden, motion: nil)
  }

  /// Hides the component in `frame`: it shows at its laid-out bounds, at once.
  mutating func hide(in frame: NativeSwiftBoundsAnimator.Frame) {
    enter(frame.number)
    track = NativeSwiftBoundsAnimator.Track(
      shownBounds: track.laidOutBounds, isHidden: true, motion: nil)
    isShownAtOnce = true
  }

  /// The bounds to show for `component` in `frame`, from the track the frame started with.
  /// Non-finite bounds forget `state`, so that the next finite ones land.
  static func layOut(
    _ component: NativeSwiftLaidOutComponent, updating state: inout Self?,
    in frame: NativeSwiftBoundsAnimator.Frame, landsAtOnce: Bool, startsMotion: Bool
  ) -> NativeSwiftComponentBounds {
    guard component.bounds.isFinite else {
      state = nil
      return component.bounds
    }
    guard var updated = state else {
      state = Self(firstLaidOut: component, inFrame: frame.number)
      return component.bounds
    }

    updated.enter(frame.number)
    let previous = updated.trackBeforeFrame ?? NativeSwiftBoundsAnimator.Track(settledAt: component)
    updated.isShownAtOnce = showsAtOnce(
      component, after: previous, isFirstFrame: updated.trackBeforeFrame == nil,
      landsAtOnce: landsAtOnce)
    updated.track = previous.next(
      laidOut: component, in: frame, showsAtOnce: updated.isShownAtOnce, startsMotion: startsMotion)
    state = updated
    return updated.track.shownBounds
  }

  /// Whether `component` shows its laid-out bounds at once instead of animating: in the frame that
  /// first laid it out, when the host lands the frame, and when it is hidden now or was before.
  private static func showsAtOnce(
    _ component: NativeSwiftLaidOutComponent, after previous: NativeSwiftBoundsAnimator.Track,
    isFirstFrame: Bool, landsAtOnce: Bool
  ) -> Bool {
    isFirstFrame || landsAtOnce || component.isHidden || previous.isHidden
  }

  /// Starts frame `frameNumber` from the last frame's track, once per frame.
  private mutating func enter(_ frameNumber: UInt64) {
    guard self.frameNumber != frameNumber else { return }

    trackBeforeFrame = track
    self.frameNumber = frameNumber
  }
}
