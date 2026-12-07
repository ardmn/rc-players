import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, Component.java
// `layout`, animation/AnimateMeasure.java) in our own words.

/// The size and position animations of one document's components: a layout change starts
/// animating over the component's spec on the frame it is laid out. A host calls `beginFrame(at:)`
/// once per frame, then `layOut` for each placed component, all on one isolation.
///
/// Motions run on the frame times the host passes, as AndroidX's run on its player clock
/// (RemoteComposeView.java:1348-1362): a frozen clock holds them. State is keyed by component id,
/// as AndroidX keeps it on the component, so it survives a host rebuilding its views.
@_spi(LayoutAnimation) public struct NativeSwiftBoundsAnimator: Sendable {
  /// Each component's state, by component id.
  private var states: [Int: ComponentState] = [:]
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's time; the last finite one when the host passed a non-finite time.
  private var frameTimeSeconds: TimeInterval = 0
  /// Whether a component was laid out in the current frame; an unused frame is not counted.
  private var hasLaidOutCurrentFrame = false
  /// Where a host's request to show its own layout change at once stands.
  private var landing = Landing.none
  /// Components whose track is still moving.
  private var movingComponentIDs: Set<Int> = []
  /// Component ids two views share in the current frame: they cannot be animated apart.
  private var sharedComponentIDs: Set<Int> = []

  /// Whether a layout change may start or retarget an animation (AndroidX `isAnimationEnabled`).
  /// Off, a change shows at once; AndroidX plays on to the old target (Component.java:776-821).
  public var animationsEnabled = true

  /// How many components it keeps state for; stale ones are dropped on the next frame.
  var trackedComponentCount: Int { states.count }

  /// Whether a later frame would show something else with nothing new written.
  public var needsNextFrame: Bool { !movingComponentIDs.isEmpty }

  public init() {}

  /// Starts the next frame at `timeSeconds`. A component no container lays out on a frame counts
  /// as hidden on it.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    if timeSeconds.isFinite { frameTimeSeconds = timeSeconds }
    guard hasLaidOutCurrentFrame else { return }

    hasLaidOutCurrentFrame = false
    let previousFrame = frameNumber
    frameNumber += 1
    landing = landing.afterFrame
    sharedComponentIDs.removeAll(keepingCapacity: true)
    // A component the last frame did not lay out stops asking for frames, and its track is dropped.
    if states.values.contains(where: { $0.frameNumber != previousFrame }) {
      states = states.filter { $0.value.frameNumber == previousFrame }
    }
    if movingComponentIDs.contains(where: { states[$0] == nil }) {
      movingComponentIDs = movingComponentIDs.filter { states[$0] != nil }
    }
  }

  /// Marks a layout pass so motions are pruned even when the container has no children.
  public mutating func recordLayoutPass() {
    hasLaidOutCurrentFrame = true
  }

  /// Shows every component laid out until the next frame at its new bounds without animating: the
  /// host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landing = .requested
  }

  /// Records that `componentID` is hidden in the current frame: it hid itself after it was placed
  /// (a collapsible container, an empty FitBox), or is gone and not placed. It shows again at once.
  public mutating func hide(componentID: Int) {
    hasLaidOutCurrentFrame = true
    guard var state = states[componentID] else { return }

    state.frameNumber = frameNumber
    let laidOut = state.track.laidOutBounds
    state.track = Track(shownBounds: laidOut, laidOutBounds: laidOut, isHidden: true, motion: nil)
    state.isShownAtOnce = true
    states[componentID] = state
    movingComponentIDs.remove(componentID)
  }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame; a shared id
  /// always does.
  public func isShownAtOnce(componentID: Int) -> Bool {
    guard let state = states[componentID] else { return isShared(componentID) }

    return state.frameNumber == frameNumber && state.isShownAtOnce
  }

  /// The bounds to show for `component` in the current frame. `owner` is the host view showing it;
  /// a second pass over the same frame starts from the first pass's result.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, placedBy owner: ObjectIdentifier,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    let componentID = component.componentID
    hasLaidOutCurrentFrame = true
    landing = landing.afterLayout
    if states[componentID]?.isPlaced(inFrame: frameNumber, byAnotherThan: owner) == true {
      sharedComponentIDs.insert(componentID)
    }
    guard component.bounds.isFinite, !isShared(componentID) else {
      stopTracking(componentID)
      return component.bounds
    }
    guard var state = states[componentID] else {
      states[componentID] = ComponentState(
        firstLaidOut: component, inFrame: frameNumber, placedBy: owner)
      movingComponentIDs.remove(componentID)
      return component.bounds
    }

    let track = state.layOut(
      component, inFrame: frameNumber, placedBy: owner,
      landsAtOnce: landing != .none || containerShownAtOnce, timeSeconds: frameTimeSeconds,
      startsMotion: animationsEnabled)
    states[componentID] = state
    if track.isMoving {
      movingComponentIDs.insert(componentID)
    } else {
      movingComponentIDs.remove(componentID)
    }
    return track.shownBounds
  }

  /// Forgets a component that cannot be animated (shared id or non-finite bounds).
  private mutating func stopTracking(_ componentID: Int) {
    guard let state = states.removeValue(forKey: componentID) else { return }

    // An earlier view with this id may show other bounds: one more frame settles both.
    let earlierOwnerIsOff =
      state.frameNumber == frameNumber && state.track.shownBounds != state.track.laidOutBounds
    if earlierOwnerIsOff {
      movingComponentIDs.insert(componentID)
    } else {
      movingComponentIDs.remove(componentID)
    }
  }

  /// Whether two views laid `componentID` out in the current frame.
  private func isShared(_ componentID: Int) -> Bool {
    !sharedComponentIDs.isEmpty && sharedComponentIDs.contains(componentID)
  }
}

extension NativeSwiftBoundsAnimator {
  /// Where a host's request to land its own layout change stands: it holds until the frame after
  /// a layout pass showed it.
  enum Landing: Sendable {
    case none
    /// Asked for; the next layout pass shows it.
    case requested
    /// A layout pass of the current frame showed it; the next frame ends it.
    case landedCurrentFrame

    var afterLayout: Landing { self == .requested ? .landedCurrentFrame : self }
    var afterFrame: Landing { self == .landedCurrentFrame ? .none : self }
  }
}
