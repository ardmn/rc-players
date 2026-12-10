import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Changes that land on their own frame without animating: animations off, a spec or layout that
/// does not animate, bounds that are not finite, and host layout changes.
@Suite struct NativeSwiftComponentBoundsStateLandingTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// With animations off a change shows on its own frame (Component.java:777@eea249910d72; oracle
  /// `anim-off-mid`, frame 9 shows the write of 100 at once).
  @Test func withAnimationsOffALaidOutChangeShowsOnItsOwnFrame() {
    var host = AnimatingHost()
    host.animatedViews.animationsEnabled = false

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// Under Reduce Motion (animations off) a new target mid-motion shows at once, honouring the
  /// setting where AndroidX plays the old motion on (Component.java:776-821@eea249910d72).
  @Test func underReduceMotionANewTargetMidAnimationShowsAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    host.animatedViews.animationsEnabled = false

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wider)

    #expect(shown == Bounds.wider)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A LayoutCompute change that may not animate lets the running motion play on, then shows the
  /// new layout: AndroidX keeps applying its AnimateMeasure (Component.java:776-821@eea249910d72).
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

  /// Turning animations off mid-motion lets the running motion play to its end: oracle
  /// `anim-off-mid`, off before frame 4, still shows 7.32 there and lands on 16.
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

  /// Bounds that are not finite show as laid out and never animate: no motion mixes in NaN.
  @Test func boundsThatAreNotFiniteShowAsLaidOutAndAskForNoFrame() {
    let notFinite = NativeSwiftComponentBounds(x: 0, y: 0, width: .nan, height: .infinity)
    var host = AnimatingHost()

    let changeFrame = host.change(from: Bounds.narrow, to: notFinite, at: 0)
    let nextFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: notFinite)

    #expect(changeFrame.height == notFinite.height)
    #expect(nextFrame.height == notFinite.height)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A spec with no motion duration shows a change on its own frame: a 0 ms motion is no motion.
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

  /// A duration that rounds to 0 ms is no motion: the change shows on its own frame.
  @Test func aMotionUnderHalfAMillisecondLandsWithoutAnimating() {
    let underHalfAMillisecond: Float = 0.4
    var host = AnimatingHost(spec: .motion(durationMillis: underHalfAMillisecond))

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A disabled spec (id 0, `AnimationSpec.DISABLED`) shows a change on its own frame: oracle
  /// `width-disabled-step100` goes from 0 straight to 16.
  @Test func aDisabledSpecLandsAChangeWithoutAnimating() {
    var host = AnimatingHost(animationSpecID: NativeSwiftAnimationSpec.disabledID)

    let changeFrame = host.change(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    #expect(changeFrame == WidthStep100Oracle.target)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A LayoutCompute with `animateChanges == false` makes AndroidX skip the animation
  /// (`m.getAllowsAnimation()`, Component.java:779@eea249910d72).
  @Test func aComputedLayoutThatDoesNotAnimateLandsOnItsOwnFrame() {
    var host = AnimatingHost(allowsAnimation: false)

    let shown = host.change(from: Bounds.narrow, to: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A host's own layout change (density, text size) lands at once, even mid-motion: the
  /// host, not the document, changed it.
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

  /// A host change lands on the next pass that places components, even after a frame whose only
  /// pass placed nothing (a landing request is kept until it is applied).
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
