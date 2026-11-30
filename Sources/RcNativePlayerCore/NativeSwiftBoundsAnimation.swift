import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, remote-core
// operations/layout/Component.java `layout` and animation/AnimateMeasure.java) in our own words.

/// A component's bounds in its parent, as layout placed it and before any offset modifier, which
/// the reference applies when painting rather than when laying out.
@_spi(LayoutAnimation) public struct NativeSwiftComponentBounds: Equatable, Sendable {
  public var x: Float
  public var y: Float
  public var width: Float
  public var height: Float

  public init(x: Float, y: Float, width: Float, height: Float) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
  }

  /// Whether every edge is a finite number: other bounds cannot be animated or compared.
  var isFinite: Bool { x.isFinite && y.isFinite && width.isFinite && height.isFinite }

  /// The bounds `progress` of the way from `origin` to `target`, edge by edge.
  static func interpolated(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds, progress: Float
  ) -> NativeSwiftComponentBounds {
    func mix(_ start: Float, _ end: Float) -> Float { start * (1 - progress) + end * progress }
    return NativeSwiftComponentBounds(
      x: mix(origin.x, target.x), y: mix(origin.y, target.y),
      width: mix(origin.width, target.width), height: mix(origin.height, target.height))
  }
}

/// One component as a container's layout placed it, as the bounds animator reads it.
@_spi(LayoutAnimation) public struct NativeSwiftLaidOutComponent: Equatable, Sendable {
  public let componentID: Int
  public let bounds: NativeSwiftComponentBounds
  /// Whether the component is gone or collapsed by its container on this pass: its bounds then
  /// land at once, as its visibility change does on this player.
  public let isHidden: Bool
  /// The component's `animationSpecID` and `animationSpec`, from its node snapshot; a nil spec is
  /// the default one.
  public let animationSpecID: Int?
  public let animationSpec: NativeSwiftAnimationSpec?
  /// False when the component's last LayoutCompute says `animateChanges == false`: the
  /// reference's `ComponentMeasure.getAllowsAnimation`.
  public let allowsAnimation: Bool

  public init(
    componentID: Int, bounds: NativeSwiftComponentBounds, isHidden: Bool, animationSpecID: Int?,
    animationSpec: NativeSwiftAnimationSpec?, allowsAnimation: Bool = true
  ) {
    self.componentID = componentID
    self.bounds = bounds
    self.isHidden = isHidden
    self.animationSpecID = animationSpecID
    self.animationSpec = animationSpec
    self.allowsAnimation = allowsAnimation
  }
}

/// The size and position animations of one document's components, by component id: a change
/// starts animating over its spec on the frame it is laid out. A host calls `beginFrame(at:)` per
/// frame, then `layOut` per placed component, on one isolation.
@_spi(LayoutAnimation) public struct NativeSwiftBoundsAnimator: Sendable {
  /// A running animation: `origin` to `target` over `spec`'s motion, from `startSeconds`.
  struct Motion: Equatable, Sendable {
    var origin: NativeSwiftComponentBounds
    var target: NativeSwiftComponentBounds
    /// Nil until a frame with a finite time: the motion starts on it (Kotlin `RcTransitionTime`).
    var startSeconds: TimeInterval?
    let spec: NativeSwiftAnimationSpec

    /// How long the motion has run at `timeSeconds`; 0 before it started.
    private func elapsedSeconds(at timeSeconds: TimeInterval) -> TimeInterval {
      startSeconds.map { timeSeconds - $0 } ?? 0
    }

    /// Whether the motion's whole duration has passed, as the Kotlin player's tween ends. AndroidX
    /// ends on eased progress instead, cutting an overshoot short: bug D43, fixed in CL 4474075.
    func isDone(at timeSeconds: TimeInterval) -> Bool {
      guard hasDuration else { return true }

      return elapsedSeconds(at: timeSeconds) * Self.millisecondsPerSecond
        >= TimeInterval(durationMillis)
    }

    /// The motion's duration in whole ms, 0 unless finite and positive: the Kotlin player's
    /// `rcMotionDurationMillis`.
    private var durationMillis: Float {
      spec.motionDuration.isFinite ? max(spec.motionDuration.rounded(), 0) : 0
    }

    private var hasDuration: Bool { durationMillis > 0 }

    /// The eased motion progress at `timeSeconds`: 0 before the start (a clock that went back
    /// replays from the origin), and 1 for a zero duration, as the Kotlin player.
    private func easedProgress(at timeSeconds: TimeInterval) -> Float {
      guard hasDuration else { return 1 }
      let elapsedMillis = Float(elapsedSeconds(at: timeSeconds) * Self.millisecondsPerSecond)
      return NativeSwiftFloatAnimationRuntime.easedFraction(
        min(max(elapsedMillis / durationMillis, 0), 1), easingType: spec.motionEasingType)
    }

    /// The bounds shown at `timeSeconds`. A curve that leaves 0...1 (anticipate, overshoot) moves
    /// past either end, but never to a negative size, as on the Kotlin player.
    func bounds(at timeSeconds: TimeInterval) -> NativeSwiftComponentBounds {
      guard !isDone(at: timeSeconds) else { return target }
      let progress = easedProgress(at: timeSeconds)
      var shown = NativeSwiftComponentBounds.interpolated(
        from: origin, to: target, progress: progress)
      shown.width = max(shown.width, 0)
      shown.height = max(shown.height, 0)
      return shown
    }

    /// A new motion to `target` from the bounds shown now, so the component never jumps: CL
    /// 4474075's fix of AndroidX bug D42, which kept the old start time. `shownBounds` is what the
    /// last frame showed, the origin when the clock went back since that frame or before this
    /// motion's start.
    func restarted(
      towards target: NativeSwiftComponentBounds, at timeSeconds: TimeInterval,
      shownBounds: NativeSwiftComponentBounds, clockWentBackSinceShown: Bool,
      startingAt startSeconds: TimeInterval?, spec newSpec: NativeSwiftAnimationSpec?
    ) -> Motion {
      let clockWentBack =
        clockWentBackSinceShown || (self.startSeconds.map { timeSeconds < $0 } ?? false)
      return Motion(
        origin: clockWentBack ? shownBounds : bounds(at: timeSeconds), target: target,
        startSeconds: startSeconds, spec: newSpec ?? .default)
    }

    private static let millisecondsPerSecond: TimeInterval = 1_000
  }

  /// What the animator holds for one component between frames.
  struct Track: Equatable, Sendable {
    /// The bounds shown on the last frame.
    var shownBounds: NativeSwiftComponentBounds
    /// Where layout put the component on the last frame.
    var laidOutBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden, or not laid out, on the last frame.
    var isHidden: Bool
    var motion: Motion?

    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil }
  }

  /// A component's track and the frame that laid it out.
  fileprivate struct LaidOutTrack: Sendable {
    var track: Track
    var frameNumber: UInt64
  }

  /// One component's track as of the last frame that laid it out, and the one before that frame,
  /// which a repeat of the same frame (a second layout pass) starts from again.
  fileprivate struct ComponentState: Sendable {
    var current: LaidOutTrack
    var beforeFrame: LaidOutTrack?
    /// The host view that laid it out in `current`'s frame; nil when it was hidden and not placed.
    var owner: ObjectIdentifier?
    /// Whether it showed its laid-out bounds at once in `current`'s frame.
    var isShownAtOnce: Bool
  }

  private var states: [Int: ComponentState] = [:]
  /// How many components the current frame laid out or hid: while `states` holds no more, no
  /// track is stale and none is dropped.
  private var componentsInCurrentFrame = 0
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's document time; the last finite one when a host passed another.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether the current frame's time is finite: only then can a motion start on it.
  private var frameTimeIsFinite = true
  /// The time of the last frame a layout pass used, before the current one.
  private var shownFrameTimeSeconds: TimeInterval?
  /// Set by `landUntilNextFrame()`: the host changed the layout itself (a resize), so every
  /// component shows its new bounds at once until a frame after a layout pass that did so.
  private var landsAtOnce = false
  /// Whether a layout pass showed `landsAtOnce` in the current frame, so the next frame ends it.
  private var hasLandedCurrentFrame = false
  /// Whether a component was laid out in the current frame: a frame no layout pass used (two
  /// frames started before one pass, or a frame whose install failed) is not counted.
  private var hasLaidOutCurrentFrame = false
  /// The components whose current track moves, with the frame that laid them out (the last or
  /// the current one).
  private var movingComponentFrames: [Int: UInt64] = [:]
  /// Ids two components share in the current frame: they cannot be told apart, so they show as
  /// laid out.
  private var sharedComponentIDs: Set<Int> = []

  /// Whether a layout change may start or retarget an animation: the reference's
  /// `isAnimationEnabled`. A running animation plays to its end either way.
  public var animationsEnabled = true

  /// Whether a later frame would show something else with nothing new written.
  public var needsNextFrame: Bool { !movingComponentFrames.isEmpty }

  public init() {}

  /// Starts the next frame, resolved at document time `timeSeconds`. Every container placed on a
  /// frame is laid out again on the next one: a component missing from a frame counts as hidden.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    if hasLaidOutCurrentFrame { shownFrameTimeSeconds = frameTimeSeconds }
    frameTimeIsFinite = timeSeconds.isFinite
    if frameTimeIsFinite { frameTimeSeconds = timeSeconds }
    guard hasLaidOutCurrentFrame else { return }

    hasLaidOutCurrentFrame = false
    let previousFrame = frameNumber
    frameNumber += 1
    if hasLandedCurrentFrame { landsAtOnce = false }
    hasLandedCurrentFrame = false
    sharedComponentIDs.removeAll(keepingCapacity: true)
    // A component the last frame did not lay out (removed, or under a hidden ancestor) no longer
    // asks for frames, and its track is dropped once it is no longer read.
    if movingComponentFrames.values.contains(where: { $0 != previousFrame }) {
      movingComponentFrames = movingComponentFrames.filter { $0.value == previousFrame }
    }
    if states.count > componentsInCurrentFrame {
      states = states.filter { $0.value.current.frameNumber == previousFrame }
    }
    componentsInCurrentFrame = 0
  }

  /// Shows every component laid out from now until the next frame at its laid-out bounds, without
  /// animating: the host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landsAtOnce = true
  }

  /// Records that `componentID`, placed in the current frame, hid itself afterwards (a collapsible
  /// container or FitBox that shows nothing): it shows again at its laid-out bounds at once.
  public mutating func hideInCurrentFrame(componentID: Int) {
    guard let index = states.index(forKey: componentID),
      states.values[index].current.frameNumber == frameNumber
    else { return }

    let laidOut = states.values[index].current.track.laidOutBounds
    states.values[index].current.track = Track(
      shownBounds: laidOut, laidOutBounds: laidOut, isHidden: true, motion: nil)
    states.values[index].isShownAtOnce = true
    movingComponentFrames[componentID] = nil
  }

  /// Records that `componentID` is hidden and was not placed in the current frame: it shows again
  /// at its laid-out bounds at once. A repeat pass that hides one an earlier pass placed hides it
  /// on this frame.
  public mutating func hideUnplaced(componentID: Int) {
    hasLaidOutCurrentFrame = true
    guard let state = states[componentID] else { return }
    guard state.current.frameNumber != frameNumber else {
      hideInCurrentFrame(componentID: componentID)
      return
    }

    componentsInCurrentFrame += 1
    var hidden = state.current.track
    hidden.isHidden = true
    hidden.motion = nil
    hidden.shownBounds = hidden.laidOutBounds
    states[componentID] = ComponentState(
      current: LaidOutTrack(track: hidden, frameNumber: frameNumber), beforeFrame: state.current,
      owner: nil, isShownAtOnce: false)
    movingComponentFrames[componentID] = nil
  }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame; a shared id
  /// always does.
  public func isShownAtOnce(componentID: Int) -> Bool {
    guard let state = states[componentID] else { return isShared(componentID) }

    return state.current.frameNumber == frameNumber && state.isShownAtOnce
  }

  /// The bounds to show for `component` in the current frame. `owner` identifies the host view
  /// that shows it (two views with one id cannot be animated apart); laying the same frame out
  /// again recomputes from the state before the frame.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, placedBy owner: ObjectIdentifier,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    let componentID = component.componentID
    hasLaidOutCurrentFrame = true
    if landsAtOnce { hasLandedCurrentFrame = true }
    let stateIndex = states.index(forKey: componentID)
    if let stateIndex,
      states.values[stateIndex].isPlaced(inFrame: frameNumber, byAnotherThan: owner)
    {
      sharedComponentIDs.insert(componentID)
    }
    guard component.bounds.isFinite, !isShared(componentID) else {
      if let stateIndex {
        // A view that placed this id earlier in the frame may show other bounds: one more frame
        // shows both as laid out.
        let current = states.values[stateIndex].current
        let earlierOwnerIsOff =
          current.frameNumber == frameNumber
          && current.track.shownBounds != current.track.laidOutBounds
        if earlierOwnerIsOff {
          movingComponentFrames[componentID] = frameNumber
        } else if current.track.isMoving {
          movingComponentFrames[componentID] = nil
        }
        states.remove(at: stateIndex)
      }
      return component.bounds
    }
    guard let stateIndex else {
      componentsInCurrentFrame += 1
      if !movingComponentFrames.isEmpty { movingComponentFrames[componentID] = nil }
      states[componentID] = ComponentState(
        current: LaidOutTrack(track: Track(settledAt: component), frameNumber: frameNumber),
        beforeFrame: nil, owner: owner, isShownAtOnce: true)
      return component.bounds
    }
    if states.values[stateIndex].current.frameNumber != frameNumber {
      componentsInCurrentFrame += 1
    }
    let wasMoving = states.values[stateIndex].current.track.isMoving
    let track = states.values[stateIndex].layOut(
      component, inFrame: frameNumber, placedBy: owner,
      landsAtOnce: landsAtOnce || containerShownAtOnce, timeSeconds: frameTimeSeconds,
      clockWentBack: shownFrameTimeSeconds.map { frameTimeSeconds < $0 } ?? false,
      motionStartSeconds: frameTimeIsFinite ? frameTimeSeconds : nil,
      startsMotion: animationsEnabled)
    if track.isMoving {
      movingComponentFrames[componentID] = frameNumber
    } else if wasMoving {
      movingComponentFrames[componentID] = nil
    }
    return track.shownBounds
  }

  /// Whether two views laid `componentID` out in the current frame.
  private func isShared(_ componentID: Int) -> Bool {
    !sharedComponentIDs.isEmpty && sharedComponentIDs.contains(componentID)
  }

  /// Whether a component shows its laid-out bounds at once: on its first layout, on a host's own
  /// layout change, and when hidden on this frame or the last.
  static func showsAtOnce(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent, landsAtOnce: Bool
  ) -> Bool {
    guard let previous else { return true }
    return landsAtOnce || component.isHidden || previous.isHidden
  }

  /// One component's track after a frame that laid it out as `component` at `timeSeconds`
  /// (`clockWentBack`: earlier than the last frame); a new motion starts at `motionStartSeconds`
  /// (nil: no finite time yet), only when `startsMotion`.
  static func nextTrack(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent,
    timeSeconds: TimeInterval, clockWentBack: Bool, motionStartSeconds: TimeInterval?,
    startsMotion: Bool, landsAtOnce: Bool
  ) -> Track {
    let laidOut = component.bounds
    guard var track = previous,
      !showsAtOnce(after: previous, laidOut: component, landsAtOnce: landsAtOnce)
    else {
      return Track(settledAt: component)
    }
    track.laidOutBounds = laidOut
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = track.motion
    if motion?.startSeconds == nil { motion?.startSeconds = motionStartSeconds }
    switch motion {
    case .some(let running) where running.target == laidOut:
      // Plays to its end, even with animations turned off since it started.
      break
    case .some(let running) where mayAnimate:
      motion = running.restarted(
        towards: laidOut, at: timeSeconds, shownBounds: track.shownBounds,
        clockWentBackSinceShown: clockWentBack, startingAt: motionStartSeconds,
        spec: component.animationSpec)
    case .none where mayAnimate && laidOut != track.shownBounds:
      motion = Motion(
        origin: track.shownBounds, target: laidOut, startSeconds: motionStartSeconds,
        spec: component.animationSpec ?? .default)
    default:
      // Nothing to animate, or animations are off: the change shows on this frame.
      motion = nil
    }
    track.shownBounds = motion?.bounds(at: timeSeconds) ?? laidOut
    track.motion = motion.flatMap { $0.isDone(at: timeSeconds) ? nil : $0 }
    return track
  }
}

extension NativeSwiftBoundsAnimator.Track {
  /// A component shown where `component` is laid out, with nothing running.
  init(settledAt component: NativeSwiftLaidOutComponent) {
    self.init(
      shownBounds: component.bounds, laidOutBounds: component.bounds,
      isHidden: component.isHidden, motion: nil)
  }
}

extension NativeSwiftBoundsAnimator.ComponentState {
  /// Whether a view other than `owner` laid the component out in frame `frameNumber`.
  func isPlaced(inFrame frameNumber: UInt64, byAnotherThan owner: ObjectIdentifier) -> Bool {
    current.frameNumber == frameNumber && self.owner.map { $0 != owner } == true
  }

  /// Lays the component out as `component` in frame `frameNumber` and returns its new track. A
  /// repeat of the same frame starts again from the track before it.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, inFrame frameNumber: UInt64,
    placedBy owner: ObjectIdentifier, landsAtOnce: Bool, timeSeconds: TimeInterval,
    clockWentBack: Bool, motionStartSeconds: TimeInterval?, startsMotion: Bool
  ) -> NativeSwiftBoundsAnimator.Track {
    if current.frameNumber != frameNumber { beforeFrame = current }
    var previousTrack = beforeFrame?.track
    // A component no container placed on the last frame was gone or hidden there, so it shows
    // again where it is laid out, as its visibility change does on this player.
    if let previousFrame = beforeFrame?.frameNumber, previousFrame + 1 < frameNumber {
      previousTrack?.isHidden = true
    }
    let track = NativeSwiftBoundsAnimator.nextTrack(
      after: previousTrack, laidOut: component, timeSeconds: timeSeconds,
      clockWentBack: clockWentBack, motionStartSeconds: motionStartSeconds,
      startsMotion: startsMotion, landsAtOnce: landsAtOnce)
    isShownAtOnce = NativeSwiftBoundsAnimator.showsAtOnce(
      after: previousTrack, laidOut: component, landsAtOnce: landsAtOnce)
    current = .init(track: track, frameNumber: frameNumber)
    self.owner = owner
    return track
  }
}

extension NativeSwiftAnimationSpec {
  /// The id of AndroidX `AnimationSpec.DISABLED` (`AnimationSpec.java`): a component that adopts it
  /// never animates its layout or visibility changes.
  static let disabledID = 0
}
