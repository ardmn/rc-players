import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Edge cases of one component's size animation: zero sizes, non-finite layouts, extreme and
/// backward clocks, hiding, view reuse, animations turned off and stacked retargets.
@Suite struct NativeSwiftComponentBoundsStateEdgeCaseTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// Frames an oracle step apart from the first step after a motion's start to one step past its
  /// end.
  private static let framesAfterTheStart = Array(Clock.oracleFrameTimesSeconds.dropFirst())
  /// A host clock far from 0, as one counting from an epoch: a Double still tells 0.125 s apart.
  private static let hugeClockSeconds: TimeInterval = 1e15
  /// How far a width derived from two shown widths may be off them: Float rounding only.
  private static let widthTolerance: Float = 1e-3

  // MARK: - Zero sizes

  /// AndroidX mixes each edge from origin to target (AnimateMeasure.java:568-575), so a width
  /// growing from 0 is positive once the motion has started and lands on the target exactly.
  @Test func aWidthGrowingFromZeroIsPositiveWhileItGrowsAndLandsOnTheTarget() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: Bounds.wide)

    let widths = host.widths(at: Self.framesAfterTheStart, layingOut: Bounds.wide)

    #expect(widths.allSatisfy { $0.isFinite && $0 > 0 }, "\(widths)")
    #expect(widths == widths.sorted(), "a growing width never shrinks: \(widths)")
    #expect(widths.last == Bounds.wide.width)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// Bounds with no area grow on both axes from 0 (AnimateMeasure.java:548-585): no edge is ever
  /// negative or non-finite, and the motion lands on the target bounds exactly.
  @Test func boundsWithNoAreaGrowOnBothAxesAndLandOnTheTarget() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.empty, to: Bounds.wide)

    let shown = Self.framesAfterTheStart.map { host.frame(at: $0, layingOut: Bounds.wide) }

    #expect(shown.allSatisfy(Self.isFiniteAndNotNegative), "\(shown)")
    #expect(shown.dropLast().contains { $0.height > 0 && $0.height < Bounds.height })
    #expect(shown.last == Bounds.wide)
  }

  /// A shrink to 0 lands on exactly 0, never past it: AnimateMeasure.isDone ends on the target
  /// (AnimateMeasure.java:538-546), and a size is never negative.
  @Test func aWidthShrinkingToZeroNeverGoesNegativeAndLandsOnZero() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.wide, to: Bounds.zeroWidth)

    let widths = host.widths(at: Self.framesAfterTheStart, layingOut: Bounds.zeroWidth)

    #expect(widths.allSatisfy { $0.isFinite && $0 >= 0 }, "\(widths)")
    #expect(widths.last == 0)
    #expect(!host.animatedViews.needsNextFrame)
  }

  // MARK: - Non-finite layouts

  /// A layout that came out non-finite mid-motion must not leave a non-finite origin behind: the
  /// spec's "nothing NaN" rule, so the next finite layout shows at once and stays there.
  @Test(arguments: [Float.nan, .infinity, -.infinity])
  func aNonFiniteLayoutMidAnimationLeavesLaterFramesFiniteAndLanding(nonFiniteWidth: Float) {
    let nonFiniteSeconds = Clock.oracleStepSeconds
    let resumeSeconds = 2 * Clock.oracleStepSeconds
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.frame(at: nonFiniteSeconds, layingOut: Bounds.bounds(width: nonFiniteWidth))

    let later = [resumeSeconds, resumeSeconds + Clock.motionEndSeconds].map {
      host.frame(at: $0, layingOut: Bounds.wider)
    }

    #expect(later == [Bounds.wider, Bounds.wider])
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// After a non-finite layout, the next finite change animates again (Component.java:776-800
  /// starts an AnimateMeasure on any change): the animation state recovers.
  @Test(arguments: [Float.nan, .infinity, -.infinity])
  func aChangeAfterANonFiniteLayoutAnimatesAgain(nonFiniteWidth: Float) {
    let finiteAgainSeconds = Clock.oracleStepSeconds
    let changeSeconds = finiteAgainSeconds + Clock.motionEndSeconds
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.bounds(width: nonFiniteWidth))
    host.frame(at: finiteAgainSeconds, layingOut: Bounds.narrow)
    let settled = host.frame(at: changeSeconds, layingOut: Bounds.narrow)

    host.frame(at: changeSeconds, layingOut: Bounds.wide)
    let midMotion = host.frame(at: changeSeconds + Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(settled == Bounds.narrow)
    #expect(midMotion.width > Bounds.narrow.width && midMotion.width < Bounds.wide.width)
    #expect(host.animatedViews.needsNextFrame)
  }

  // MARK: - Host clocks

  /// AndroidX times motions in elapsed milliseconds from the start (AnimateMeasure.java:284-287),
  /// so a clock far from 0 animates as one near it: frames in between, landing on the target.
  @Test func aHugeClockStillAnimatesAndLands() {
    var host = AnimatingHost()
    host.frame(at: Self.hugeClockSeconds, layingOut: Bounds.narrow)
    host.frame(at: Self.hugeClockSeconds, layingOut: Bounds.wide)

    let widths = host.widths(
      at: Self.framesAfterTheStart.map { Self.hugeClockSeconds + $0 }, layingOut: Bounds.wide)

    #expect(widths.allSatisfy { $0.isFinite }, "\(widths)")
    #expect(widths.contains { $0 > Bounds.narrow.width && $0 < Bounds.wide.width }, "\(widths)")
    #expect(widths.last == Bounds.wide.width)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// A clock that goes back before the motion's start shows bounds on the motion's path, never
  /// beyond its ends or non-finite (the eased progress of AnimateMeasure.java:287 stays in 0...1
  /// for the standard curve), and the motion still lands once the clock passes its end.
  @Test func aClockGoingBackBeforeTheStartStaysOnThePathAndStillLands() {
    let start = Clock.laterMotionStartSeconds
    var host = AnimatingHost()
    host.frame(at: start, layingOut: Bounds.narrow)
    host.frame(at: start, layingOut: Bounds.wide)
    host.frame(at: start + Clock.oracleStepSeconds, layingOut: Bounds.wide)

    let afterGoingBack = host.widths(at: Self.framesAfterTheStart, layingOut: Bounds.wide)
    let pastTheEnd = host.frame(at: start + Clock.motionEndSeconds, layingOut: Bounds.wide)

    #expect(
      afterGoingBack.allSatisfy { $0 >= Bounds.narrow.width && $0 <= Bounds.wide.width },
      "\(afterGoingBack)")
    #expect(pastTheEnd == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  // MARK: - Hiding

  /// A component hidden mid-motion stops asking for frames once the motion's time is over: a gone
  /// to gone layout starts no motion (Component.java:781), so nothing keeps the host animating.
  @Test func aComponentHiddenMidAnimationStopsAskingForFrames() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    host.layOutOnlyAnotherComponent(at: 2 * Clock.oracleStepSeconds)
    host.layOutOnlyAnotherComponent(at: Clock.motionEndSeconds + Clock.oracleStepSeconds)

    #expect(!host.animatedViews.needsNextFrame)
  }

  /// Hidden mid-motion and shown again inside it, the component shows finite bounds on the motion's
  /// path and still lands on its target: never stuck mid-way.
  @Test func aComponentShownAgainMidAnimationLandsOnItsTarget() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    let shownAgain = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)
    let landed = host.frame(
      at: 2 * Clock.oracleStepSeconds + Clock.motionEndSeconds, layingOut: Bounds.wide)

    #expect(shownAgain.width >= Bounds.narrow.width && shownAgain.width <= Bounds.wide.width)
    #expect(landed == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  // MARK: - View reuse

  /// A view reused for another component shows that component where it is laid out: a component's
  /// first layout never animates (Component.java:776, `mFirstLayout`), whatever the view showed.
  @Test func aViewReusedForAnotherComponentShowsItWithoutAnimating() {
    let reusedView = AnimatedTestView()
    var animatedViews = AnimatedViews()
    animatedViews.beginFrame(at: 0)
    _ = animatedViews.layOut(Self.laidOut(AnimatingHost.componentID, Bounds.narrow), in: reusedView)

    animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    let shown = animatedViews.layOut(
      Self.laidOut(AnimatingHost.siblingID, Bounds.wide), in: reusedView)

    #expect(shown == Bounds.wide)
    #expect(!animatedViews.needsNextFrame)
  }

  /// A component whose view is rebuilt mid-motion keeps to the motion's path and lands once the
  /// host hands the state to the new view: AndroidX components are not rebuilt with their views.
  @Test func aComponentPlacedByANewViewMidAnimationKeepsItsMotion() {
    let firstView = AnimatedTestView()
    let rebuiltView = AnimatedTestView()
    var animatedViews = AnimatedViews()
    animatedViews.beginFrame(at: 0)
    _ = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.narrow), in: firstView)
    animatedViews.beginFrame(at: 0)
    _ = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.wide), in: firstView)
    animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    let beforeRebuild = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.wide), in: firstView)

    rebuiltView.boundsState = firstView.boundsState
    firstView.boundsState = NativeSwiftComponentBoundsState()
    animatedViews.beginFrame(at: 2 * Clock.oracleStepSeconds)
    let afterRebuild = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.wide), in: rebuiltView)
    animatedViews.beginFrame(at: Clock.motionEndSeconds + Clock.oracleStepSeconds)
    let landed = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.wide), in: rebuiltView)

    #expect(beforeRebuild.width > Bounds.narrow.width && beforeRebuild.width < Bounds.wide.width)
    #expect(afterRebuild.width >= beforeRebuild.width && afterRebuild.width <= Bounds.wide.width)
    #expect(landed == Bounds.wide)
    #expect(!animatedViews.needsNextFrame)
  }

  // MARK: - Animations off

  /// With animations off a change shows its target at once (Component.java:777,
  /// `context.isAnimationEnabled()`), and once they are on again the next change animates.
  @Test func animationsTurnedOffSnapAndTurnedOnAgainAnimate() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.animationsEnabled = false

    let snapped = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)
    let snappedAsksForFrames = host.animatedViews.needsNextFrame
    host.animatedViews.animationsEnabled = true
    host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wider)
    let animated = host.frame(at: 3 * Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(snapped == Bounds.wide)
    #expect(!snappedAsksForFrames)
    #expect(animated.width > Bounds.wide.width && animated.width < Bounds.wider.width)
  }

  // MARK: - Stacked retargets

  /// Each of three retargets inside one motion starts from the bounds shown then (AnimateMeasure
  /// updateTarget, AnimateMeasure.java:610-620): its frame lies between the previous frame and
  /// where the old motion would be now, no jump. The motion lands on the last target.
  @Test func stackedRetargetsEachStartFromTheShownBoundsAndLandOnTheLast() {
    let retargets: [(seconds: TimeInterval, target: NativeSwiftComponentBounds)] = [
      (Clock.oracleStepSeconds, Bounds.wider),
      (2 * Clock.oracleStepSeconds, Bounds.narrow),
      (3 * Clock.oracleStepSeconds, Bounds.wide),
    ]
    let lastTarget = Bounds.wide
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    var previousTarget = Bounds.wide
    var previousShown = Bounds.narrow

    for retarget in retargets {
      var withoutRetarget = host
      let oldMotionNow = withoutRetarget.frame(at: retarget.seconds, layingOut: previousTarget)
      let shown = host.frame(at: retarget.seconds, layingOut: retarget.target)
      #expect(
        Self.width(shown.width, liesBetween: previousShown.width, and: oldMotionNow.width),
        "retarget at \(retarget.seconds): shown \(shown.width), previous \(previousShown.width)")
      previousTarget = retarget.target
      previousShown = shown
    }
    let lastRetargetSeconds = retargets[retargets.count - 1].seconds
    let afterward = host.widths(
      at: Self.framesAfterTheStart.map { lastRetargetSeconds + $0 }, layingOut: lastTarget)

    #expect(afterward == afterward.sorted(), "toward the last target only: \(afterward)")
    #expect(afterward.last == lastTarget.width)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// An earlier pass of each frame at another target does not restart a running motion: every
  /// frame counts as its last pass only.
  @Test func anIntermediateTargetInEveryFrameLeavesTheMotionsPath() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wider)
    var lastTargetOnly = AnimatingHost()
    lastTargetOnly.startAnimation(from: Bounds.narrow, to: Bounds.wider)

    let shown = Self.framesAfterTheStart.map { seconds in
      host.frame(at: seconds, layingOut: Bounds.wide)
      return host.layOutAgain(bounds: Bounds.wider).width
    }
    let expected = lastTargetOnly.widths(at: Self.framesAfterTheStart, layingOut: Bounds.wider)

    #expect(shown == expected)
    #expect(shown.last == Bounds.wider.width)
  }

  /// Several layouts of one frame count as its last one only: AndroidX lays a frame out once, so
  /// the targets a host passed through on the way do not bend the motion.
  @Test func severalTargetsInOneFrameAnimateAsTheLastOneAlone() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    var lastTargetOnly = AnimatingHost()
    lastTargetOnly.frame(at: 0, layingOut: Bounds.narrow)

    host.frame(at: 0, layingOut: Bounds.wide)
    host.layOutAgain(bounds: Bounds.zeroWidth)
    host.layOutAgain(bounds: Bounds.wider)
    lastTargetOnly.frame(at: 0, layingOut: Bounds.wider)
    let shown = host.widths(at: Self.framesAfterTheStart, layingOut: Bounds.wider)
    let expected = lastTargetOnly.widths(at: Self.framesAfterTheStart, layingOut: Bounds.wider)

    #expect(shown == expected)
  }

  // MARK: - Helpers

  private static func isFiniteAndNotNegative(_ bounds: NativeSwiftComponentBounds) -> Bool {
    [bounds.x, bounds.y, bounds.width, bounds.height].allSatisfy { $0.isFinite }
      && bounds.width >= 0 && bounds.height >= 0
  }

  /// Whether `width` lies between `first` and `second`, in either order, within `widthTolerance`.
  private static func width(_ width: Float, liesBetween first: Float, and second: Float) -> Bool {
    width >= min(first, second) - widthTolerance && width <= max(first, second) + widthTolerance
  }

  /// Component `componentID` laid out visible at `bounds` with the default spec.
  private static func laidOut(
    _ componentID: Int, _ bounds: NativeSwiftComponentBounds
  ) -> NativeSwiftLaidOutComponent {
    NativeSwiftLaidOutComponent(
      componentID: componentID, bounds: bounds, isHidden: false, animationSpecID: nil,
      animationSpec: nil)
  }
}
