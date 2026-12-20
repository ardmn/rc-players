import Foundation
import Testing

@testable import RcNativePlayerCore

/// remote-core 1.0.0-alpha26's exit for a child a container's compositional layout hides
/// (`OVERRIDE_GONE`): `Component.applyCompositionalLayout` hands the GONE layout to the child's
/// `ComponentAnimation`, which keeps it VISIBLE until its presence track is done. The timings are
/// the ones `lean_fitbox_swap` asserts, where a FitBox gives up an alternative at t=100.
@Suite struct NativeSwiftLayoutExitTests {
  private static let linear = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)

  private static func spec(
    motion: Float = 100, visibility: Float = 100,
    exitSequence: Int = NativeSwiftAnimationSequence.concurrent
  ) -> NativeSwiftAnimationSpec {
    NativeSwiftAnimationSpec(
      motionDuration: motion, motionEasingType: linear, visibilityDuration: visibility,
      visibilityEasingType: linear, enterAnimation: NativeSwiftLayoutAnimation.fadeIn,
      exitAnimation: NativeSwiftLayoutAnimation.fadeOut
        | exitSequence << NativeSwiftAnimationSequence.shift)
  }

  /// Shown at t=0, given up by its container at t=0.1.
  private static func givenUp(
    spec: NativeSwiftAnimationSpec?, specID: Int? = 1
  ) -> NativeSwiftLayoutExitTracker {
    var tracker = NativeSwiftLayoutExitTracker()
    tracker.observe(
      id: 7, isDisplayed: true, isOverriddenGone: false, spec: spec, specID: specID,
      timeSeconds: 0)
    tracker.observe(
      id: 7, isDisplayed: false, isOverriddenGone: true, spec: spec, specID: specID,
      timeSeconds: 0.1)
    return tracker
  }

  @Test func aGivenUpChildExitsOverItsVisibilityDuration() {
    let tracker = Self.givenUp(spec: Self.spec(motion: 200, visibility: 100))
    #expect(tracker.isExiting(id: 7, atSeconds: 0.1))
    #expect(tracker.isExiting(id: 7, atSeconds: 0.15))
    // The motion does not extend a GONE exit: the layout dropped its geometry track.
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.2))
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.3))
  }

  @Test func anAfterExitWaitsOutTheMotionDurationFirst() {
    let tracker = Self.givenUp(
      spec: Self.spec(
        motion: 100, visibility: 100, exitSequence: NativeSwiftAnimationSequence.after))
    #expect(tracker.isExiting(id: 7, atSeconds: 0.2))
    #expect(tracker.isExiting(id: 7, atSeconds: 0.299))
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.3))
  }

  @Test func elapsedTimeCountsInWholeMilliseconds() {
    // 0.3 - 0.2 is a hair under 0.1 in binary; the reference's long clock reads exactly 100 ms.
    var tracker = NativeSwiftLayoutExitTracker()
    tracker.observe(
      id: 7, isDisplayed: true, isOverriddenGone: false, spec: Self.spec(), specID: 1,
      timeSeconds: 0.1)
    tracker.observe(
      id: 7, isDisplayed: false, isOverriddenGone: true, spec: Self.spec(), specID: 1,
      timeSeconds: 0.2)
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.3))
  }

  @Test func aComponentWithoutASpecPlaysTheDefaultExit() {
    let tracker = Self.givenUp(spec: nil, specID: nil)
    #expect(tracker.isExiting(id: 7, atSeconds: 0.399))
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.4))
  }

  @Test func aDisabledSpecHidesAtOnce() {
    let tracker = Self.givenUp(spec: Self.spec(), specID: 0)
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.1))
  }

  @Test func aZeroOrNonFiniteVisibilityDurationHidesAtOnce() {
    #expect(
      !Self.givenUp(spec: Self.spec(motion: 0, visibility: 0)).isExiting(id: 7, atSeconds: 0.1))
    #expect(
      !Self.givenUp(spec: Self.spec(motion: 0, visibility: .nan)).isExiting(id: 7, atSeconds: 0.1))
  }

  @Test func theFirstLayoutNeverExits() {
    var tracker = NativeSwiftLayoutExitTracker()
    tracker.observe(
      id: 7, isDisplayed: false, isOverriddenGone: true, spec: Self.spec(), specID: 1,
      timeSeconds: 0)
    #expect(!tracker.isExiting(id: 7, atSeconds: 0))
  }

  @Test func laterLayoutsKeepAnExitPlaying() {
    var tracker = Self.givenUp(spec: Self.spec())
    tracker.observe(
      id: 7, isDisplayed: false, isOverriddenGone: true, spec: Self.spec(), specID: 1,
      timeSeconds: 0.15)
    #expect(tracker.isExiting(id: 7, atSeconds: 0.15))
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.2))
  }

  @Test func showingTheChildAgainEndsItsExit() {
    var tracker = Self.givenUp(spec: Self.spec())
    tracker.observe(
      id: 7, isDisplayed: true, isOverriddenGone: false, spec: Self.spec(), specID: 1,
      timeSeconds: 0.15)
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.15))
  }

  @Test func aChildHiddenByItsOwnVisibilityIsNotALayoutExit() {
    var tracker = NativeSwiftLayoutExitTracker()
    tracker.observe(
      id: 7, isDisplayed: true, isOverriddenGone: false, spec: Self.spec(), specID: 1,
      timeSeconds: 0)
    tracker.observe(
      id: 7, isDisplayed: false, isOverriddenGone: false, spec: Self.spec(), specID: 1,
      timeSeconds: 0.1)
    #expect(!tracker.isExiting(id: 7, atSeconds: 0.1))
  }
}
