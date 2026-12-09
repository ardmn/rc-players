import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// Which frames count: a frame laid out twice, and frames a host starts without a layout pass.
@Suite struct NativeSwiftComponentBoundsStateFrameTests {
  private typealias Bounds = BoundsStateTestBounds
  private typealias Clock = BoundsStateTestClock

  @Test func layingTheChangeFrameOutAgainKeepsItsMotion() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.zeroWidth, to: WidthStep100Oracle.target)

    host.layOutAgain(bounds: WidthStep100Oracle.target)
    let nextFrame = host.frame(at: Clock.oracleStepSeconds, layingOut: WidthStep100Oracle.target)

    #expect(
      WidthStep100Oracle.matches(nextFrame.width, expected: WidthStep100Oracle.widthAfterOneStep))
    #expect(host.animatedViews.needsNextFrame)
  }

  /// A component's first layout shows at once (Component.java:776, `mFirstLayout`), and so does
  /// another pass of that frame, which lays the same first frame out again.
  @Test func aFirstLayoutLaidOutAgainInItsFrameShowsTheNewLayoutAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)

    let shown = host.layOutAgain(bounds: Bounds.wide)

    #expect(shown == Bounds.wide)
    #expect(!host.animatedViews.needsNextFrame)
  }

  @Test func aFrameLaidOutAgainTakesItsNewLayoutInsteadOfAddingToTheOld() {
    var host = AnimatingHost()
    host.startAnimation(from: Bounds.narrow, to: Bounds.wide)

    let shown = host.layOutAgain(bounds: Bounds.narrow)

    #expect(shown == Bounds.narrow)
    #expect(!host.animatedViews.needsNextFrame)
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
    #expect(host.animatedViews.needsNextFrame)
  }
}
