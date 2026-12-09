import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Where a new target restarts a motion from, and how a clock that stops or goes back moves it.
@Suite struct NativeSwiftComponentBoundsStateRetargetTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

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
    #expect(host.animatedViews.anyViewAsksForFrames)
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
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// After the clock went back, a retarget to exactly the bounds shown leaves nothing to move, so it
  /// asks for no frame (design 4.3, 4.5).
  @Test func aRetargetToTheShownBoundsAfterTheClockWentBackAsksForNoFrame() {
    var host = AnimatingHost()
    let shownBeforeClockWentBack = host.showOneStepOfALaterWidthOracleMove()

    let retargetFrame = host.frame(at: 0, layingOut: shownBeforeClockWentBack)

    #expect(retargetFrame == shownBeforeClockWentBack)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A retarget with another spec runs for the new spec's duration from the retarget (design
  /// decision 1; ComponentAnimation.java:347-358@74b0bdd7c411).
  @Test func aRetargetWithAnotherSpecRunsForTheNewSpecsDuration() {
    let longMotionMillis: Float = 1_000
    let retargetSeconds = Clock.oracleStepSeconds
    let longMotionEndSeconds =
      retargetSeconds + TimeInterval(longMotionMillis) / Clock.millisecondsPerSecond
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.spec = .motion(durationMillis: longMotionMillis)
    host.frame(at: retargetSeconds, layingOut: Bounds.wider)

    let whenTheOldDurationEnds = host.frame(
      at: retargetSeconds + Clock.motionEndSeconds, layingOut: Bounds.wider)
    let stillAsking = host.animatedViews.anyViewAsksForFrames
    let atTheNewDurationsEnd = host.frame(at: longMotionEndSeconds, layingOut: Bounds.wider)

    #expect(whenTheOldDurationEnds.width < Bounds.wider.width)
    #expect(stillAsking)
    #expect(atTheNewDurationsEnd == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A running motion retargeted with a 0 ms spec shows the new target at once and asks for no
  /// frames (design 4.3: a restart over 0 ms gives no motion).
  @Test func aRetargetWithAZeroDurationSpecShowsTheNewTargetAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.spec = .motion(durationMillis: 0)

    let retargetFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(retargetFrame == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A change laid out on a non-numeric clock waits for a numeric frame, then plays `width-step100`
  /// (oracle parity test `aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne`).
  @Test func aChangeLaidOutOnANonNumericClockStartsOnTheNextNumericFrame() {
    let numericAgainSeconds = Clock.laterMotionStartSeconds + Clock.oracleStepSeconds
    var host = AnimatingHost()
    host.frame(at: Clock.laterMotionStartSeconds, layingOut: Bounds.zeroWidth)
    host.frame(at: .nan, layingOut: WidthStep100Oracle.target)

    let firstNumericFrame = host.frame(
      at: numericAgainSeconds, layingOut: WidthStep100Oracle.target)
    let oneStepLater = host.frame(
      at: numericAgainSeconds + Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(firstNumericFrame == Bounds.zeroWidth)
    #expect(
      WidthStep100Oracle.matches(oneStepLater.width, expected: WidthStep100Oracle.widthAfterOneStep)
    )
  }

  /// After the clock went back before the motion's start, a retarget restarts from the last shown
  /// bounds instead of jumping back to the old origin.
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
}

extension AnimatingHost {
  /// Starts `width-step100`'s move at `laterMotionStartSeconds` and returns its frame a step later.
  fileprivate mutating func showOneStepOfALaterWidthOracleMove() -> NativeSwiftComponentBounds {
    frame(
      at: BoundsStateTestClock.laterMotionStartSeconds, layingOut: BoundsStateTestBounds.zeroWidth)
    frame(at: BoundsStateTestClock.laterMotionStartSeconds, layingOut: WidthStep100Oracle.target)
    return frame(
      at: BoundsStateTestClock.laterMotionStartSeconds + BoundsStateTestClock.oracleStepSeconds,
      layingOut: WidthStep100Oracle.target)
  }
}
