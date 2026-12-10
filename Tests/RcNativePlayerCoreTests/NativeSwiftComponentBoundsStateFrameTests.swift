import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Which frames count: a frame laid out twice, and frames a host starts without a layout pass.
@Suite struct NativeSwiftComponentBoundsStateFrameTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  /// A mid-motion frame laid out at another target, then again at the motion's target, keeps
  /// `width-step100`'s path: the frame counts as its last pass (AndroidX lays a frame out once).
  @Test func aFrameLaidOutAgainAtTheMotionsTargetKeepsItsPath() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)
    host.frame(at: Clock.oracleStepSeconds, layingOut: Bounds.wider)

    let laidOutAgain = host.layOutAgain(bounds: WidthStep100Oracle.target)
    let nextFrame = host.frame(
      at: 2 * Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(
      WidthStep100Oracle.matches(laidOutAgain.width, expected: WidthStep100Oracle.widthAfterOneStep)
    )
    #expect(
      WidthStep100Oracle.matches(nextFrame.width, expected: WidthStep100Oracle.widthAfterTwoSteps))
    #expect(host.animatedViews.anyViewAsksForFrames)
  }

  /// A component's first layout shows at once (Component.java:776@eea249910d72), and so does
  /// another pass of that frame, which lays the same first frame out again.
  @Test func aFirstLayoutLaidOutAgainInItsFrameShowsTheNewLayoutAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)

    let shown = host.layOutAgain(bounds: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.anyViewAsksForFrames)
  }

  /// A running motion keeps asking for frames across frames in which nothing was laid out: the host
  /// keeps installing frames while it moves (a frame without a full layout).
  @Test func aRunningMotionKeepsAskingAcrossFramesWithNoLayoutPass() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    for seconds in [Clock.oracleStepSeconds, 2 * Clock.oracleStepSeconds] {
      host.animatedViews.beginFrame(at: seconds)
    }

    #expect(host.animatedViews.asksForFrames(host.view))
  }
}
