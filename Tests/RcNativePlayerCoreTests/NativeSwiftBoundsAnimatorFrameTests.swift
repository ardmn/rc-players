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

  /// A component the last frame did not lay out is forgotten, also when that frame stopped
  /// tracking an id two views share.
  @Test func aComponentTheLastFrameDidNotLayOutIsForgottenAfterASharedIDIsDropped() {
    var views = TwoViewsSharingAComponent()
    views.animator.beginFrame(at: 0)
    views.layOut(Bounds.narrow, inView: views.firstView)
    views.layOutSibling()
    views.frameInBothViews(at: Clock.oracleStepSeconds, layingOut: Bounds.narrow)

    views.animator.beginFrame(at: Clock.oracleStepSeconds * 2)

    #expect(views.animator.trackedComponentCount == 0)
  }
}
