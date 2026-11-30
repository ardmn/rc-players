import Foundation
import Testing

@testable import RcNativePlayerCore

/// The bounds animator's contract with a host beyond what the AndroidX oracles cover: when it asks
/// for another frame, and what it shows for clocks and specs the oracles never use.
@Suite struct NativeSwiftBoundsAnimatorTests {
  private static let componentID = 10
  private static let narrow = NativeSwiftComponentBounds(x: 0, y: 0, width: 10, height: 5)
  private static let wide = NativeSwiftComponentBounds(x: 0, y: 0, width: 50, height: 5)
  /// A time inside the default spec's 300 ms, so the animation is still running.
  private static let midAnimationSeconds: TimeInterval = 0.1
  /// A time past the default spec's 300 ms from a start at 0.
  private static let pastTheEndSeconds: TimeInterval = 0.4
  /// `narrow`, then `wide`: the lag frame, then the frame that starts the animation at time 0.
  private static let animationStartFrames: [(number: UInt64, bounds: NativeSwiftComponentBounds)] =
    [(1, narrow), (2, wide), (3, wide)]

  @Test func aLaidOutChangeAsksForTheFrameThatShowsIt() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)

    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 2)

    #expect(animator.needsNextFrame)
  }

  @Test func aSettledLayoutAsksForNoFrame() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)

    _ = animator.advance(
      [Self.laidOut(Self.narrow)], timeSeconds: Self.midAnimationSeconds, frameNumber: 2)

    #expect(!animator.needsNextFrame)
  }

  @Test func aClockThatIsNotANumberShowsTheOrigin() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 2)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 3)

    let shown = animator.advance([Self.laidOut(Self.wide)], timeSeconds: .nan, frameNumber: 4)

    #expect(shown == [Self.narrow])
  }

  @Test func aZeroDurationSpecLandsWithoutAnimating() {
    let instant = NativeSwiftAnimationSpec(
      motionDuration: 0, motionEasingType: NativeSwiftAnimationSpec.default.motionEasingType,
      visibilityDuration: 0,
      visibilityEasingType: NativeSwiftAnimationSpec.default.visibilityEasingType,
      enterAnimation: NativeSwiftLayoutAnimation.fadeIn,
      exitAnimation: NativeSwiftLayoutAnimation.fadeOut)
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow, spec: instant)], timeSeconds: 0, frameNumber: 1)
    _ = animator.advance([Self.laidOut(Self.wide, spec: instant)], timeSeconds: 0, frameNumber: 2)

    let shown = animator.advance(
      [Self.laidOut(Self.wide, spec: instant)], timeSeconds: 0, frameNumber: 3)

    #expect(shown == [Self.wide])
    #expect(!animator.needsNextFrame)
  }

  @Test func componentsSharingAnIDPassThroughAsLaidOut() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance(
      [Self.laidOut(Self.narrow), Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)

    let shown = animator.advance(
      [Self.laidOut(Self.wide), Self.laidOut(Self.wide)], timeSeconds: Self.midAnimationSeconds,
      frameNumber: 2)

    #expect(shown == [Self.wide, Self.wide])
  }

  @Test func layingTheLagFrameOutAgainDoesNotStartTheAnimationEarly() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 2)

    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 2)

    #expect(animator.hasPendingChange)
    #expect(!animator.hasRunningAnimation)
    // The animation starts on the next frame, so that frame shows its origin.
    let shown = animator.advance(
      [Self.laidOut(Self.wide)], timeSeconds: Self.midAnimationSeconds, frameNumber: 3)
    #expect(shown == [Self.narrow])
    #expect(animator.hasRunningAnimation)
    #expect(!animator.hasPendingChange)
  }

  @Test func aFrameLaidOutAgainTakesItsNewLayoutInsteadOfAddingToTheOld() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 1)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0, frameNumber: 2)

    let shown = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0, frameNumber: 2)

    #expect(shown == [Self.narrow])
    #expect(!animator.needsNextFrame)
  }

  @Test func withAnimationsOffARunningAnimationKeepsItsTargetAndTheChangeLandsAfterIt() {
    let wider = NativeSwiftComponentBounds(x: 0, y: 0, width: 100, height: 5)
    var animator = NativeSwiftBoundsAnimator()
    var unchanged = NativeSwiftBoundsAnimator()
    for frame in Self.animationStartFrames {
      _ = animator.advance([Self.laidOut(frame.bounds)], timeSeconds: 0, frameNumber: frame.number)
      _ = unchanged.advance([Self.laidOut(frame.bounds)], timeSeconds: 0, frameNumber: frame.number)
    }
    let midFrame = UInt64(Self.animationStartFrames.count + 1)
    animator.animationsEnabled = false

    let midAnimation = animator.advance(
      [Self.laidOut(wider)], timeSeconds: Self.midAnimationSeconds, frameNumber: midFrame)
    let atTheEnd = animator.advance(
      [Self.laidOut(wider)], timeSeconds: Self.pastTheEndSeconds, frameNumber: midFrame + 1)
    let afterTheEnd = animator.advance(
      [Self.laidOut(wider)], timeSeconds: Self.pastTheEndSeconds, frameNumber: midFrame + 2)

    let notRetargeted = unchanged.advance(
      [Self.laidOut(Self.wide)], timeSeconds: Self.midAnimationSeconds, frameNumber: midFrame)
    #expect(midAnimation == notRetargeted)
    #expect(atTheEnd == [Self.wide])
    #expect(afterTheEnd == [wider])
    #expect(!animator.needsNextFrame)
  }

  /// `componentID` laid out at `bounds`, visible, with `spec` (the default when nil).
  private static func laidOut(
    _ bounds: NativeSwiftComponentBounds, spec: NativeSwiftAnimationSpec? = nil
  ) -> NativeSwiftLaidOutComponent {
    NativeSwiftLaidOutComponent(
      componentID: componentID, bounds: bounds, isHidden: false, animationSpecID: nil,
      animationSpec: spec)
  }
}
