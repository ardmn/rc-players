import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Which frames count: a frame laid out twice, and frames a host starts without a layout pass.
@Suite struct NativeSwiftComponentBoundsStateFrameTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// Another pass of a motion's change frame keeps the motion on `width-step100`'s path: AndroidX
  /// lays a frame out once, so a repeat pass is the same layout.
  @Test func layingTheChangeFrameOutAgainKeepsItsMotion() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    host.layOutAgain(bounds: WidthStep100Oracle.target)
    let nextFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(
      WidthStep100Oracle.matches(nextFrame.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(host.animatedViews.anyViewAsksForFrames)
  }

  /// A component's first layout shows at once (Component.java:776, `mFirstLayout`), and so does
  /// another pass of that frame, which lays the same first frame out again.
  @Test func aFirstLayoutLaidOutAgainInItsFrameShowsTheNewLayoutAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)

    let shown = host.layOutAgain(bounds: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// Another pass of a frame that lays the old bounds out again shows them, with no motion: each
  /// frame counts as its last pass only (AndroidX lays a frame out once).
  @Test func aFrameLaidOutAgainTakesItsNewLayoutInsteadOfAddingToTheOld() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let shown = host.layOutAgain(bounds: Bounds.narrow)

    #expect(shown == Bounds.narrow)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A running motion keeps asking for frames across frames in which nothing was laid out: the host
  /// keeps installing frames while it moves (design 4.5, a frame without a full layout).
  @Test func aRunningMotionKeepsAskingAcrossFramesWithNoLayoutPass() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    for seconds in [Clock.oracleStepSeconds, 2 * Clock.oracleStepSeconds] {
      host.animatedViews.beginFrame(at: seconds)
    }

    #expect(host.animatedViews.asksForFrames(host.view))
  }

  /// A host may start several frames before one layout pass (two installs, or a failed one): only
  /// a frame a pass used counts, so the component is not taken for hidden.
  @Test func framesStartedWithoutALayoutPassDoNotLandARunningAnimation() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    host.animatedViews.beginFrame(at: Clock.oracleStepSeconds)
    let shown = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(WidthStep100Oracle.matches(shown.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(shown.height == WidthStep100Oracle.target.height)
    #expect(host.animatedViews.anyViewAsksForFrames)
  }
}
