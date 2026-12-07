import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Where a new target restarts a motion from, and how a clock that stops or goes back moves it.
@Suite struct NativeSwiftBoundsAnimatorRetargetTests {
  private typealias Bounds = AnimatorTestBounds
  private typealias Clock = AnimatorTestClock

  /// Restarts from the bounds shown then, CL 4474075's fix of AndroidX bug D42 (keeping the start
  /// time made the component jump part way to the new target).
  @Test func aChangeMidAnimationRestartsFromTheBoundsItShows() {
    let restartOrigin = WidthStep100Oracle.widthAfterTwoSteps
    let progressAfterOneStep =
      WidthStep100Oracle.widthAfterOneStep / WidthStep100Oracle.target.width
    let expectedNextWidth =
      restartOrigin + progressAfterOneStep * (Bounds.wider.width - restartOrigin)
    // Two oracle widths, each rounded, scaled by the move.
    let derivedWidthTolerance: Float = 0.05
    let retargetSeconds = 2 * Clock.oracleStepSeconds
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    let retargetFrame = host.frame(at: retargetSeconds, layingOut: Bounds.wider)
    let nextFrame = host.frame(
      at: retargetSeconds + Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(WidthStep100Oracle.matches(retargetFrame.width, expected: restartOrigin))
    #expect(abs(nextFrame.width - expectedNextWidth) <= derivedWidthTolerance)
  }

  /// AndroidX ends the done `AnimateMeasure` and lays the change out again in that frame
  /// (CoreDocument.java:2446-2451), so a new animation starts from the old target.
  @Test func aChangeOnTheFrameAnAnimationEndsStartsANewOneFromItsTarget() {
    let changeSeconds = Clock.motionEndSeconds + Clock.oracleStepSeconds
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    let changeFrame = host.frame(at: changeSeconds, layingOut: Bounds.wider)
    let nextFrame = host.frame(at: changeSeconds + Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(changeFrame == Bounds.wide, "the new animation starts on this frame, at its origin")
    #expect(nextFrame.width > Bounds.wide.width && nextFrame.width < Bounds.wider.width)
    #expect(host.animator.needsNextFrame)
  }

  /// A clock that is not a number holds the last finite time, as the reference player's
  /// `aHostClockThatIsNotANumberHoldsEveryChangeLikeAFrozenClock`; the next finite time moves on.
  @Test func aClockThatIsNotANumberHoldsTheLastTimeUntilAFiniteOneReturns() {
    var host = AnimatingHost()
    host.frame(at: Clock.laterMotionStartSeconds, layingOut: Bounds.narrow)
    host.frame(at: Clock.laterMotionStartSeconds, layingOut: Bounds.wide)
    let shownMidAnimation = host.frame(
      at: Clock.laterMotionStartSeconds + Clock.oracleStepSeconds, layingOut: Bounds.wide)

    let held = host.frame(at: .nan, layingOut: Bounds.wide)
    let landed = host.frame(
      at: Clock.laterMotionStartSeconds + Clock.motionEndSeconds, layingOut: Bounds.wide)

    #expect(shownMidAnimation != Bounds.narrow)
    #expect(held == shownMidAnimation)
    #expect(landed == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// After the clock went back before the motion's start, a retarget restarts from the last shown
  /// bounds: AndroidX's retarget origin is the bounds it last applied (AnimateMeasure.java:610-620).
  @Test func aRetargetAfterTheClockWentBackRestartsFromTheShownBounds() {
    var host = AnimatingHost()
    let shownBeforeClockWentBack = host.showOneStepOfALaterWidthOracleMove()

    let retargetFrame = host.frame(at: 0, layingOut: Bounds.wider)

    #expect(
      WidthStep100Oracle.matches(
        shownBeforeClockWentBack.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(retargetFrame == shownBeforeClockWentBack)
  }

  /// After the clock went back inside the motion, a retarget restarts from the last shown bounds,
  /// not from where the motion was at that earlier time.
  @Test func aRetargetAfterTheClockWentBackInsideTheMotionRestartsFromTheShownBounds() {
    let halfAStepAfterTheStart = Clock.laterMotionStartSeconds + Clock.oracleStepSeconds / 2
    var host = AnimatingHost()
    let shownBeforeClockWentBack = host.showOneStepOfALaterWidthOracleMove()

    let retargetFrame = host.frame(at: halfAStepAfterTheStart, layingOut: Bounds.wider)

    #expect(retargetFrame == shownBeforeClockWentBack)
  }

  /// A frame time of minus infinity holds the last finite time, so it is not a clock going back: a
  /// retarget restarts where the motion is at the held time, as the same frame at that time does.
  @Test func aRetargetOnAMinusInfinityFrameRestartsLikeTheHeldTime() {
    let heldSeconds = 3 * Clock.oracleStepSeconds
    var host = AnimatingHost()
    host.moveSkippedByTheFrameAt(heldSeconds)
    var heldClockHost = AnimatingHost()
    heldClockHost.moveSkippedByTheFrameAt(heldSeconds)

    let afterMinusInfinity = host.frame(at: -.infinity, layingOut: Bounds.wider)
    let atTheHeldTime = heldClockHost.frame(at: heldSeconds, layingOut: Bounds.wider)

    #expect(afterMinusInfinity == atTheHeldTime)
  }
}

extension AnimatingHost {
  /// Starts `width-step100`'s move at `laterMotionStartSeconds` and returns its frame a step later.
  fileprivate mutating func showOneStepOfALaterWidthOracleMove() -> NativeSwiftComponentBounds {
    frame(at: AnimatorTestClock.laterMotionStartSeconds, layingOut: AnimatorTestBounds.zeroWidth)
    frame(at: AnimatorTestClock.laterMotionStartSeconds, layingOut: WidthStep100Oracle.target)
    return frame(
      at: AnimatorTestClock.laterMotionStartSeconds + AnimatorTestClock.oracleStepSeconds,
      layingOut: WidthStep100Oracle.target)
  }

  /// Starts a narrow-to-wide motion, shows one step of it, then a frame at `skippingSeconds` that
  /// lays out only a sibling, so the last shown bounds are older than the frame time.
  mutating func moveSkippedByTheFrameAt(_ skippingSeconds: TimeInterval) {
    startAnimation(from: AnimatorTestBounds.narrow, to: AnimatorTestBounds.wide)
    frame(at: AnimatorTestClock.oracleStepSeconds, layingOut: AnimatorTestBounds.wide)
    layOutOnlyAnotherComponent(at: skippingSeconds)
  }
}
