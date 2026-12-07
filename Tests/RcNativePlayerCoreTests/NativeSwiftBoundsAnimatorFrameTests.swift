import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Which frames count: a frame laid out twice, and frames a host starts without a layout pass.
@Suite struct NativeSwiftBoundsAnimatorFrameTests {
  private typealias Bounds = AnimatorTestBounds
  private typealias Clock = AnimatorTestClock

  @Test func layingTheChangeFrameOutAgainKeepsItsMotion() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    host.layOutAgain(bounds: WidthStep100Oracle.target)
    let nextFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(
      WidthStep100Oracle.matches(nextFrame.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(host.animator.needsNextFrame)
  }

  @Test func aFrameLaidOutAgainTakesItsNewLayoutInsteadOfAddingToTheOld() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let shown = host.layOutAgain(bounds: Bounds.narrow)

    #expect(shown == Bounds.narrow)
    #expect(!host.animator.needsNextFrame)
  }

  /// A component's first frame shows it where it is laid out, also when a second pass of that
  /// frame lays it out elsewhere: AndroidX does not animate a first layout (Component.java:1099).
  @Test func aFirstLayoutLaidOutAgainElsewhereShowsItAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)

    let shown = host.layOutAgain(bounds: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A host may start several frames before one layout pass (two installs, or a failed one): only
  /// a frame a pass used counts, so the component is not taken for hidden.
  @Test func framesStartedWithoutALayoutPassDoNotLandARunningAnimation() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    host.animator.beginFrame(at: Clock.oracleStepSeconds)
    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(WidthStep100Oracle.matches(shown.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(shown.height == WidthStep100Oracle.target.height)
    #expect(host.animator.needsNextFrame)
  }

  /// AndroidX sees only a frame's last layout, so a pass that returns to the running target keeps
  /// the motion and its start time (AnimateMeasure.java:627-650).
  @Test func aSecondPassBackOntoTheRunningTargetKeepsTheMotionsEnd() {
    var host = AnimatingHost()
    host.change(from: Bounds.narrow, to: Bounds.wider)
    host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)
    host.layOutAgain(bounds: Bounds.wider)

    let shown = host.frame(
      at: Clock.oracleStepSeconds + Clock.motionEndSeconds, layingOut: Bounds.wider)

    #expect(shown == Bounds.wider)
    #expect(!host.animator.needsNextFrame)
  }

  /// A pass that hid the component and a later pass of the same frame that shows it are one
  /// visible-to-visible change, which AndroidX animates (Component.java:776-819).
  @Test func aComponentHiddenThenLaidOutAgainInOneFrameAnimates() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animator.beginFrame(at: Clock.oracleStepSeconds)
    host.animator.hide(componentID: AnimatingHost.componentID)

    let shown = host.layOutAgain(bounds: Bounds.wide)

    #expect(shown == Bounds.narrow)
    #expect(host.animator.needsNextFrame)
  }

  /// A host re-lays out only the containers that changed, so a frame may skip a component that is
  /// still shown; AndroidX keeps its bounds on the component (Component.java:776-833).
  @Test func aComponentAFrameDidNotLayOutAnimatesItsNextChange() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    let shown = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.narrow)
    #expect(host.animator.needsNextFrame)
  }
}
