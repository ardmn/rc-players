import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Components that are hidden, skipped by a frame, or placed by two views: which of them show as
/// laid out at once and which animate.
@Suite struct NativeSwiftComponentBoundsStateVisibilityTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock
  private static let componentID = AnimatingHost.componentID

  @Test func aContainerThatHidItselfIsShownAtOnce() {
    var host = AnimatingHost()
    host.change(from: Bounds.narrow, to: Bounds.wide)

    host.animatedViews.hide(host.view)

    #expect(host.animatedViews.isShownAtOnce(host.view))
  }

  /// A gone container is shown at once, so the children its own layout places land instead of
  /// animating invisibly and asking for frames.
  @Test func aContainerHiddenUnplacedIsShownAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    host.animatedViews.hide(host.view)

    #expect(host.animatedViews.isShownAtOnce(host.view))
  }

  /// A container that hides itself in its own layout (a collapsible row, an empty FitBox) shows
  /// again at its bounds at once.
  @Test func aComponentHiddenAfterItWasPlacedShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.hide(host.view)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// A component laid out hidden shows its next layout at once, as one returning from GONE
  /// (Component.java:1387-1405 at 2aaa8d5aa2cf), even when its host never hid it separately.
  @Test func aComponentLaidOutHiddenShowsItsNextLayoutAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    _ = host.animatedViews.layOut(Self.laidOutHidden(Bounds.narrow), in: host.view)

    let shown = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// A later layout pass of the same frame leaves unplaced, and so hides, a component an earlier
  /// pass placed: it shows again at its bounds at once.
  @Test func aComponentHiddenUnplacedByARepeatPassShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.hide(host.view)

    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  /// A component a frame skipped without hiding it (its container was not laid out again) animates
  /// its next change: only hiding makes it land, as AndroidX snaps only a component entering from
  /// GONE (ComponentAnimation.java:316-345 at 02ee036d85c7).
  @Test func aComponentAFrameSkippedAnimatesItsNextChange() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: 0)

    host.frame(at: 0, layingOut: Bounds.wide)
    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown.width > Bounds.narrow.width && shown.width < Bounds.wide.width)
    #expect(host.animatedViews.needsNextFrame)
  }

  @Test func aComponentNoLongerLaidOutStopsAskingForFrames() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    #expect(!host.animatedViews.needsNextFrame)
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
    #expect(views.animatedViews.needsNextFrame)
  }

  /// The tested component laid out hidden at `bounds` with the default spec.
  private static func laidOutHidden(
    _ bounds: NativeSwiftComponentBounds
  ) -> NativeSwiftLaidOutComponent {
    NativeSwiftLaidOutComponent(
      componentID: componentID, bounds: bounds, isHidden: true, animationSpecID: nil,
      animationSpec: nil)
  }
}
