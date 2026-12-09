import Foundation

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Bounds the bounds-state tests lay a component out at: any widths with narrow < wide < wider.
enum BoundsStateTestBounds {
  static let narrow = bounds(width: 10)
  static let wide = bounds(width: 50)
  static let wider = bounds(width: 100)
  static let zeroWidth = bounds(width: 0)
  /// `wide` with no height, for the height counterparts of width rules.
  static let zeroHeight = NativeSwiftComponentBounds(x: 0, y: 0, width: wide.width, height: 0)
  /// No width and no height: a zero-area origin, and a sibling's default bounds.
  static let empty = NativeSwiftComponentBounds(x: 0, y: 0, width: 0, height: 0)

  /// Any height: the tests move widths only.
  static let height: Float = 5

  static func bounds(width: Float) -> NativeSwiftComponentBounds {
    NativeSwiftComponentBounds(x: 0, y: 0, width: width, height: height)
  }
}

/// Frame times from the default spec's 300 ms motion and the AndroidX oracles' 100 ms clock step.
enum BoundsStateTestClock {
  static let millisecondsPerSecond: TimeInterval = 1_000
  /// AndroidX's default motion duration (AnimationSpec.java:43@eea249910d72).
  static let androidXDefaultMotionMilliseconds: TimeInterval = 300
  /// A default motion started at 0 is done at this time.
  static let motionEndSeconds = androidXDefaultMotionMilliseconds / millisecondsPerSecond
  /// The oracles' clock step, a third of the default motion.
  static let oracleStepSeconds = motionEndSeconds / TimeInterval(oracleStepsPerDefaultMotion)
  static let oracleStepsPerDefaultMotion = 3
  /// Frames an oracle step apart, over the default motion and one step past it.
  static let oracleFrameTimesSeconds = (0...oracleStepsPerDefaultMotion + 1).map { step in
    TimeInterval(step) * oracleStepSeconds
  }
  /// A motion start well after 0, so a clock that goes back to 0 is before it.
  static let laterMotionStartSeconds: TimeInterval = 10
}

/// AndroidX's `width-step100` oracle (Fixtures/size-animation): a 0 -> 16 width move over the
/// default spec, starting on frame 3.
enum WidthStep100Oracle {
  static let target = BoundsStateTestBounds.bounds(width: 16)
  /// Frame 4, one oracle step after the move starts.
  static let widthAfterOneStep: Float = 7.32
  /// Frame 5, two steps after.
  static let widthAfterTwoSteps: Float = 14.73
  /// The oracle prints widths to two decimals.
  static let printRounding: Float = 0.005

  /// Whether `width` is the oracle's printed `expected` width.
  static func matches(_ width: Float, expected: Float) -> Bool {
    abs(width - expected) <= printRounding
  }
}

/// A host view that keeps the animation of the component it shows, as the UIKit and AppKit views
/// do.
final class AnimatedTestView {
  var boundsState = NativeSwiftComponentBoundsState()
}

/// A frame clock and the views laid out through it: the pure core as a host drives it.
struct AnimatedViews {
  private(set) var clock = NativeSwiftLayoutFrameClock()
  /// Every view laid out so far, which frame demand reads.
  private var laidOutViews: [AnimatedTestView] = []

  var animationsEnabled: Bool {
    get { clock.animationsEnabled }
    set { clock.animationsEnabled = newValue }
  }

  /// Whether any view laid out so far asks for frames, by the core's own per-view answer; the
  /// hosts' bookkeeping of moving views (NativeMovingLayoutViews) is tested with the hosts.
  var anyViewAsksForFrames: Bool {
    laidOutViews.contains(where: asksForFrames)
  }

  /// Whether a later frame would advance `view`'s motion, as its bounds state answers.
  func asksForFrames(_ view: AnimatedTestView) -> Bool {
    view.boundsState.asksForFrames(on: clock)
  }

  mutating func beginFrame(at timeSeconds: TimeInterval) { clock.beginFrame(at: timeSeconds) }

  mutating func landUntilNextFrame() { clock.landUntilNextFrame() }

  /// Lays `component` out in `view` in the current frame; returns what that view shows.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, in view: AnimatedTestView,
    inContainerShownAtOnce containerShownAtOnce: Bool = false
  ) -> NativeSwiftComponentBounds {
    if !laidOutViews.contains(where: { $0 === view }) { laidOutViews.append(view) }
    return view.boundsState.layOut(
      component, in: clock.frameForLayout(placesComponents: true),
      containerShownAtOnce: containerShownAtOnce)
  }

  /// Runs a layout pass in the current frame that places no component, as an empty container's.
  mutating func layOutNothing() {
    _ = clock.frameForLayout(placesComponents: false)
  }

  /// Hides `view` in the current frame, through a pass that places nothing.
  mutating func hide(_ view: AnimatedTestView) {
    view.boundsState.hide(in: clock.frameForLayout(placesComponents: false))
  }

  /// Lays `component` out in `child` of `container` in the current frame, telling it whether the
  /// container showed its bounds at once, as the hosts' `place` does; returns what `child` shows.
  mutating func layOut(
    _ component: NativeSwiftLaidOutComponent, in child: AnimatedTestView,
    ofContainer container: AnimatedTestView
  ) -> NativeSwiftComponentBounds {
    layOut(
      component, in: child,
      inContainerShownAtOnce: container.boundsState.isShownAtOnce(in: clock.currentFrame))
  }
}

/// A host that lays one component out per frame through animated views.
struct AnimatingHost {
  static let componentID = 10
  /// Another component of the same document, which some frames lay out instead.
  static let siblingID = 11
  /// A component this one contains, in the tests where it is a container.
  static let childID = 12
  var animatedViews = AnimatedViews()
  /// The spec each layout carries; a test may change it between frames.
  var spec: NativeSwiftAnimationSpec?
  /// The spec id each layout carries; `NativeSwiftAnimationSpec.disabledID` never animates.
  let animationSpecID: Int?
  let allowsAnimation: Bool
  let view = AnimatedTestView()
  /// The view of `siblingID`.
  let siblingView = AnimatedTestView()

  init(
    spec: NativeSwiftAnimationSpec? = nil, animationSpecID: Int? = nil, allowsAnimation: Bool = true
  ) {
    self.spec = spec
    self.animationSpecID = animationSpecID
    self.allowsAnimation = allowsAnimation
  }

  /// Starts a frame at `timeSeconds`, lays the component out at `bounds`; returns what it shows.
  @discardableResult
  mutating func frame(
    at timeSeconds: TimeInterval, layingOut bounds: NativeSwiftComponentBounds,
    allowsAnimation: Bool? = nil
  ) -> NativeSwiftComponentBounds {
    animatedViews.beginFrame(at: timeSeconds)
    return layOutAgain(bounds: bounds, allowsAnimation: allowsAnimation)
  }

  /// Lays the component out at `bounds` in the current frame, animating it unless
  /// `allowsAnimation` (the host's setting when nil) says not; returns what it shows.
  @discardableResult
  mutating func layOutAgain(
    bounds: NativeSwiftComponentBounds, allowsAnimation: Bool? = nil
  ) -> NativeSwiftComponentBounds {
    animatedViews.layOut(
      NativeSwiftLaidOutComponent(
        componentID: Self.componentID, bounds: bounds, isHidden: false,
        animationSpecID: animationSpecID, animationSpec: spec,
        allowsAnimation: allowsAnimation ?? self.allowsAnimation),
      in: view)
  }

  /// The widths shown on frames at `timesSeconds`, each laying the component out at `bounds`.
  mutating func widths(
    at timesSeconds: [TimeInterval], layingOut bounds: NativeSwiftComponentBounds
  ) -> [Float] {
    timesSeconds.map { frame(at: $0, layingOut: bounds).width }
  }

  /// Starts a frame that lays out a sibling at `siblingBounds` but not this component, as when its
  /// container was not laid out again.
  mutating func layOutOnlyAnotherComponent(
    at timeSeconds: TimeInterval,
    siblingBounds: NativeSwiftComponentBounds = BoundsStateTestBounds.empty
  ) {
    animatedViews.beginFrame(at: timeSeconds)
    layOutSibling(at: siblingBounds)
  }

  /// Lays the sibling out at `bounds` in the current frame.
  mutating func layOutSibling(at bounds: NativeSwiftComponentBounds) {
    _ = animatedViews.layOut(
      NativeSwiftLaidOutComponent(
        componentID: Self.siblingID, bounds: bounds, isHidden: false, animationSpecID: nil,
        animationSpec: spec),
      in: siblingView)
  }

  /// Starts a frame at `timeSeconds` that hides the component and lays nothing out.
  mutating func hideInANewFrame(at timeSeconds: TimeInterval) {
    animatedViews.beginFrame(at: timeSeconds)
    animatedViews.hide(view)
  }

  /// Lays out the child of this component at `bounds` in `child`, in the current frame, after this
  /// component's own layout or hiding; returns what `child` shows.
  @discardableResult
  mutating func layOutChild(
    _ child: AnimatedTestView, at bounds: NativeSwiftComponentBounds
  ) -> NativeSwiftComponentBounds {
    animatedViews.layOut(
      NativeSwiftLaidOutComponent(
        componentID: Self.childID, bounds: bounds, isHidden: false, animationSpecID: nil,
        animationSpec: spec),
      in: child, ofContainer: view)
  }

  /// Shows `origin`, then lays out `target` at time 0, which starts the animation from `origin`.
  mutating func startAnimation(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds
  ) {
    frame(at: 0, layingOut: origin)
    frame(at: 0, layingOut: target)
  }

  /// Shows `origin`, then lays out `target` a step later: the change frame of a motion.
  @discardableResult
  mutating func change(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds,
    at changeSeconds: TimeInterval = BoundsStateTestClock.oracleStepSeconds
  ) -> NativeSwiftComponentBounds {
    frame(at: 0, layingOut: origin)
    return frame(at: changeSeconds, layingOut: target)
  }
}

/// Two host views that both place `AnimatingHost.componentID`, as a document sharing an id does.
struct TwoViewsSharingAComponent {
  var animatedViews = AnimatedViews()
  let firstView = AnimatedTestView()
  let secondView = AnimatedTestView()

  /// Lays the component out at `bounds` in `view`; returns what that view shows.
  @discardableResult
  mutating func layOut(
    _ bounds: NativeSwiftComponentBounds, inView view: AnimatedTestView
  ) -> NativeSwiftComponentBounds {
    animatedViews.layOut(
      NativeSwiftLaidOutComponent(
        componentID: AnimatingHost.componentID, bounds: bounds, isHidden: false,
        animationSpecID: nil, animationSpec: nil),
      in: view)
  }

  /// Starts a frame at `timeSeconds` and lays the component out at `bounds` in both views.
  @discardableResult
  mutating func frameInBothViews(
    at timeSeconds: TimeInterval, layingOut bounds: NativeSwiftComponentBounds
  ) -> [NativeSwiftComponentBounds] {
    animatedViews.beginFrame(at: timeSeconds)
    return [firstView, secondView].map { layOut(bounds, inView: $0) }
  }
}

extension NativeSwiftAnimationSpec {
  /// The default spec with another motion duration or curve, or visibility duration.
  static func motion(
    durationMillis: Float = NativeSwiftAnimationSpec.default.motionDuration,
    easing: NativeSwiftFloatEasingType? = nil,
    visibilityDurationMillis: Float = NativeSwiftAnimationSpec.default.visibilityDuration
  ) -> NativeSwiftAnimationSpec {
    NativeSwiftAnimationSpec(
      motionDuration: durationMillis,
      motionEasingType: easing.map { Int($0.rawValue) } ?? Self.default.motionEasingType,
      visibilityDuration: visibilityDurationMillis,
      visibilityEasingType: Self.default.visibilityEasingType,
      enterAnimation: Self.default.enterAnimation, exitAnimation: Self.default.exitAnimation)
  }
}
