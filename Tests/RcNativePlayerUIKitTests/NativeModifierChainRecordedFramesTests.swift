import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore

/// Every chain cell paints exactly the frame recorded for this platform.
@MainActor @Suite struct NativeModifierChainRecordedFramesTests {
  @Test(arguments: ChainCell.onThisPlatform)
  func paintsItsRecordedFrame(_ cell: ChainCell) throws {
    let frame = try RGBAImage(ModifierChainPixels.frame(cell.document))

    let difference = ChainRecordedFrames.difference(
      of: frame, from: try ChainRecordedFrames.recorded(cell.name))

    #expect(
      difference == nil,
      "\(cell.name): \(difference ?? ""); re-record with \(ChainRecordedFrames.reRecordCommand)")
  }

  /// A 2×2 frame with a blue, a half-blue, a white and a transparent pixel.
  private static let frame = RGBAImage(
    width: 2, height: 2,
    bytes: [0, 0, 255, 255, 128, 128, 255, 255, 255, 255, 255, 255, 0, 0, 0, 0])

  @Test func theSameFrameHasNoDifference() {
    #expect(ChainRecordedFrames.difference(of: Self.frame, from: Self.frame) == nil)
  }

  /// One level in one channel of one pixel is a repaint: the match is exact.
  @Test func aFrameOneLevelOffInOneChannelDiffers() {
    var oneLevelOff = Self.frame
    oneLevelOff.setPixel(x: 1, y: 0, [129, 128, 255, 255])

    let difference = ChainRecordedFrames.difference(of: oneLevelOff, from: Self.frame)

    #expect(difference == "1 of 4 pixels changed")
  }

  @Test func aFrameWithNoRecordingDiffers() {
    #expect(ChainRecordedFrames.difference(of: Self.frame, from: nil) == "no frame is recorded")
  }

  /// A frame of another size differs, even when its bytes are a prefix of the recorded ones.
  @Test func aFrameOfAnotherSizeDiffers() {
    let firstRow = RGBAImage(width: 2, height: 1, bytes: Array(Self.frame.bytes.prefix(8)))

    let difference = ChainRecordedFrames.difference(of: firstRow, from: Self.frame)

    #expect(difference == "the frame is 2×1, recorded 2×2")
  }

  /// A cell's frame written by the recorder decodes to the bytes it was painted with, so a
  /// recording never differs from the frame it was recorded from.
  @Test func aWrittenFrameDecodesToTheBytesItWasPaintedWith() throws {
    let painted = try ModifierChainPixels.frame(ChainCell.seed(0).document)
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
    defer { try? FileManager.default.removeItem(at: url) }

    try ChainRecordedFrames.writePNG(painted, to: url)

    let decoded = try RGBAImage(ChainGoldenManifest.decodePNG(Data(contentsOf: url)))
    #expect(decoded.bytes == (try RGBAImage(painted)).bytes)
  }
}
