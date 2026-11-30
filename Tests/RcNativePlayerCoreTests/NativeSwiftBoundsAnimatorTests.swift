import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// The bounds animator's contract with a host beyond what the AndroidX oracles cover: when it asks
/// for another frame, and what it shows for clocks, specs and inputs the oracles never use. Each
/// expectation names the AndroidX rule (androidx-main eea249910d72, remote-core) it comes from.
@Suite struct NativeSwiftBoundsAnimatorTests {
  private static let narrow = NativeSwiftComponentBounds(x: 0, y: 0, width: 10, height: 5)
  private static let wide = NativeSwiftComponentBounds(x: 0, y: 0, width: 50, height: 5)
  private static let wider = NativeSwiftComponentBounds(x: 0, y: 0, width: 100, height: 5)
  private static let zeroWidth = NativeSwiftComponentBounds(x: 0, y: 0, width: 0, height: 5)
  /// The default spec's motion, from a start at 0: the animation is done at this time.
  private static let endSeconds =
    TimeInterval(NativeSwiftAnimationSpec.default.motionDuration) / millisecondsPerSecond
  /// The oracles' 100 ms clock step, a third of the default motion: an animation is running.
  private static let midAnimationSeconds = endSeconds / TimeInterval(stepsPerDefaultMotion)
  private static let stepsPerDefaultMotion = 3
  private static let millisecondsPerSecond: TimeInterval = 1_000
  /// A motion long enough that `CUBIC_OVERSHOOT` passes 1 well before it ends.
  private static let longMotionMillis: Float = 1_000
  /// A visibility duration that ends long before `longMotionMillis`.
  private static let shortVisibilityMillis: Float = 100
  /// A fraction of a motion where `CUBIC_OVERSHOOT` (0.34, 1.56, 0.64, 1) is past 1.
  private static let overshootingFraction: TimeInterval = 0.7
  private static let overshootOfLongMotionSeconds =
    TimeInterval(longMotionMillis) * overshootingFraction / millisecondsPerSecond
  /// Frames a step apart, as the oracles' clock, over the default motion and one step more.
  private static let frameTimesSeconds = (0...stepsPerDefaultMotion + 1).map { step in
    TimeInterval(step) * midAnimationSeconds
  }
  /// AndroidX's `width-step100` oracle (Fixtures/size-animation, frames 4 and 6): over the default
  /// spec, a 0 -> 16 width change is 7.32 wide 100 ms after it starts.
  private static let oracleMoveTarget = NativeSwiftComponentBounds(x: 0, y: 0, width: 16, height: 5)
  private static let oracleWidthAfter100Millis: Float = 7.32
  /// AndroidX's `width-step100` oracle, frame 5: the same change 200 ms after it starts.
  private static let oracleWidthAfter200Millis: Float = 14.73
  /// A width derived from two rounded oracle widths carries both roundings, scaled by the move.
  private static let derivedWidthTolerance: Float = 0.05
  /// A display's frame rate, for a host value written on every frame.
  private static let displayFramesPerSecond = 60
  /// Long enough for several default motions.
  private static let continuousWriteSeconds = 2
  /// How far each frame's write moves the width.
  private static let widthWrittenPerFrame: Float = 1
  /// A motion that rounds to 0 whole milliseconds.
  private static let underHalfAMillisecond: Float = 0.4
  /// The oracles print widths to two decimals.
  private static let oracleRounding: Float = 0.005
  /// A start well after 0, so a clock that goes back to 0 is before it.
  private static let motionStartSeconds: TimeInterval = 10

  /// A change starts its motion on the frame it is laid out, as the Kotlin player's tween does;
  /// AndroidX's frame of lag (`UPDATE_VARIABLES_BEFORE_LAYOUT`, CoreDocument.java:103) is not kept.
  @Test func aLaidOutChangeStartsItsMotionOnItsOwnFrame() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.zeroWidth)

    let changeFrame = host.frame(at: Self.midAnimationSeconds, Self.oracleMoveTarget)
    let nextFrame = host.frame(at: 2 * Self.midAnimationSeconds, Self.oracleMoveTarget)

    #expect(changeFrame == Self.zeroWidth)
    #expect(abs(nextFrame.width - Self.oracleWidthAfter100Millis) <= Self.oracleRounding)
  }

  /// With animations off AndroidX lands a change without animating it (Component.java:777).
  @Test func withAnimationsOffALaidOutChangeShowsOnItsOwnFrame() {
    var host = AnimatingHost()
    host.animator.animationsEnabled = false
    host.frame(at: 0, Self.narrow)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A change with animations off shows at once even while an animation runs, instead of waiting
  /// for it to end.
  @Test func withAnimationsOffAChangeMidAnimationShowsAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.zeroWidth, to: Self.oracleMoveTarget)
    host.animator.animationsEnabled = false

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wider)

    #expect(shown == Self.wider)
    #expect(!host.animator.needsNextFrame)
  }

  /// A retarget restarts from the bounds shown at that moment, as CL 4474075 fixes AndroidX bug D42
  /// (keeping the start time made the component jump part way to the new target).
  @Test func aChangeMidAnimationRestartsFromTheBoundsItShows() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.zeroWidth, to: Self.oracleMoveTarget)
    host.frame(at: Self.midAnimationSeconds, Self.oracleMoveTarget)
    let retargetSeconds = 2 * Self.midAnimationSeconds

    let retargetFrame = host.frame(at: retargetSeconds, Self.wider)
    let nextFrame = host.frame(at: retargetSeconds + Self.midAnimationSeconds, Self.wider)

    let restartOrigin = Self.oracleWidthAfter200Millis
    let progressAfter100Millis = Self.oracleWidthAfter100Millis / Self.oracleMoveTarget.width
    let expectedNextWidth =
      restartOrigin + progressAfter100Millis * (Self.wider.width - restartOrigin)
    #expect(abs(retargetFrame.width - restartOrigin) <= Self.oracleRounding)
    #expect(abs(nextFrame.width - expectedNextWidth) <= Self.derivedWidthTolerance)
  }

  /// A host value written on every frame (a progress bar) is followed smoothly: no frame moves
  /// further than the writes did, so there is no periodic catch-up (AndroidX bug D42).
  @Test func aWidthWrittenOnEveryFrameNeverMovesFurtherThanTheWrites() {
    var host = AnimatingHost()
    let frameSeconds = 1 / TimeInterval(Self.displayFramesPerSecond)
    let frameCount = Self.displayFramesPerSecond * Self.continuousWriteSeconds

    let widths = (0...frameCount).map { frame in
      host.frame(
        at: TimeInterval(frame) * frameSeconds,
        NativeSwiftComponentBounds(
          x: 0, y: 0, width: Float(frame) * Self.widthWrittenPerFrame, height: Self.wide.height)
      ).width
    }

    let steps = zip(widths, widths.dropFirst()).map { $1 - $0 }
    #expect(
      steps.allSatisfy { $0 >= 0 && $0 <= Self.widthWrittenPerFrame + Self.oracleRounding },
      "\(steps)")
  }

  @Test func aLaidOutChangeAsksForTheFramesThatAnimateIt() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)

    let shown = host.frame(at: 0, Self.wide)

    #expect(shown == Self.narrow)
    #expect(host.animator.needsNextFrame)
  }

  @Test func aSettledLayoutAsksForNoFrame() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)

    host.frame(at: Self.midAnimationSeconds, Self.narrow)

    #expect(!host.animator.needsNextFrame)
  }

  /// An overshooting curve goes past its target, then ends exactly on it at the end of its motion,
  /// neither staying past it nor starting a second animation back to it.
  @Test func anOvershootingCurveEndsExactlyOnItsTarget() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    host.startAnimation(from: Self.narrow, to: Self.wide)

    // Two thirds of the default motion, where `CUBIC_OVERSHOOT` (0.34, 1.56, 0.64, 1) is past 1.
    let overshootSeconds = 2 * Self.midAnimationSeconds
    let pastTheTarget = host.frame(at: overshootSeconds, Self.wide)
    let atTheEnd = host.frame(at: Self.endSeconds, Self.wide)
    let afterTheEnd = host.frame(at: Self.endSeconds + Self.midAnimationSeconds, Self.wide)

    #expect(pastTheTarget.width > Self.wide.width)
    #expect(atTheEnd == Self.wide)
    #expect(afterTheEnd == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// Mirrors the Kotlin player's `anAnticipatingCurveNeverMakesASizeNegative`.
  @Test func anAnticipatingCurveNeverMakesASizeNegative() {
    var host = AnimatingHost(spec: .motion(easing: .cubicAnticipate))
    host.startAnimation(from: Self.zeroWidth, to: Self.wide)

    let widths = Self.frameTimesSeconds.map { host.frame(at: $0, Self.wide).width }

    #expect(widths.allSatisfy { $0 >= 0 }, "\(widths)")
    #expect(widths.last == Self.wide.width)
  }

  /// Mirrors the Kotlin player's `anOvershootingCurveNeverMakesASizeNegative`.
  @Test func anOvershootingCurveNeverMakesASizeNegative() {
    var host = AnimatingHost(spec: .motion(easing: .cubicOvershoot))
    host.startAnimation(from: Self.wide, to: Self.zeroWidth)

    let widths = Self.frameTimesSeconds.map { host.frame(at: $0, Self.zeroWidth).width }

    #expect(widths.allSatisfy { $0 >= 0 }, "\(widths)")
    #expect(widths.last == Self.zeroWidth.width)
  }

  /// A clock that is not a number holds the last finite time, like a frozen clock (the Kotlin
  /// player's `aHostClockThatIsNotANumberHoldsEveryChangeLikeAFrozenClock`), and the next finite
  /// time moves on from there.
  @Test func aClockThatIsNotANumberHoldsTheLastTimeUntilAFiniteOneReturns() {
    var host = AnimatingHost()
    host.frame(at: Self.motionStartSeconds, Self.narrow)
    host.frame(at: Self.motionStartSeconds, Self.wide)
    let shownMidAnimation = host.frame(
      at: Self.motionStartSeconds + Self.midAnimationSeconds, Self.wide)

    let held = host.frame(at: .nan, Self.wide)
    let landed = host.frame(at: Self.motionStartSeconds + Self.endSeconds, Self.wide)

    #expect(shownMidAnimation != Self.narrow)
    #expect(held == shownMidAnimation)
    #expect(landed == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A retarget after the clock went back before the motion's start restarts from the bounds the
  /// last frame showed, so the component does not jump back to the old origin.
  @Test func aRetargetAfterTheClockWentBackRestartsFromTheShownBounds() {
    var host = AnimatingHost()
    host.frame(at: Self.motionStartSeconds, Self.zeroWidth)
    host.frame(at: Self.motionStartSeconds, Self.oracleMoveTarget)
    let shownBeforeClockWentBack = host.frame(
      at: Self.motionStartSeconds + Self.midAnimationSeconds, Self.oracleMoveTarget)

    let retargetFrame = host.frame(at: 0, Self.wider)

    #expect(
      abs(shownBeforeClockWentBack.width - Self.oracleWidthAfter100Millis) <= Self.oracleRounding)
    #expect(retargetFrame == shownBeforeClockWentBack)
  }

  /// A retarget after the clock went back to a time still inside the motion restarts from the
  /// bounds the last frame showed, not from where the motion was at that earlier time.
  @Test func aRetargetAfterTheClockWentBackInsideTheMotionRestartsFromTheShownBounds() {
    var host = AnimatingHost()
    host.frame(at: Self.motionStartSeconds, Self.zeroWidth)
    host.frame(at: Self.motionStartSeconds, Self.oracleMoveTarget)
    let shownBeforeClockWentBack = host.frame(
      at: Self.motionStartSeconds + Self.midAnimationSeconds, Self.oracleMoveTarget)

    let retargetFrame = host.frame(
      at: Self.motionStartSeconds + Self.midAnimationSeconds / 2, Self.wider)

    #expect(retargetFrame == shownBeforeClockWentBack)
  }

  @Test func boundsThatAreNotFiniteShowAsLaidOutAndAskForNoFrame() {
    let notFinite = NativeSwiftComponentBounds(x: 0, y: 0, width: .nan, height: .infinity)
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)

    let changeFrame = host.frame(at: 0, notFinite)
    let nextFrame = host.frame(at: Self.midAnimationSeconds, notFinite)

    #expect(changeFrame.height == notFinite.height)
    #expect(nextFrame.height == notFinite.height)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func aZeroDurationSpecLandsWithoutAnimating() {
    var host = AnimatingHost(spec: .motion(durationMillis: 0, visibilityDurationMillis: 0))
    host.frame(at: 0, Self.narrow)

    let changeFrame = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(changeFrame == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A LayoutCompute with `animateChanges == false` makes AndroidX skip the animation
  /// (`m.getAllowsAnimation()`, Component.java:779): the change shows on its own frame.
  @Test func aComputedLayoutThatDoesNotAnimateLandsOnItsOwnFrame() {
    var host = AnimatingHost(allowsAnimation: false)
    host.frame(at: 0, Self.narrow)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  @Test(arguments: [Float.nan, .infinity])
  func aSpecWhoseDurationIsNotFiniteLandsWithoutAnimating(durationMillis: Float) {
    var host = AnimatingHost(spec: .motion(durationMillis: durationMillis))
    host.frame(at: 0, Self.narrow)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func componentsSharingAnIDShowAsLaidOut() {
    var animator = NativeSwiftBoundsAnimator()
    let first = LayoutOwner()
    let second = LayoutOwner()
    animator.beginFrame(at: 0)
    _ = animator.layOut(Self.component(Self.narrow), placedBy: ObjectIdentifier(first))
    _ = animator.layOut(Self.component(Self.narrow), placedBy: ObjectIdentifier(second))
    animator.beginFrame(at: Self.midAnimationSeconds)

    let shown = [first, second].map { owner in
      animator.layOut(Self.component(Self.wide), placedBy: ObjectIdentifier(owner))
    }

    #expect(shown == [Self.wide, Self.wide])
    #expect(!animator.needsNextFrame)
  }

  /// A second view placing an id mid-change leaves the first showing the start of its motion: one
  /// more frame shows both as laid out.
  @Test func anIDSharedMidChangeAsksForTheFrameThatShowsBothAsLaidOut() {
    var animator = NativeSwiftBoundsAnimator()
    let first = LayoutOwner()
    let second = LayoutOwner()
    animator.beginFrame(at: 0)
    _ = animator.layOut(Self.component(Self.narrow), placedBy: ObjectIdentifier(first))
    animator.beginFrame(at: Self.midAnimationSeconds)
    _ = animator.layOut(Self.component(Self.wide), placedBy: ObjectIdentifier(first))
    _ = animator.layOut(Self.component(Self.wide), placedBy: ObjectIdentifier(second))
    let askedForAFrame = animator.needsNextFrame
    animator.beginFrame(at: 2 * Self.midAnimationSeconds)

    let shown = [first, second].map { owner in
      animator.layOut(Self.component(Self.wide), placedBy: ObjectIdentifier(owner))
    }

    #expect(askedForAFrame)
    #expect(shown == [Self.wide, Self.wide])
    #expect(!animator.needsNextFrame)
  }

  /// The Kotlin player rounds a motion to whole milliseconds (`rcMotionDurationMillis`).
  @Test func aMotionUnderHalfAMillisecondLandsWithoutAnimating() {
    var host = AnimatingHost(spec: .motion(durationMillis: Self.underHalfAMillisecond))
    host.frame(at: 0, Self.narrow)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func aContainerThatHidItselfIsShownAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)
    host.frame(at: Self.midAnimationSeconds, Self.wide)

    host.animator.hideInCurrentFrame(componentID: AnimatingHost.componentID)

    #expect(host.animator.isShownAtOnce(componentID: AnimatingHost.componentID))
  }

  /// A component that shows as laid out because its id is shared is shown at once, so the
  /// children it holds land with it rather than move inside a box that jumped.
  @Test func componentsSharingAnIDAreShownAtOnce() {
    var animator = NativeSwiftBoundsAnimator()
    let first = LayoutOwner()
    let second = LayoutOwner()
    animator.beginFrame(at: 0)
    _ = animator.layOut(Self.component(Self.narrow), placedBy: ObjectIdentifier(first))
    _ = animator.layOut(Self.component(Self.narrow), placedBy: ObjectIdentifier(second))
    animator.beginFrame(at: Self.midAnimationSeconds)

    for owner in [first, second] {
      _ = animator.layOut(Self.component(Self.wide), placedBy: ObjectIdentifier(owner))
    }

    #expect(animator.isShownAtOnce(componentID: AnimatingHost.componentID))
  }

  @Test func layingTheChangeFrameOutAgainKeepsItsMotion() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.zeroWidth)
    host.frame(at: 0, Self.oracleMoveTarget)

    host.layOutAgain(Self.oracleMoveTarget)
    let nextFrame = host.frame(at: Self.midAnimationSeconds, Self.oracleMoveTarget)

    #expect(abs(nextFrame.width - Self.oracleWidthAfter100Millis) <= Self.oracleRounding)
    #expect(host.animator.needsNextFrame)
  }

  @Test func aFrameLaidOutAgainTakesItsNewLayoutInsteadOfAddingToTheOld() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)
    host.frame(at: 0, Self.wide)

    let shown = host.layOutAgain(Self.narrow)

    #expect(shown == Self.narrow)
    #expect(!host.animator.needsNextFrame)
  }

  /// Turning animations off starts no new animation (`isAnimationEnabled`, Component.java:777), but
  /// one already running plays to its end, as AndroidX's `AnimateMeasure` keeps applying.
  @Test func withAnimationsOffARunningAnimationPlaysToItsEnd() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.zeroWidth, to: Self.oracleMoveTarget)
    host.animator.animationsEnabled = false

    let midAnimation = host.frame(at: Self.midAnimationSeconds, Self.oracleMoveTarget)
    let atTheEnd = host.frame(at: Self.endSeconds, Self.oracleMoveTarget)

    #expect(abs(midAnimation.width - Self.oracleWidthAfter100Millis) <= Self.oracleRounding)
    #expect(atTheEnd == Self.oracleMoveTarget)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func aHostLayoutChangeLandsAtOnceEvenMidAnimation() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.narrow, to: Self.wide)

    host.animator.beginFrame(at: Self.midAnimationSeconds)
    host.animator.landUntilNextFrame()
    let resized = host.layOutAgain(Self.wider)

    #expect(resized == Self.wider)
    #expect(!host.animator.needsNextFrame)
  }

  /// A component no container placed on a frame was gone or hidden there; this player shows a
  /// visibility change on the frame it happens, so its bounds land with it, not a frame later.
  @Test func aComponentShownAfterAFrameWithoutItLandsAtItsNewBoundsAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)
    host.layOutOnlyAnotherComponent(at: 0)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A host may start several frames before one layout pass (two installs, or one that failed):
  /// only a frame a layout pass used counts, so the component is not taken for hidden.
  @Test func framesStartedWithoutALayoutPassDoNotLandARunningAnimation() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.zeroWidth, to: Self.oracleMoveTarget)

    host.animator.beginFrame(at: Self.midAnimationSeconds)
    let shown = host.frame(at: Self.midAnimationSeconds, Self.oracleMoveTarget)

    #expect(abs(shown.width - Self.oracleWidthAfter100Millis) <= Self.oracleRounding)
    #expect(shown.height == Self.oracleMoveTarget.height)
    #expect(host.animator.needsNextFrame)
  }

  /// A host change reported before its layout pass (a text size change, then a new frame before
  /// layout) still lands that pass.
  @Test func aHostLayoutChangeLandsOnTheLayoutPassAfterIt() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.narrow, to: Self.wide)

    host.animator.landUntilNextFrame()
    let resized = host.frame(at: Self.midAnimationSeconds, Self.wider)

    #expect(resized == Self.wider)
    #expect(!host.animator.needsNextFrame)
  }

  /// A change laid out on the frame a running animation ends: AndroidX ends the done
  /// `AnimateMeasure` and lays the change out again in that frame (CoreDocument.java:2446-2451),
  /// so a new animation starts there from the old target instead of landing.
  @Test func aChangeOnTheFrameAnAnimationEndsStartsANewOneFromItsTarget() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.narrow, to: Self.wide)
    host.frame(at: Self.midAnimationSeconds, Self.wide)
    let changeSeconds = Self.endSeconds + Self.midAnimationSeconds

    let changeFrame = host.frame(at: changeSeconds, Self.wider)
    let nextFrame = host.frame(at: changeSeconds + Self.midAnimationSeconds, Self.wider)

    #expect(changeFrame == Self.wide, "the new animation starts on this frame, at its origin")
    #expect(nextFrame.width > Self.wide.width && nextFrame.width < Self.wider.width)
    #expect(host.animator.needsNextFrame)
  }

  /// An animation ends when its motion's time is up, as the Kotlin player's tween: not when an
  /// overshooting curve first reaches 1, nor later for a longer visibility duration. AndroidX's
  /// `isDone` (AnimateMeasure.java:538-545) does both: bug D43, fixed in CL 4474075.
  @Test func anAnimationEndsWhenItsMotionDurationEnds() {
    var overshooting = AnimatingHost(
      spec: .motion(
        durationMillis: Self.longMotionMillis, easing: .cubicOvershoot,
        visibilityDurationMillis: Self.shortVisibilityMillis))
    var longVisibility = AnimatingHost(
      spec: .motion(visibilityDurationMillis: Self.longMotionMillis))
    overshooting.startAnimation(from: Self.narrow, to: Self.wide)
    longVisibility.startAnimation(from: Self.narrow, to: Self.wide)

    let pastTheTarget = overshooting.frame(at: Self.overshootOfLongMotionSeconds, Self.wide)
    let afterTheMotion = longVisibility.frame(at: Self.endSeconds, Self.wide)

    #expect(pastTheTarget.width > Self.wide.width)
    #expect(overshooting.animator.needsNextFrame)
    #expect(afterTheMotion == Self.wide)
    #expect(!longVisibility.animator.needsNextFrame)
  }

  /// A container that hides itself in its own layout (a collapsible row, an empty FitBox) is
  /// hidden on that frame, so it shows again at its bounds at once.
  @Test func aComponentHiddenAfterItWasPlacedShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)
    host.frame(at: 0, Self.narrow)
    host.animator.hideInCurrentFrame(componentID: AnimatingHost.componentID)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A later layout pass of the same frame hides a component an earlier pass placed shown: it is
  /// hidden on that frame, so it shows again at its bounds at once.
  @Test func aComponentHiddenUnplacedByARepeatPassShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, Self.narrow)
    host.frame(at: 0, Self.narrow)
    host.animator.hideUnplaced(componentID: AnimatingHost.componentID)

    let shown = host.frame(at: Self.midAnimationSeconds, Self.wide)

    #expect(shown == Self.wide)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func aComponentNoLongerLaidOutStopsAskingForFrames() {
    var host = AnimatingHost()
    host.startAnimation(from: Self.narrow, to: Self.wide)

    host.layOutOnlyAnotherComponent(at: Self.midAnimationSeconds)
    host.layOutOnlyAnotherComponent(at: Self.midAnimationSeconds)

    #expect(!host.animator.needsNextFrame)
  }

  private static func component(_ bounds: NativeSwiftComponentBounds) -> NativeSwiftLaidOutComponent
  {
    NativeSwiftLaidOutComponent(
      componentID: AnimatingHost.componentID, bounds: bounds, isHidden: false,
      animationSpecID: nil, animationSpec: nil)
  }
}

/// The layout item that places a component, as a host's view is.
private final class LayoutOwner {}

/// A host that lays one component out per frame through an animator.
private struct AnimatingHost {
  static let componentID = 10
  /// Another component of the same document, which some frames lay out instead.
  static let siblingID = 11
  var animator = NativeSwiftBoundsAnimator()
  let spec: NativeSwiftAnimationSpec?
  let allowsAnimation: Bool
  private let owner = LayoutOwner()
  private let siblingOwner = LayoutOwner()

  init(spec: NativeSwiftAnimationSpec? = nil, allowsAnimation: Bool = true) {
    self.spec = spec
    self.allowsAnimation = allowsAnimation
  }

  /// Starts a frame at `timeSeconds` and lays the component out at `bounds`; returns what it shows.
  @discardableResult
  mutating func frame(
    at timeSeconds: TimeInterval, _ bounds: NativeSwiftComponentBounds
  ) -> NativeSwiftComponentBounds {
    animator.beginFrame(at: timeSeconds)
    return layOutAgain(bounds)
  }

  /// Lays the component out at `bounds` in the current frame.
  @discardableResult
  mutating func layOutAgain(_ bounds: NativeSwiftComponentBounds) -> NativeSwiftComponentBounds {
    animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: Self.componentID, bounds: bounds, isHidden: false, animationSpecID: nil,
        animationSpec: spec, allowsAnimation: allowsAnimation),
      placedBy: ObjectIdentifier(owner))
  }

  /// Starts a frame at `timeSeconds` that lays out a sibling but not this component, as a frame
  /// where it is gone or under a hidden ancestor.
  mutating func layOutOnlyAnotherComponent(at timeSeconds: TimeInterval) {
    animator.beginFrame(at: timeSeconds)
    _ = animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: Self.siblingID,
        bounds: NativeSwiftComponentBounds(x: 0, y: 0, width: 0, height: 0),
        isHidden: false, animationSpecID: nil, animationSpec: spec),
      placedBy: ObjectIdentifier(siblingOwner))
  }

  /// Shows `origin`, then lays out `target` at time 0, which starts the animation from `origin`.
  mutating func startAnimation(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds
  ) {
    frame(at: 0, origin)
    frame(at: 0, target)
  }
}

extension NativeSwiftAnimationSpec {
  /// The default spec with another motion duration or curve, or visibility duration.
  fileprivate static func motion(
    durationMillis: Float = NativeSwiftAnimationSpec.default.motionDuration,
    easing: NativeSwiftFloatEasingType? = nil,
    visibilityDurationMillis: Float = NativeSwiftAnimationSpec.default.visibilityDuration
  ) -> NativeSwiftAnimationSpec {
    NativeSwiftAnimationSpec(
      motionDuration: durationMillis,
      motionEasingType: easing.map { Int($0.rawValue) } ?? Self.default.motionEasingType,
      visibilityDuration: visibilityDurationMillis,
      visibilityEasingType: Self.default.visibilityEasingType,
      enterAnimation: Self.default.enterAnimation, exitAnimation: Self.default.exitAnimation)
  }
}
