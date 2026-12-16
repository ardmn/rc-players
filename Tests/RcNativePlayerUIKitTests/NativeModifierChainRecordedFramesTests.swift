import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore

/// Every chain check paints exactly the frame recorded for this platform.
@MainActor @Suite struct NativeModifierChainRecordedFramesTests {
  @Test(arguments: ChainCheck.onThisPlatform)
  func paintsItsRecordedFrame(_ check: ChainCheck) throws {
    let frame = try RGBAImage(ModifierChainPixels.frame(check))

    let difference = ChainRecordedFrames.difference(
      of: frame, from: try ChainRecordedFrames.recorded(check.name))

    #expect(
      difference == nil,
      "\(check.name): \(difference ?? ""); re-record with \(ChainRecordedFrames.reRecordCommand)")
  }

  private typealias Page = NativeModifierChainPixelComparisonTests.Page

  /// A 2×2 frame with a blue, a half-blue, a white and a transparent pixel.
  private static let frame = NativeModifierChainPixelComparisonTests.page(rows: [
    [Page.blue, Page.halfBlue], [Page.white, Page.transparent],
  ])

  @Test func theSameFrameHasNoDifference() {
    #expect(ChainRecordedFrames.difference(of: Self.frame, from: Self.frame) == nil)
  }

  /// One level in one channel of one pixel is a repaint: the match is exact.
  @Test func aFrameOneLevelOffInOneChannelDiffers() {
    var oneLevelOff = Self.frame
    let oneLevelRedder = [Page.halfBlue[0] + 1] + Page.halfBlue.dropFirst()
    oneLevelOff.setPixel(x: 1, y: 0, oneLevelRedder)

    let difference = ChainRecordedFrames.difference(of: oneLevelOff, from: Self.frame)

    #expect(difference == "1 of 4 pixels changed")
  }

  @Test func aFrameWithNoRecordingDiffers() {
    #expect(ChainRecordedFrames.difference(of: Self.frame, from: nil) == "no frame is recorded")
  }

  /// A frame of another size differs, even when its bytes are a prefix of the recorded ones.
  @Test func aFrameOfAnotherSizeDiffers() {
    let firstRow = NativeModifierChainPixelComparisonTests.page(rows: [[Page.blue, Page.halfBlue]])

    let difference = ChainRecordedFrames.difference(of: firstRow, from: Self.frame)

    #expect(difference == "the frame is 2×1, recorded 2×2")
  }

  /// The side of the external review's squares (round 2 of #106).
  private static let squareSide = 10
  /// Where the review puts its squares: two diagonal corners of a 50×50 page, or the other two.
  private static let squarePage = 50

  /// A listed check whose differing pixels moved to two other squares of the same size differs,
  /// although its count, outline and bounds stay the same (external review round 2 of #106).
  @Test func aDifferenceMovedToTwoOtherSquaresDiffers() {
    let far = Self.squarePage - Self.squareSide
    func page(squaresAt corners: [(x: Int, y: Int)]) -> RGBAImage {
      var page = RGBAImage(
        width: Self.squarePage, height: Self.squarePage,
        bytes: Array(
          repeating: ModifierChainDocument.Color.white.rgba,
          count: Self.squarePage * Self.squarePage
        ).flatMap { $0 })
      for corner in corners {
        for y in corner.y..<corner.y + Self.squareSide {
          for x in corner.x..<corner.x + Self.squareSide {
            page.setPixel(x: x, y: y, ModifierChainDocument.Color.blue.rgba)
          }
        }
      }
      return page
    }
    let recorded = page(squaresAt: [(0, 0), (far, far)])

    let difference = ChainRecordedFrames.difference(
      of: page(squaresAt: [(far, 0), (0, far)]), from: recorded)

    let movedPixels = 4 * Self.squareSide * Self.squareSide
    #expect(difference == "\(movedPixels) of \(Self.squarePage * Self.squarePage) pixels changed")
  }

  /// A cell's frame written by the recorder decodes to the bytes it was painted with, so a
  /// recording never differs from the frame it was recorded from.
  @Test func aWrittenFrameDecodesToTheBytesItWasPaintedWith() throws {
    let painted = try ModifierChainPixels.frame(ChainCheck(cell: .seed(0), rightToLeft: false))
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
    defer { try? FileManager.default.removeItem(at: url) }

    try ChainRecordedFrames.writePNG(painted, to: url)

    let decoded = try RGBAImage(ChainGoldenManifest.decodePNG(Data(contentsOf: url)))
    #expect(decoded.bytes == (try RGBAImage(painted)).bytes)
  }
}
