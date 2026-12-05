import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, Component.java
// `layout`, animation/AnimateMeasure.java) in our own words.

/// The size and position animations of one document's components: a layout change starts
/// animating over the component's spec on the frame it is laid out. A host calls `beginFrame(at:)`
/// once per frame, then `layOut` for each placed component, all on one isolation.
@_spi(LayoutAnimation) public struct NativeSwiftBoundsAnimator: Sendable {
  /// Each component's state, by component id.
  private var states: [Int: ComponentState] = [:]
  /// How many components the current frame laid out or hid; more `states` means some are stale.
  private var componentsInCurrentFrame = 0
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's time; the last finite one when the host passed a non-finite time.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether the current frame's time is finite: only then can a motion start on it.
  private var frameTimeIsFinite = true
  /// The time of the last frame a layout pass used, before the current one.
  private var shownFrameTimeSeconds: TimeInterval?
  /// Set by `landUntilNextFrame()`: every component shows its new bounds at once until the frame
  /// after a layout pass that did so.
  private var landsAtOnce = false
  /// Whether a layout pass showed `landsAtOnce` in the current frame, so the next frame ends it.
  private var hasLandedCurrentFrame = false
  /// Whether a component was laid out in the current frame; an unused frame is not counted.
  private var hasLaidOutCurrentFrame = false
  /// The frame that laid out each component whose track is still moving.
  private var movingComponentFrames: [Int: UInt64] = [:]
  /// Component ids two views share in the current frame: they cannot be animated apart.
  private var sharedComponentIDs: Set<Int> = []

  /// Whether a layout change may start or retarget an animation (AndroidX `isAnimationEnabled`).
  /// Off, a change shows at once; AndroidX plays on to the old target (Component.java:776-821).
  public var animationsEnabled = true

  /// How many components it keeps state for; stale ones are dropped on the next frame.
  var trackedComponentCount: Int { states.count }

  /// Whether a later frame would show something else with nothing new written.
  public var needsNextFrame: Bool { !movingComponentFrames.isEmpty }

  public init() {}

  /// Starts the next frame at `timeSeconds`. A component no container lays out on a frame counts
  /// as hidden on it.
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
    // A component the last frame did not lay out stops asking for frames, and its track is dropped.
    if movingComponentFrames.values.contains(where: { $0 != previousFrame }) {
      movingComponentFrames = movingComponentFrames.filter { $0.value == previousFrame }
    }
    if states.count > componentsInCurrentFrame {
      states = states.filter { $0.value.current.frameNumber == previousFrame }
    }
    componentsInCurrentFrame = 0
  }

  /// Marks a layout pass so motions are pruned even when the container has no children.
  public mutating func recordLayoutPass() {
    hasLaidOutCurrentFrame = true
  }

  /// Shows every component laid out until the next frame at its new bounds without animating: the
  /// host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landsAtOnce = true
    // A pass that landed an earlier request must not end this one at the next frame.
    hasLandedCurrentFrame = false
  }

  /// Records that `componentID`, placed in the current frame, then hid itself (a collapsible
  /// container or an empty FitBox): it shows again at once.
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

  /// Records that `componentID` is hidden and not placed in the current frame: it shows again at
  /// once.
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
      owner: nil, isShownAtOnce: true)
    movingComponentFrames[componentID] = nil
  }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame; a shared id
  /// always does.
  public func isShownAtOnce(componentID: Int) -> Bool {
    guard let state = states[componentID] else { return isShared(componentID) }

    return state.current.frameNumber == frameNumber && state.isShownAtOnce
  }

  /// The bounds to show for `component` in the current frame. `owner` is the host view showing it;
  /// a second pass over the same frame starts again from the state before it.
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
      if let stateIndex { stopTracking(componentID, at: stateIndex) }
      return component.bounds
    }
    guard let stateIndex else {
      startTracking(component, placedBy: owner)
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

  /// Forgets a component that cannot be animated (shared id or non-finite bounds).
  private mutating func stopTracking(
    _ componentID: Int, at stateIndex: Dictionary<Int, ComponentState>.Index
  ) {
    let current = states.values[stateIndex].current
    // An earlier view with this id may show other bounds: one more frame settles both.
    let earlierOwnerIsOff =
      current.frameNumber == frameNumber
      && current.track.shownBounds != current.track.laidOutBounds
    if earlierOwnerIsOff {
      movingComponentFrames[componentID] = frameNumber
    } else if current.track.isMoving {
      movingComponentFrames[componentID] = nil
    }
    if current.frameNumber == frameNumber { componentsInCurrentFrame -= 1 }
    states.remove(at: stateIndex)
  }

  /// Tracks a component laid out for the first time; it shows where it is laid out.
  private mutating func startTracking(
    _ component: NativeSwiftLaidOutComponent, placedBy owner: ObjectIdentifier
  ) {
    componentsInCurrentFrame += 1
    if !movingComponentFrames.isEmpty { movingComponentFrames[component.componentID] = nil }
    states[component.componentID] = ComponentState(
      current: LaidOutTrack(track: Track(settledAt: component), frameNumber: frameNumber),
      beforeFrame: nil, owner: owner, isShownAtOnce: true)
  }

  /// Whether two views laid `componentID` out in the current frame.
  private func isShared(_ componentID: Int) -> Bool {
    !sharedComponentIDs.isEmpty && sharedComponentIDs.contains(componentID)
  }
}
