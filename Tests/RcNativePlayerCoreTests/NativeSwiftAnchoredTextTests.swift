import Foundation
import Testing

@testable import RcNativePlayerCore

/// `DrawTextAnchored`'s vertical pan against AndroidX `DrawTextAnchored.getVerticalOffset`, with
/// the corpus's block font at 96 points: ink from 76.8 above the baseline to 19.2 below it.
@Suite struct NativeSwiftAnchoredTextTests {
  private static let inkTop: Float = -76.8
  private static let inkBottom: Float = 19.2

  private static func baseline(panY: Float, flags: Int = 0) -> Float {
    NativeSwiftAnchoredText.baseline(
      anchorY: 170, panY: panY, inkTop: inkTop, inkBottom: inkBottom, flags: flags)
  }

  /// `clock_digital_calendar`'s day: `panY` 0 centres the ink on the anchor, 122 to 218.
  @Test func aZeroPanCentresTheInkOnTheAnchor() {
    let baseline = Self.baseline(panY: 0)
    #expect(abs(baseline + Self.inkTop - 122) < 1e-3)
    #expect(abs(baseline + Self.inkBottom - 218) < 1e-3)
  }

  /// -1 sets the ink's bottom on the anchor and 1 its top.
  @Test func theEndsOfThePanSetAnInkEdgeOnTheAnchor() {
    #expect(abs(Self.baseline(panY: -1) + Self.inkBottom - 170) < 1e-3)
    #expect(abs(Self.baseline(panY: 1) + Self.inkTop - 170) < 1e-3)
  }

  /// A NaN pan leaves the anchor as the baseline; `BASELINE_RELATIVE` moves the baseline by half
  /// the ink's height rather than to its top.
  @Test func noPanAndBaselineRelative() {
    #expect(Self.baseline(panY: .nan) == 170)
    #expect(
      Self.baseline(panY: 1, flags: NativeSwiftDrawTextAnchoredFlag.baselineRelative) == 170 + 48)
  }
}
