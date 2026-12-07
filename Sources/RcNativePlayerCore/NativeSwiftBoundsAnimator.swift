import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, Component.java
// `layout`, animation/AnimateMeasure.java) in our own words.

/// Animates one document's layout changes over each component's spec on the host's frame times, as
/// AndroidX on its player clock (RemoteComposeView.java:1348-1362). Keyed by component id, so a
/// motion survives a view rebuild. Per frame: `beginFrame(at:)`, then `layOut` per component.
@_spi(LayoutAnimation) public struct NativeSwiftBoundsAnimator: Sendable {
  /// Each component's state, by component id.
  private var states: [Int: ComponentState] = [:]
  /// The frame being laid out, counted by `beginFrame(at:)`.
  private var frameNumber: UInt64 = 0
  /// The current frame's time; the last finite one when the host passed a non-finite time.
  private var frameTimeSeconds: TimeInterval = 0
  /// Where a host's request to show its own layout change at once stands.
  private var landing = Landing.none
  /// Components whose track is still moving.
  private var movingComponentIDs: Set<Int> = []
  /// Component ids two views share in the current frame: they cannot be animated apart.
  private var sharedComponentIDs: Set<Int> = []

  /// Whether a layout change may start or retarget an animation (AndroidX `isAnimationEnabled`).
  /// Off, a change shows at once; AndroidX plays on to the old target (Component.java:776-821).
  public var animationsEnabled = true

  /// Whether a later frame would show something else with nothing new written.
  public var needsNextFrame: Bool { !movingComponentIDs.isEmpty }

  public init() {}

  /// Starts the next frame at `timeSeconds`. A component a frame does not lay out keeps its state,
  /// as AndroidX keeps it on the component, and asks for frames until its motion's time is over.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    if timeSeconds.isFinite { frameTimeSeconds = timeSeconds }
    frameNumber += 1
    landing = landing.afterFrame
    sharedComponentIDs.removeAll(keepingCapacity: true)
    movingComponentIDs = movingComponentIDs.filter { componentID in
      states[componentID]?.track.motion?.isDone(at: frameTimeSeconds) == false
    }
  }

  /// Shows every component laid out until the next frame at its new bounds without animating: the
  /// host itself changed the layout (its size, density or text size).
  public mutating func landUntilNextFrame() {
    landing = .requested
  }

  /// Records that `componentID` is hidden in the current frame: it hid itself after it was placed
  /// (a collapsible container, an empty FitBox), or is gone and not placed. It shows again at once.
  public mutating func hide(componentID: Int) {
    landing = landing.afterLayout
    states[componentID]?.hide(inFrame: frameNumber)
    movingComponentIDs.remove(componentID)
  }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame; a shared id
  /// always does.
  public func isShownAtOnce(componentID: Int) -> Bool {
    guard let state = states[componentID] else { return isShared(componentID) }

    return state.frameNumber == frameNumber && state.isShownAtOnce
  }

  /// The bounds to show for `component` in the current frame. `owner` is the host view showing it;
  /// every pass over a frame starts from the state the frame began with.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, placedBy owner: ObjectIdentifier,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    let componentID = component.componentID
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
