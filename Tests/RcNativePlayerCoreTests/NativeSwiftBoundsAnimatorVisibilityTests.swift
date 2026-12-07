import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Components that are hidden or not laid out: hidden ones show as laid out at once instead of
/// animating.
@Suite struct NativeSwiftBoundsAnimatorVisibilityTests {
  private typealias Bounds = AnimatorTestBounds
  private typealias Clock = AnimatorTestClock
  private static let componentID = AnimatingHost.componentID

  @Test func aContainerThatHidItselfIsShownAtOnce() {
    var host = AnimatingHost()
    host.change(from: Bounds.narrow, to: Bounds.wide)

    host.animator.hide(componentID: Self.componentID)

    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A gone container is shown at once, so the children its own layout places land instead of
  /// animating invisibly and asking for frames.
  @Test func aContainerHiddenUnplacedIsShownAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    host.animator.hide(componentID: Self.componentID)

    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A container that hides itself in its own layout (a collapsible row, an empty FitBox) shows
  /// again at its bounds at once.
  @Test func aComponentHiddenAfterItWasPlacedShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animator.hide(componentID: Self.componentID)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A later layout pass of the same frame leaves unplaced, and so hides, a component an earlier
  /// pass placed: it shows again at its bounds at once.
  @Test func aComponentHiddenUnplacedByARepeatPassShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animator.hide(componentID: Self.componentID)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A gone component is hidden on every frame without being laid out: hiding it ends its motion,
  /// so the host stops asking for frames.
  @Test func aComponentHiddenMidAnimationStopsAskingForFramesAtOnce() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    host.animator.beginFrame(at: Clock.oracleStepSeconds)
    host.animator.hide(componentID: Self.componentID)
    host.animator.beginFrame(at: 2 * Clock.oracleStepSeconds)
    host.animator.hide(componentID: Self.componentID)

    #expect(!host.animator.needsNextFrame)
  }

  /// AndroidX repaints while any component's motion runs, laid out on that frame or not
  /// (CoreDocument.java:2468-2470); it stops once the motion's time is over.
  @Test func aComponentNoLongerLaidOutAsksForFramesUntilItsMotionEnds() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)
    host.layOutOnlyAnotherComponent(at: 2 * Clock.oracleStepSeconds)
    let asksMidMotion = host.animator.needsNextFrame
    host.layOutOnlyAnotherComponent(at: Clock.motionEndSeconds)

    #expect(asksMidMotion)
    #expect(!host.animator.needsNextFrame)
  }
}
