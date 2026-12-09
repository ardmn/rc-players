import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Components that are hidden, skipped by a frame, or placed by two views: which of them show as
/// laid out at once and which animate.
@Suite struct NativeSwiftComponentBoundsStateVisibilityTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock
  private static let componentID = AnimatingHost.componentID
  /// A motion long enough that every frame of `framesInsideTheLongMotion` is mid-motion.
  private static let longMotionMillis: Float = 1_000
  /// Several oracle steps, all well inside `longMotionMillis`.
  private static let framesInsideTheLongMotion = (1...5).map { step in
    TimeInterval(step) * Clock.oracleStepSeconds
  }

  /// A child placed by a container that hid itself in its own layout lands, as under an ancestor
  /// returning from GONE (design 4.4; Component.java:1387-1405@2aaa8d5aa2cf).
  @Test func theChildOfAContainerThatHidItselfShowsItsNewLayoutAtOnce() {
    var host = AnimatingHost()
    let child = AnimatedTestView()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutChild(child, at: Bounds.narrow)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)
    host.layOutChild(child, at: Bounds.narrow)

    host.animatedViews.hide(host.view)
    let childShown = host.layOutChild(child, at: Bounds.wide)

    #expect(childShown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A child of a gone container its parent did not place lands instead of animating invisibly
  /// (design 4.4; Component.java:1387-1405@2aaa8d5aa2cf).
  @Test func theChildOfAContainerHiddenUnplacedShowsItsNewLayoutAtOnce() {
    var host = AnimatingHost()
    let child = AnimatedTestView()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutChild(child, at: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: Clock.oracleStepSeconds)

    host.animatedViews.hide(host.view)
    let childShown = host.layOutChild(child, at: Bounds.wide)

    #expect(childShown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A component hidden in a frame of its own shows its next layout at once: "Entering from GONE:
  /// snap" (ComponentAnimation.java:339-345@02ee036d85c7).
  @Test func aComponentHiddenAfterItWasPlacedShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.hideInANewFrame(at: Clock.oracleStepSeconds)

    let shown = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A component laid out hidden shows its next layout at once: "Entering from GONE: snap"
  /// (ComponentAnimation.java:339-345@02ee036d85c7).
  @Test func aComponentLaidOutHiddenShowsItsNextLayoutAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    _ = host.animatedViews.layOut(Self.laidOutHidden(Bounds.narrow), in: host.view)

    let shown = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A component hidden by a later pass of its frame shows its next layout at once: "Entering from
  /// GONE: snap" (ComponentAnimation.java:339-345@02ee036d85c7).
  @Test func aComponentHiddenByARepeatPassOfItsFrameShowsAgainAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.narrow)
    host.animatedViews.hide(host.view)

    let shown = host.frame(at: 2 * Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A component a frame skipped without hiding it animates its next change: AndroidX snaps only one
  /// entering from GONE (ComponentAnimation.java:316-345@02ee036d85c7).
  @Test func aComponentAFrameSkippedAnimatesItsNextChange() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutOnlyAnotherComponent(at: 0)

    host.frame(at: 0, layingOut: Bounds.wide)
    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wide)

    #expect(shown.width > Bounds.narrow.width && shown.width < Bounds.wide.width)
    #expect(host.animatedViews.anyViewAsksForFrames)
  }

  /// Mid-motion, a component no container lays out any more stops asking for frames while one
  /// still laid out keeps asking (design 4.5: only laid-out components animate, as in AndroidX).
  @Test func aComponentNoLongerLaidOutStopsAskingForFramesWhileOneLaidOutKeepsAsking() {
    var host = AnimatingHost(spec: .motion(durationMillis: Self.longMotionMillis))
    host.frame(at: 0, layingOut: Bounds.narrow)
    host.layOutSibling(at: Bounds.wide)
    host.frame(at: 0, layingOut: Bounds.wide)
    host.layOutSibling(at: Bounds.narrow)

    for seconds in Self.framesInsideTheLongMotion {
      host.layOutOnlyAnotherComponent(at: seconds, siblingBounds: Bounds.narrow)
    }

    #expect(!host.animatedViews.asksForFrames(host.view))
    #expect(host.animatedViews.asksForFrames(host.siblingView))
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
    #expect(views.animatedViews.anyViewAsksForFrames)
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
