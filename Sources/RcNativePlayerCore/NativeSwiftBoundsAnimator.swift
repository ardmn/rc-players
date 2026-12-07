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
  /// Whether the current frame's time is before the last one's.
  private var clockWentBack = false
  /// Where a host's request to show its own layout change at once stands.
  private var landing = Landing.none
  /// Components whose track is still moving.
  private var movingComponentIDs: Set<Int> = []

  /// Whether a layout change may start or retarget an animation (AndroidX `isAnimationEnabled`).
  /// Off, a change shows at once; AndroidX plays on to the old target (Component.java:776-821).
  public var animationsEnabled = true

  /// Whether a later frame would show something else with nothing new written. On that frame the
  /// host lays out each moving component again, as AndroidX re-applies every motion per paint.
  public var needsNextFrame: Bool { !movingComponentIDs.isEmpty }

  public init() {}

  /// Starts the next frame at `timeSeconds`, the host's display time, which advances while frames
  /// are drawn, as AndroidX's system clock. A component a frame does not lay out keeps its state
  /// and asks for frames until its motion's time is over.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    clockWentBack = timeSeconds.isFinite && timeSeconds < frameTimeSeconds
    if timeSeconds.isFinite { frameTimeSeconds = timeSeconds }
    frameNumber += 1
    landing = landing.afterFrame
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

  /// Whether `componentID`'s motion runs on: a later frame would show it elsewhere.
  public func isMoving(componentID: Int) -> Bool { movingComponentIDs.contains(componentID) }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame.
  public func isShownAtOnce(componentID: Int) -> Bool {
    guard let state = states[componentID] else { return false }

    return state.frameNumber == frameNumber && state.isShownAtOnce
  }

  /// The bounds to show for `component` in the current frame. Component ids are unique in a
  /// document (the decoder refuses duplicates), so whichever view places it, it is one component;
  /// every pass over a frame starts from the state the frame began with.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    let componentID = component.componentID
    landing = landing.afterLayout
    guard component.bounds.isFinite else {
      // Bounds that cannot be compared are shown as laid out, and the next finite ones land.
      states.removeValue(forKey: componentID)
      movingComponentIDs.remove(componentID)
      return component.bounds
    }
    guard var state = states[componentID] else {
      states[componentID] = ComponentState(firstLaidOut: component, inFrame: frameNumber)
      return component.bounds
    }

    let track = state.layOut(
      component, inFrame: frameNumber,
      landsAtOnce: landing != .none || containerShownAtOnce, timeSeconds: frameTimeSeconds,
      startsMotion: animationsEnabled, clockWentBack: clockWentBack)
    states[componentID] = state
    if track.isMoving {
      movingComponentIDs.insert(componentID)
    } else {
      movingComponentIDs.remove(componentID)
    }
    return track.shownBounds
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
