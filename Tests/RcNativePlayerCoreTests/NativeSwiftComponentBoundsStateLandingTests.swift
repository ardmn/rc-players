import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Changes that land on their own frame without animating: animations off, a spec or layout that
/// does not animate, bounds that are not finite, and host layout changes.
@Suite struct NativeSwiftComponentBoundsStateLandingTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// AndroidX lands a change without animating it when animations are off (Component.java:777).
  @Test func withAnimationsOffALaidOutChangeShowsOnItsOwnFrame() {
    var host = AnimatingHost()
    host.animatedViews.animationsEnabled = false

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// Under Reduce Motion a change mid-animation shows at once. AndroidX would play the old motion
  /// on (Component.java:776-821), but the platform setting wins.
  @Test func withAnimationsOffAChangeMidAnimationShowsAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    host.animatedViews.animationsEnabled = false

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(shown == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A change the component may not animate (a disabled spec, a LayoutCompute container) lets the
  /// running motion play on to its old target, as AndroidX keeps applying its `AnimateMeasure`
  /// (Component.java:776-821); the motion's end shows the new layout.
  @Test func aChangeTheComponentMayNotAnimatePlaysTheRunningMotionOn() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    let midAnimation = host.frame(
      at: Clock.oracleStepSeconds, layingOut: Bounds.wider, allowsAnimation: false)
    let askedForAFrame = host.animatedViews.anyViewAsksForFrames
    let atTheEnd = host.frame(
      at: Clock.motionEndSeconds, layingOut: Bounds.wider, allowsAnimation: false)

    #expect(
      WidthStep100Oracle.matches(midAnimation.width, expected: WidthStep100Oracle.widthAfterOneStep)
    )
    #expect(askedForAFrame)
    #expect(atTheEnd == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// Turning animations off starts no new one (Component.java:777), but a running one plays to its
  /// end, as AndroidX keeps applying its `AnimateMeasure`.
  @Test func withAnimationsOffARunningAnimationPlaysToItsEnd() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    host.animatedViews.animationsEnabled = false

    let midAnimation = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)
    let atTheEnd = host.frame(at: Clock.motionEndSeconds, layingOut: WidthStep100Oracle.target)

    #expect(
      WidthStep100Oracle.matches(midAnimation.width, expected: WidthStep100Oracle.widthAfterOneStep)
    )
    #expect(atTheEnd == WidthStep100Oracle.target)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// Bounds that are not finite show as laid out and never animate: the spec's "nothing NaN" rule.
  @Test func boundsThatAreNotFiniteShowAsLaidOutAndAskForNoFrame() {
    let notFinite = NativeSwiftComponentBounds(x: 0, y: 0, width: .nan, height: .infinity)
    var host = AnimatingHost()

    let changeFrame = host.change(from: Bounds.narrow, to: notFinite, at: 0)
    let nextFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: notFinite)

    #expect(changeFrame.height == notFinite.height)
    #expect(nextFrame.height == notFinite.height)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A spec with no motion duration shows a change on its own frame (design 4.3: no motion at 0 ms).
  @Test func aZeroDurationSpecLandsWithoutAnimating() {
    var host = AnimatingHost(spec: .motion(durationMillis: 0, visibilityDurationMillis: 0))

    let changeFrame = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(changeFrame == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A spec whose duration is not a finite number shows a change at once, as a 0 ms one.
  @Test(arguments: [Float.nan, .infinity])
  func aSpecWhoseDurationIsNotFiniteLandsWithoutAnimating(durationMillis: Float) {
    var host = AnimatingHost(spec: .motion(durationMillis: durationMillis))

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// The reference player rounds a motion to whole milliseconds (`rcMotionDurationMillis`).
  @Test func aMotionUnderHalfAMillisecondLandsWithoutAnimating() {
    let underHalfAMillisecond: Float = 0.4
    var host = AnimatingHost(spec: .motion(durationMillis: underHalfAMillisecond))

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A LayoutCompute with `animateChanges == false` makes AndroidX skip the animation
  /// (`m.getAllowsAnimation()`, Component.java:779).
  @Test func aComputedLayoutThatDoesNotAnimateLandsOnItsOwnFrame() {
    var host = AnimatingHost(allowsAnimation: false)

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A host's own layout change (size, density, text size) lands at once, even mid-motion (design
  /// 4.4, `hostChangedLayout`).
  @Test func aHostLayoutChangeLandsAtOnceEvenMidAnimation() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.animatedViews.beginFrame(at: Clock.oracleStepSeconds)

    host.animatedViews.landUntilNextFrame()
    let resized = host.layOutAgain(bounds: Bounds.wider)

    #expect(resized == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A host change reported before its layout pass (a text size change, then a new frame) still
  /// lands on that pass.
  @Test func aHostLayoutChangeLandsOnTheLayoutPassAfterIt() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    host.animatedViews.landUntilNextFrame()
    let resized = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(resized == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A host change lands on the next pass that places components, even when a frame's only pass
  /// placed nothing first (fix a0b888b3: a landing request is kept until it is applied).
  @Test func aHostLayoutChangeSkipsAPassThatPlacesNothing() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)
    host.animatedViews.landUntilNextFrame()
    host.animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    host.animatedViews.layOutNothing()

    let resized = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(resized == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A host change reported right after a frame that landed an earlier one still lands on the
  /// next layout pass.
  @Test func aHostLayoutChangeAfterALandedFrameLandsToo() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.landUntilNextFrame()
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    host.animatedViews.landUntilNextFrame()
    let resized = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(resized == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }
}
