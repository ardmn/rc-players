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

    host.animator.hideInCurrentFrame(componentID: Self.componentID)

    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A gone container is shown at once, so the children its own layout places land instead of
  /// animating invisibly and asking for frames.
  @Test func aContainerHiddenUnplacedIsShownAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    host.animator.hideUnplaced(componentID: Self.componentID)

    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A container that hides itself in its own layout (a collapsible row, an empty FitBox) shows
  /// again at its bounds at once.
  @Test func aComponentHiddenAfterItWasPlacedShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animator.hideInCurrentFrame(componentID: Self.componentID)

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
    host.animator.hideUnplaced(componentID: Self.componentID)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  /// A frame without the component means it was gone or hidden; its visibility change shows on its
  /// own frame, so its bounds land with it.
  @Test func aComponentShownAfterAFrameWithoutItLandsAtItsNewBoundsAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: 0)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animator.needsNextFrame)
  }

  @Test func aComponentNoLongerLaidOutStopsAskingForFrames() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    #expect(!host.animator.needsNextFrame)
  }

  /// Each view keeps its own animation, so two views placing one component id animate apart: a
  /// change in one is not dropped because the other also shows it.
  @Test func twoViewsPlacingOneComponentIDEachAnimate() {
    var views = TwoViewsSharingAComponent()
    views.frameInBothViews(at: 0, layingOut: Bounds.narrow)
    views.frameInBothViews(at: 0, layingOut: Bounds.wide)

    let shown = views.frameInBothViews(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown[0] == shown[1])
    #expect(shown[0].width > Bounds.narrow.width && shown[0].width < Bounds.wide.width)
    #expect(views.animator.needsNextFrame)
  }
}
