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

  /// The recorded frames are exactly this platform's checks: none is missing and none is left
  /// from a removed check.
  @Test func theRecordedFramesAreExactlyThePlatformsChecks() throws {
    let names = try ChainGoldenNames.shared.get()
    let directory = try NativeTestFixtures.url(
      "\(names.framesDirectory)/\(ChainRecordedFrames.platform)")

    let recorded = try FileManager.default.contentsOfDirectory(atPath: directory.path)
      .filter { $0.hasSuffix(names.pngSuffix) }.map { String($0.dropLast(names.pngSuffix.count)) }

    #expect(Set(recorded) == Set(ChainCheck.onThisPlatform.map(\.name)))
  }

  /// `record_frames.py` runs the recorder by the suite name in the shared names file, so a renamed
  /// suite fails here instead of recording nothing.
  @Test func theRecorderIsTheSuiteTheScriptRuns() throws {
    let names = try ChainGoldenNames.shared.get()

    #expect(String(describing: ChainFrameRecorder.self) == names.recordSuite)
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

  /// The side of each square of `aDifferenceMovedToTwoOtherSquaresDiffers`.
  private static let squareSide = 10
  /// The side of the page the squares sit in, two corners at a time.
  private static let squarePageSide = 50

  /// A difference that moved from two diagonal squares to the two other corners differs, although
  /// its count, outline and bounds stay the same.
  @Test func aDifferenceMovedToTwoOtherSquaresDiffers() {
    let far = Self.squarePageSide - Self.squareSide
    func page(squaresAt corners: [(x: Int, y: Int)]) -> RGBAImage {
      let side = 0..<Self.squareSide
      func isInASquare(x: Int, y: Int) -> Bool {
        corners.contains { side.contains(x - $0.x) && side.contains(y - $0.y) }
      }
      let rows = (0..<Self.squarePageSide).map { y in
        (0..<Self.squarePageSide).map { x in isInASquare(x: x, y: y) ? Page.blue : Page.white }
      }
      return NativeModifierChainPixelComparisonTests.page(rows: rows)
    }
    let recorded = page(squaresAt: [(0, 0), (far, far)])

    let difference = ChainRecordedFrames.difference(
      of: page(squaresAt: [(far, 0), (0, far)]), from: recorded)

    // Each of the four corners changes colour: two squares left, two arrived.
    let changedCorners = 4
    let changed = changedCorners * Self.squareSide * Self.squareSide
    #expect(
      difference == "\(changed) of \(Self.squarePageSide * Self.squarePageSide) pixels changed")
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
