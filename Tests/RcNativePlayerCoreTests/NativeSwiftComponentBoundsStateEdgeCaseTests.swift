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
  /// How far two hosts' widths from the same motion may differ: Float rounding only.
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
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
    #expect(host.animatedViews.anyViewAsksForFrames)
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A frame before a motion's start shows its origin: AndroidX's easing is 0 at or before the
  /// start (CubicEasing.get, CubicEasing.java:151-153 at eea249910d72).
  @Test func aFrameBeforeTheMotionsStartShowsItsOrigin() {
    let start = Clock.laterMotionStartSeconds
    var host = AnimatingHost()
    host.frame(at: start, layingOut: Bounds.narrow)
    host.frame(at: start, layingOut: Bounds.wide)
    host.frame(at: start + Clock.oracleStepSeconds, layingOut: Bounds.wide)

    let beforeTheStart = host.frame(at: 0, layingOut: Bounds.wide)

    #expect(beforeTheStart == Bounds.narrow)
  }

  // MARK: - Hiding

  /// A component hidden mid-motion stops its motion and asks for no frames, while one still laid
  /// out keeps asking: a gone component is not animated (design 4.4, ComponentAnimation.java:325-335
  /// at 02ee036d85c7).
  @Test func aComponentHiddenMidAnimationStopsAskingForFrames() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutSibling(at: Bounds.wide)
    host.frame(at: 0, layingOut: Bounds.wide)
    host.layOutSibling(at: Bounds.narrow)

    host.hideInANewFrame(at: Clock.oracleStepSeconds)
    host.layOutSibling(at: Bounds.narrow)

    #expect(!host.animatedViews.asksForFrames(host.view))
    #expect(host.animatedViews.asksForFrames(host.siblingView))
  }

  /// Hidden mid-motion and shown again inside its time, the component shows its target at once, as
  /// one returning from GONE (design 4.4, Component.java:1387-1405 at 2aaa8d5aa2cf).
  @Test func aComponentShownAgainMidAnimationShowsItsTargetAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)
    host.hideInANewFrame(at: Clock.oracleStepSeconds)

    let shownAgain = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shownAgain == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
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
    #expect(!animatedViews.anyViewAsksForFrames)
  }

  /// A component whose view is rebuilt mid-motion continues exactly on the motion's path once the
  /// host hands its state to the new view, as AndroidX components are not rebuilt with their views
  /// (design 4.4, view replacement): `width-step100`'s widths, then its target.
  @Test func aComponentPlacedByANewViewMidAnimationKeepsItsMotion() {
    let firstView = AnimatedTestView()
    let rebuiltView = AnimatedTestView()
    var animatedViews = AnimatedViews()
    let target = Self.laidOut(AnimatingHost.componentID, WidthStep100Oracle.target)
    animatedViews.beginFrame(at: 0)
    _ = animatedViews.layOut(
      Self.laidOut(AnimatingHost.componentID, Bounds.zeroWidth), in: firstView)
    animatedViews.beginFrame(at: 0)
    _ = animatedViews.layOut(target, in: firstView)
    animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    let beforeRebuild = animatedViews.layOut(target, in: firstView)

    rebuiltView.boundsState = firstView.boundsState
    firstView.boundsState = NativeSwiftComponentBoundsState()
    animatedViews.beginFrame(at: 2 * Clock.oracleStepSeconds)
    let afterRebuild = animatedViews.layOut(target, in: rebuiltView)
    animatedViews.beginFrame(at: Clock.motionEndSeconds)
    let landed = animatedViews.layOut(target, in: rebuiltView)

    #expect(
      WidthStep100Oracle.matches(
        beforeRebuild.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(
      WidthStep100Oracle.matches(
        afterRebuild.width, expected: WidthStep100Oracle.widthAfterTwoSteps))
    #expect(landed == WidthStep100Oracle.target)
    #expect(!animatedViews.anyViewAsksForFrames)
  }

  // MARK: - Animations off

  /// With animations off a change shows its target at once (Component.java:777,
  /// `context.isAnimationEnabled()`), and once they are on again the next change animates.
  @Test func animationsTurnedOffSnapAndTurnedOnAgainAnimate() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.animationsEnabled = false

    let snapped = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)
    let snappedAsksForFrames = host.animatedViews.anyViewAsksForFrames
    host.animatedViews.animationsEnabled = true
    host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wider)
    let animated = host.frame(at: 3 * Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(snapped == Bounds.wide)
    #expect(!snappedAsksForFrames)
    #expect(animated.width > Bounds.wide.width && animated.width < Bounds.wider.width)
  }

  // MARK: - Stacked retargets

  /// Each of three retargets inside one motion starts where the running motion is at that moment,
  /// with no jump (design decision 1; AnimateMeasure updateTarget, AnimateMeasure.java:610-620),
  /// and the motion lands on the last target.
  @Test func stackedRetargetsEachStartWhereTheRunningMotionIsAndLandOnTheLast() {
    let lastTarget = Self.stackedRetargets[Self.stackedRetargets.count - 1]
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let retargetFrames = Self.stackedRetargets.map { retarget in
      host.frame(at: retarget.seconds, layingOut: retarget.target)
    }
    let runningMotionAtEachRetarget = Self.stackedRetargets.indices.map { index in
      Self.runningMotionShown(beforeRetargetAt: index)
    }
    let afterward = host.widths(
      at: Self.framesAfterTheStart.map { lastTarget.seconds + $0 }, layingOut: lastTarget.target)

    for (shown, running) in zip(retargetFrames, runningMotionAtEachRetarget) {
      #expect(abs(shown.width - running.width) <= Self.widthTolerance, "\(shown) vs \(running)")
    }
    #expect(afterward == afterward.sorted(), "toward the last target only: \(afterward)")
    #expect(afterward.last == lastTarget.target.width)
    #expect(!host.animatedViews.anyViewAsksForFrames)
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

  /// Three new targets, an oracle step apart, inside a default motion from narrow to wide.
  private static let stackedRetargets:
    [(seconds: TimeInterval, target: NativeSwiftComponentBounds)] =
      [
        (Clock.oracleStepSeconds, Bounds.wider),
        (2 * Clock.oracleStepSeconds, Bounds.narrow),
        (3 * Clock.oracleStepSeconds, Bounds.wide),
      ]

  /// What a fresh host shows at retarget `index`'s time if, after replaying the retargets before
  /// it, it keeps the previous target instead: where the running motion is then.
  private static func runningMotionShown(beforeRetargetAt index: Int) -> NativeSwiftComponentBounds
  {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    let earlierRetargets = stackedRetargets.prefix(index)
    for retarget in earlierRetargets {
      host.frame(at: retarget.seconds, layingOut: retarget.target)
    }
    let previousTarget = earlierRetargets.last?.target ?? Bounds.wide
    return host.frame(at: stackedRetargets[index].seconds, layingOut: previousTarget)
  }

  private static func isFiniteAndNotNegative(_ bounds: NativeSwiftComponentBounds) -> Bool {
    [bounds.x, bounds.y, bounds.width, bounds.height].allSatisfy { $0.isFinite }
      && bounds.width >= 0 && bounds.height >= 0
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
