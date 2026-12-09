import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// When a laid-out change animates, along which curve, and when it ends. AndroidX rules cite
/// androidx-main eea249910d72, remote-core.
@Suite struct NativeSwiftComponentBoundsStateMotionTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// Starts on the change's own frame, as the reference player's tween; AndroidX's frame of lag
  /// (`UPDATE_VARIABLES_BEFORE_LAYOUT`, CoreDocument.java:103) is not kept.
  @Test func aLaidOutChangeStartsItsMotionOnItsOwnFrame() {
    var host = AnimatingHost()

    let changeFrame = host.change(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    let nextFrame = host.frame(
      at: 2 * Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(changeFrame == Bounds.zeroWidth)
    #expect(
      WidthStep100Oracle.matches(nextFrame.width, expected: WidthStep100Oracle.widthAfterOneStep))
  }

  /// A laid-out change starts a motion, which asks for the frames that play it (design 4.3, 4.5).
  @Test func aLaidOutChangeAsksForTheFramesThatAnimateIt() {
    var host = AnimatingHost()

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide, at: 0)

    #expect(shown == Bounds.narrow)
    #expect(host.animatedViews.anyViewAsksForFrames)
  }

  /// A layout that does not change starts no motion and asks for no frame (design 4.3, 4.5).
  @Test func aSettledLayoutAsksForNoFrame() {
    var host = AnimatingHost()

    host.change(from: Bounds.narrow, to: Bounds.narrow)

    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A progress bar written every frame moves smoothly: no frame jumps past the writes, so there
  /// is no periodic catch-up (AndroidX bug D42).
  @Test func aWidthWrittenOnEveryFrameNeverMovesFurtherThanTheWrites() {
    let displayFramesPerSecond = 60
    let writeDurationSeconds = 2
    let widthWrittenPerFrame: Float = 1
    let frameSeconds = 1 / TimeInterval(displayFramesPerSecond)
    var host = AnimatingHost()

    let widths = (0...displayFramesPerSecond * writeDurationSeconds).map { frame in
      host.frame(
        at: TimeInterval(frame) * frameSeconds,
        layingOut: Bounds.bounds(width: Float(frame) * widthWrittenPerFrame)
      ).width
    }

    let steps = zip(widths, widths.dropFirst()).map { $1 - $0 }
    let largestStep = widthWrittenPerFrame + Self.floatRoundingTolerance
    #expect(steps.allSatisfy { $0 >= 0 && $0 <= largestStep }, "\(steps)")
  }

  /// Goes past the target, then ends exactly on it, without a second animation back.
  @Test func anOvershootingCurveEndsExactlyOnItsTarget() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    // Two thirds of the motion, where `CUBIC_OVERSHOOT` (0.34, 1.56, 0.64, 1) is past 1.
    let overshootSeconds = 2 * Clock.oracleStepSeconds
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let pastTheTarget = host.frame(at: overshootSeconds, layingOut: Bounds.wide)
    let atTheEnd = host.frame(at: Clock.motionEndSeconds, layingOut: Bounds.wide)
    let afterTheEnd = host.frame(
      at: Clock.motionEndSeconds + Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(pastTheTarget.width > Bounds.wide.width)
    #expect(atTheEnd == Bounds.wide)
    #expect(afterTheEnd == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// An overshoot towards a huge but finite target stays finite: the spec's "nothing NaN" rule.
  @Test func aFiniteTargetDoesNotProduceInfiniteOvershoot() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    var target = Bounds.wide
    target.x = .greatestFiniteMagnitude
    host.startAnimation(from: Bounds.narrow, to: target)

    let overshootSeconds = 2 * Clock.oracleStepSeconds
    let overshoot = host.frame(at: overshootSeconds, layingOut: target)
    let retargeted = host.frame(
      at: overshootSeconds + Clock.oracleStepSeconds / 2, layingOut: Bounds.wide)

    #expect(overshoot.isFinite)
    #expect(retargeted.isFinite)
  }

  /// Mirrors the reference player's `anAnticipatingCurveNeverMakesASizeNegative`.
  @Test func anAnticipatingCurveNeverMakesASizeNegative() {
    var host = AnimatingHost(spec: .motion(easing: .cubicAnticipate))
    host.startAnimation(from: Bounds.zeroWidth, to: Bounds.wide)

    let widths = host.widths(at: Clock.oracleFrameTimesSeconds, layingOut: Bounds.wide)

    #expect(widths.allSatisfy { $0 >= 0 }, "\(widths)")
    #expect(widths.last == Bounds.wide.width)
  }

  /// Mirrors the reference player's `anOvershootingCurveNeverMakesASizeNegative`.
  @Test func anOvershootingCurveNeverMakesASizeNegative() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    host.startAnimation(from: Bounds.wide, to: Bounds.zeroWidth)

    let widths = host.widths(at: Clock.oracleFrameTimesSeconds, layingOut: Bounds.zeroWidth)

    #expect(widths.allSatisfy { $0 >= 0 }, "\(widths)")
    #expect(widths.last == Bounds.zeroWidth.width)
  }

  /// The height counterpart of `anOvershootingCurveNeverMakesASizeNegative`: an overshooting
  /// shrink to 0 never shows a negative height (design decision 2: sizes are never negative).
  @Test func anOvershootingCurveNeverMakesAHeightNegative() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    host.startAnimation(from: Bounds.wide, to: Bounds.zeroHeight)

    let heights = Clock.oracleFrameTimesSeconds.map { seconds in
      host.frame(at: seconds, layingOut: Bounds.zeroHeight).height
    }

    #expect(heights.allSatisfy { $0 >= 0 }, "\(heights)")
    #expect(heights.last == Bounds.zeroHeight.height)
  }

  /// An overshooting motion runs on past its target until its time is up (design decision 2;
  /// AndroidX ends on eased progress, AnimateMeasure.java:538-545, bug D43, CL 4474075).
  @Test func anOvershootingAnimationRunsOnWhileItIsPastItsTarget() {
    // A fraction of the motion where `CUBIC_OVERSHOOT` (0.34, 1.56, 0.64, 1) is past 1.
    let overshootingFraction: TimeInterval = 0.7
    let overshootSeconds =
      TimeInterval(Self.longMotionMillis) * overshootingFraction / Clock.millisecondsPerSecond
    var host = AnimatingHost(
      spec: .motion(
        durationMillis: Self.longMotionMillis, easing: .cubicOvershoot,
        visibilityDurationMillis: Self.shortVisibilityMillis))
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let pastTheTarget = host.frame(at: overshootSeconds, layingOut: Bounds.wide)

    #expect(pastTheTarget.width > Bounds.wide.width)
    #expect(host.animatedViews.anyViewAsksForFrames)
  }

  /// A motion ends when its motion duration ends, not after a longer visibility duration (design
  /// decision 2; `isDone`, AnimateMeasure.java:538-545).
  @Test func anAnimationEndsWithItsMotionDurationNotALongerVisibilityDuration() {
    var host = AnimatingHost(spec: .motion(visibilityDurationMillis: Self.longMotionMillis))
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let afterTheMotion = host.frame(at: Clock.motionEndSeconds, layingOut: Bounds.wide)

    #expect(afterTheMotion == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// How far an eased step may exceed the written step: Float rounding only, far below a pixel.
  private static let floatRoundingTolerance: Float = 1e-3
  /// A duration longer than the default motion, so a fraction of it is far from both ends.
  private static let longMotionMillis: Float = 1_000
  /// A visibility duration shorter than `longMotionMillis`, which must not end the motion.
  private static let shortVisibilityMillis: Float = 100
}
