import Foundation

// Restates AndroidX remote-core's layout animation (androidx-main eea249910d72, Component.java
// `layout`, animation/AnimateMeasure.java) in our own words.

/// Animates one document's layout changes over each component's spec on the host's frame times, as
/// AndroidX on its player clock (RemoteComposeView.java:1348-1362). Keyed by component id, so a
/// motion survives a view rebuild. Per frame: `beginFrame(at:)`, then `layOut` per component.
@_spi(LayoutAnimation) public struct NativeSwiftBoundsAnimator: Sendable {
  private var frame = Frame.initial
  /// Where a host's request to show its own layout change at once stands.
  private var landing = Landing.none
  private var components = ComponentTable()

  /// Whether a layout change may start or retarget an animation (AndroidX `isAnimationEnabled`).
  /// Off, a running motion plays on to its old target (Component.java:776-821); when it ends, the
  /// next layout shows the new bounds; AndroidX keeps the stale target (bug, Component.java:846-861).
  public var animationsEnabled = true

  /// Whether a later frame would show something else with nothing new written. On that frame the
  /// host lays out each moving component again, as AndroidX re-applies every motion per paint.
  public var needsNextFrame: Bool { components.hasMovingComponent }

  public init() {}

  /// Starts the next frame at `timeSeconds`, the host's display time, which advances while frames
  /// are drawn, as AndroidX's system clock. A component a frame does not lay out keeps its state
  /// and asks for frames until its motion's time is over.
  public mutating func beginFrame(at timeSeconds: TimeInterval) {
    frame = frame.next(at: timeSeconds)
    landing = landing.afterFrame
    components.endMotionsDone(at: frame.timeSeconds)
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
    components.update(componentID: componentID) { [frame] state in state?.hide(in: frame) }
  }

  /// Whether `componentID`'s motion runs on: a later frame would show it elsewhere.
  public func isMoving(componentID: Int) -> Bool { components.isMoving(componentID: componentID) }

  /// Whether `componentID` showed its laid-out bounds at once in the current frame.
  public func isShownAtOnce(componentID: Int) -> Bool {
    components[componentID]?.isShownAtOnce(in: frame) ?? false
  }

  /// The bounds to show for `component` in the current frame. Component ids are unique in a
  /// document (the decoder refuses duplicates), so whichever view places it, it is one component;
  /// every pass over a frame starts from the state the frame began with.
  public mutating func layOut(
    _ component: NativeSwiftLaidOutComponent,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    landing = landing.afterLayout
    let landsAtOnce = landing != .none || containerShownAtOnce
    return components.update(componentID: component.componentID) {
      [frame, animationsEnabled] state in
      ComponentState.layOut(
        component, updating: &state, in: frame, landsAtOnce: landsAtOnce,
        startsMotion: animationsEnabled)
    }
  }
}

extension NativeSwiftBoundsAnimator {
  /// The frame being laid out on the host's display clock, as AndroidX sets `currentTime` per
  /// paint (RemoteComposeView.java:1351).
  struct Frame: Equatable, Sendable {
    /// Counts frames, so that every layout pass of one frame starts from the same state.
    let number: UInt64
    /// The frame's time; the last finite one when the host passed a non-finite time.
    let timeSeconds: TimeInterval
    /// Whether the frame's time is before the last frame's.
    let clockWentBack: Bool

    /// Number 0 at time 0, before the host's first frame.
    static let initial = Frame(number: 0, timeSeconds: 0, clockWentBack: false)

    /// The frame after this one, at the host's `timeSeconds`.
    func next(at timeSeconds: TimeInterval) -> Frame {
      let isFinite = timeSeconds.isFinite
      return Frame(
        number: number + 1, timeSeconds: isFinite ? timeSeconds : self.timeSeconds,
        clockWentBack: isFinite && timeSeconds < self.timeSeconds)
    }
  }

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
