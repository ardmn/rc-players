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

  @Test func aLaidOutChangeAsksForTheFrameThatShowsIt() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0)

    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0)

    #expect(animator.needsNextFrame)
  }

  @Test func aSettledLayoutAsksForNoFrame() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0)

    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: Self.midAnimationSeconds)

    #expect(!animator.needsNextFrame)
  }

  @Test func aClockThatIsNotANumberShowsTheOrigin() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow)], timeSeconds: 0)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0)
    _ = animator.advance([Self.laidOut(Self.wide)], timeSeconds: 0)

    let shown = animator.advance([Self.laidOut(Self.wide)], timeSeconds: .nan)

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
    _ = animator.advance([Self.laidOut(Self.narrow, spec: instant)], timeSeconds: 0)
    _ = animator.advance([Self.laidOut(Self.wide, spec: instant)], timeSeconds: 0)

    let shown = animator.advance([Self.laidOut(Self.wide, spec: instant)], timeSeconds: 0)

    #expect(shown == [Self.wide])
    #expect(!animator.needsNextFrame)
  }

  @Test func componentsSharingAnIDPassThroughAsLaidOut() {
    var animator = NativeSwiftBoundsAnimator()
    _ = animator.advance([Self.laidOut(Self.narrow), Self.laidOut(Self.narrow)], timeSeconds: 0)

    let shown = animator.advance(
      [Self.laidOut(Self.wide), Self.laidOut(Self.wide)], timeSeconds: Self.midAnimationSeconds)

    #expect(shown == [Self.wide, Self.wide])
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
