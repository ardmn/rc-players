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

/// The size and position animations of one document's components, by component id: a change shows
/// a frame late (the reference lays out before it updates variables), then animates over its spec.
/// A host calls `beginFrame(at:)` per frame, then `layOut` per placed component, on one isolation.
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

    /// The reference's `isDone` (AnimateMeasure.java:538-545): the eased motion and visibility
    /// progress both reached 1. `paint` then shows `mTarget` exactly.
    func isDone(at timeSeconds: TimeInterval) -> Bool {
      easedProgress(at: timeSeconds) >= 1
        && Self.easedProgress(
          elapsedSeconds: elapsedSeconds(at: timeSeconds),
          durationMillis: spec.visibilityDuration,
          easingType: spec.visibilityEasingType) >= 1
    }

    /// The eased motion progress at `timeSeconds`.
    private func easedProgress(at timeSeconds: TimeInterval) -> Float {
      Self.easedProgress(
        elapsedSeconds: elapsedSeconds(at: timeSeconds), durationMillis: spec.motionDuration,
        easingType: spec.motionEasingType)
    }

    /// A curve's eased value `elapsedSeconds` into `durationMillis`: 0 before the start (a clock
    /// that went back replays from the origin), and 1 for a zero duration, as the Kotlin player.
    private static func easedProgress(
      elapsedSeconds: TimeInterval, durationMillis: Float, easingType: Int
    ) -> Float {
      guard durationMillis > 0 else { return 1 }
      let elapsedMillis = Float(elapsedSeconds * millisecondsPerSecond)
      return NativeSwiftFloatAnimationRuntime.easedFraction(
        min(max(elapsedMillis / durationMillis, 0), 1), easingType: easingType)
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

    /// This motion moved on to `target` from where it is, on its schedule (`updateTarget`); one
    /// done by then restarts from its target, as AndroidX re-lays out after `animatingBounds` ends
    /// it. `startSeconds` is the restart's start: nil on a frame with no finite time.
    func retargeted(
      to target: NativeSwiftComponentBounds, at timeSeconds: TimeInterval,
      startingAt startSeconds: TimeInterval?, spec newSpec: NativeSwiftAnimationSpec?
    ) -> Motion {
      guard !isDone(at: timeSeconds) else {
        return Motion(
          origin: self.target, target: target, startSeconds: startSeconds,
          spec: newSpec ?? .default)
      }

      var retargeted = self
      retargeted.origin = bounds(at: timeSeconds)
      retargeted.target = target
      return retargeted
    }

    private static let millisecondsPerSecond: TimeInterval = 1_000
  }

  /// What the animator holds for one component between frames.
  struct Track: Equatable, Sendable {
    /// The bounds shown on the last frame.
    var shownBounds: NativeSwiftComponentBounds
    /// Where layout put the component on the last frame: this frame's target unless it animates.
    var laidOutBounds: NativeSwiftComponentBounds
    /// Whether the component was hidden, or not laid out, on the last frame.
    var isHidden: Bool
    var motion: Motion?

    /// Whether a later frame would show other bounds with nothing new laid out.
    var isMoving: Bool { motion != nil || laidOutBounds != shownBounds }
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
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's document time; the last finite one when a host passed another.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether the current frame's time is finite: only then can a motion start on it.
  private var frameTimeIsFinite = true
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

  /// Starts the next frame, resolved at document time `timeSeconds`.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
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
    // asks for frames.
    if movingComponentFrames.values.contains(where: { $0 != previousFrame }) {
      movingComponentFrames = movingComponentFrames.filter { $0.value == previousFrame }
    }
  }

  /// Shows every component laid out from now until the next frame at its laid-out bounds, with no
  /// lag and no animation: the host itself changed the layout (its size, density or text size).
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
  /// again recomputes from the state before the frame. One dictionary lookup on the usual path.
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
        if states.values[stateIndex].current.track.isMoving {
          movingComponentFrames[componentID] = nil
        }
        states.remove(at: stateIndex)
      }
      return component.bounds
    }
    guard let stateIndex else {
      states[componentID] = ComponentState(
        current: LaidOutTrack(track: Track(settledAt: component), frameNumber: frameNumber),
        beforeFrame: nil, owner: owner, isShownAtOnce: true)
      return component.bounds
    }
    let wasMoving = states.values[stateIndex].current.track.isMoving
    let track = states.values[stateIndex].layOut(
      component, inFrame: frameNumber, placedBy: owner,
      landsAtOnce: landsAtOnce || containerShownAtOnce, timeSeconds: frameTimeSeconds,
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

  /// One component's track after a frame that laid it out as `component` at `timeSeconds`; a new
  /// motion starts at `motionStartSeconds` (nil: no finite time yet), only when `startsMotion`.
  static func nextTrack(
    after previous: Track?, laidOut component: NativeSwiftLaidOutComponent,
    timeSeconds: TimeInterval, motionStartSeconds: TimeInterval?, startsMotion: Bool,
    landsAtOnce: Bool
  ) -> Track {
    let laidOut = component.bounds
    guard var track = previous,
      !showsAtOnce(after: previous, laidOut: component, landsAtOnce: landsAtOnce)
    else {
      return Track(settledAt: component)
    }
    let target = track.motion == nil ? track.laidOutBounds : laidOut
    track.laidOutBounds = laidOut
    let mayAnimate =
      startsMotion && component.allowsAnimation
      && component.animationSpecID != NativeSwiftAnimationSpec.disabledID
    var motion = track.motion
    if motion?.startSeconds == nil { motion?.startSeconds = motionStartSeconds }
    if let running = motion, mayAnimate, target != running.target {
      motion = running.retargeted(
        to: target, at: timeSeconds, startingAt: motionStartSeconds,
        spec: component.animationSpec)
    } else if motion == nil, mayAnimate, target != track.shownBounds {
      motion = Motion(
        origin: track.shownBounds, target: target, startSeconds: motionStartSeconds,
        spec: component.animationSpec ?? .default)
    }
    track.shownBounds = motion?.bounds(at: timeSeconds) ?? target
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
    motionStartSeconds: TimeInterval?, startsMotion: Bool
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
      motionStartSeconds: motionStartSeconds, startsMotion: startsMotion, landsAtOnce: landsAtOnce)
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
