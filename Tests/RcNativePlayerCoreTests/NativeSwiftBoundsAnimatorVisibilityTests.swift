import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Components that are hidden, not laid out, or placed by two views: they show as laid out at once
/// instead of animating.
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

  @Test func componentsSharingAnIDShowAsLaidOut() {
    var views = TwoViewsSharingAComponent()
    views.frameInBothViews(at: 0, layingOut: Bounds.narrow)

    let shown = views.frameInBothViews(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == [Bounds.wide, Bounds.wide])
    #expect(!views.animator.needsNextFrame)
  }

  /// A component whose id is shared is shown at once, so its children land with it rather than
  /// move inside a box that jumped.
  @Test func componentsSharingAnIDAreShownAtOnce() {
    var views = TwoViewsSharingAComponent()
    views.frameInBothViews(at: 0, layingOut: Bounds.narrow)

    views.frameInBothViews(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(views.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A second view placing the id mid-change leaves the first at its motion's start; one more frame
  /// shows both as laid out.
  @Test func anIDSharedMidChangeAsksForTheFrameThatShowsBothAsLaidOut() {
    var views = TwoViewsSharingAComponent()
    views.animator.beginFrame(at: 0)
    views.layOut(Bounds.narrow, inView: views.firstView)
    views.animator.beginFrame(at: Clock.oracleStepSeconds)
    views.layOut(Bounds.wide, inView: views.firstView)
    views.layOut(Bounds.wide, inView: views.secondView)
    let askedForAFrame = views.animator.needsNextFrame

    let shown = views.frameInBothViews(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(askedForAFrame)
    #expect(shown == [Bounds.wide, Bounds.wide])
    #expect(!views.animator.needsNextFrame)
  }

  /// A view that hid the id does not place it, so a new view placing it in the same frame keeps
  /// its motion: AndroidX keeps the motion on the component (Component.java:82).
  @Test func anIDHiddenByOneViewAndPlacedByAnotherKeepsItsMotion() {
    var views = TwoViewsSharingAComponent()
    views.animator.beginFrame(at: 0)
    views.layOut(Bounds.narrow, inView: views.firstView)
    views.animator.beginFrame(at: Clock.oracleStepSeconds)
    views.layOut(Bounds.wide, inView: views.firstView)
    views.animator.beginFrame(at: 2 * Clock.oracleStepSeconds)
    views.animator.hide(componentID: Self.componentID)

    let shown = views.layOut(Bounds.wide, inView: views.secondView)

    #expect(shown.width > Bounds.narrow.width && shown.width < Bounds.wide.width)
    #expect(views.animator.needsNextFrame)
  }
}
