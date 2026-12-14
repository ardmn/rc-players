import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// Seeded random modifier chains, painted by the platform's own player, against frames of
/// AndroidX's View player (`scripts/modifier-chain-androidx-goldens`).
@MainActor @Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  nonisolated static let documentsVariable = "RC_CHAIN_ANDROIDX_DOCUMENTS"
  nonisolated static let documentsDirectory = ProcessInfo.processInfo
    .environment[documentsVariable]
  /// When set, a failing cell's platform frame and report are written there as
  /// `<cell>[-rtl].png` and `.txt` (on a simulator, pass it as
  /// `TEST_RUNNER_RC_CHAIN_FAILED_FRAMES`).
  nonisolated static let failedFramesVariable = "RC_CHAIN_FAILED_FRAMES"

  @Test(arguments: ChainCell.onThisPlatform)
  func matchesAndroidX(_ cell: ChainCell) throws {
    try expectMatchesGolden(cell, rightToLeft: false, knownIssues: ChainKnownIssue.of(cell.name))
  }

  #if canImport(UIKit)
    /// AndroidX remote-core lays out without a direction (`BoxLayout.java:176-186` at
    /// eea249910d72 places START at 0 always), so a right-to-left host paints the same pixels.
    @Test(arguments: ChainCell.rightToLeftChecked)
    func rightToLeftMatchesAndroidX(_ cell: ChainCell) throws {
      try expectMatchesGolden(
        cell, rightToLeft: true, knownIssues: ChainKnownIssue.of(cell.rightToLeftName))
    }
  #endif

  @Test(.enabled(if: documentsDirectory != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let directory = URL(fileURLWithPath: try #require(Self.documentsDirectory))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in ChainCell.all {
      let document = cell.document
      try document.wireBytes.write(to: directory.appendingPathComponent("\(cell.name).rc"))
      try "\(document.width)×\(document.height)\n\(document.description)\n".write(
        to: directory.appendingPathComponent("\(cell.name).txt"), atomically: true,
        encoding: .utf8)
      if let rowCount = cell.goldenRowCount {
        try "\(cell.goldenRowOffset) \(rowCount)\n".write(
          to: directory.appendingPathComponent("\(cell.name).rows"), atomically: true,
          encoding: .utf8)
      }
    }
  }

  /// A second clip of the same rounded rect thins the shared antialiased edge in AndroidX's View
  /// player too (each clip is its own mask); the platform must thin it by as much. The golden
  /// comparison matches an edge pixel by a close neighbour, so only the covered area shows it.
  @Test func aSecondClipOfTheSameShapeThinsTheEdgeAsMuchAsInAndroidX() throws {
    let once = ChainCell.nestedClip(inner: .none)
    let twice = ChainCell.nestedClip(inner: .sameShape)
    let goldenChange =
      try ChainGoldenManifest.golden(twice.name).redlessCoverageOnWhite
      - ChainGoldenManifest.golden(once.name).redlessCoverageOnWhite

    let paintedChange =
      try RGBAImage(Self.frame(twice.document, rightToLeft: false)).redlessCoverageOnWhite
      - RGBAImage(Self.frame(once.document, rightToLeft: false)).redlessCoverageOnWhite

    withKnownIssue("nested masks thin a shared clip edge more than AndroidX, tracked separately") {
      #expect(
        abs(paintedChange - goldenChange) <= Self.clipCoverageTolerance,
        "painted change \(paintedChange), AndroidX \(goldenChange)")
    }
  }

  /// Pixels by which Core Graphics and Skia may round the coverage of one antialiased clip
  /// differently: a pixel per clip.
  private nonisolated static let clipCoverageTolerance = 2.0

  /// The image cells' bitmap literal decodes to the square their documents declare; a broken
  /// literal would otherwise become an empty bitmap.
  @Test func theImageBitmapIsASquareOfItsColour() throws {
    let bitmap = try RGBAImage(png: ChainNode.imagePNG)

    #expect(bitmap.width == ChainNode.imageSide && bitmap.height == ChainNode.imageSide)
    #expect(bitmap.pixel(x: 0, y: 0) == ChainNode.imageColor.rgba)
  }

  /// The generator draws what JDK 17 `new SplittableRandom(42).nextLong()` returns, so it is the
  /// reference SplitMix64 and not a near copy of it.
  @Test func theGeneratorDrawsTheJdkSplittableRandomSequence() {
    let jdkSeed: UInt64 = 42
    let jdkFirstThreeLongs: [UInt64] = [
      0xBDD7_3226_2FEB_6E95,  // lint-ok: R13 JDK 17 SplittableRandom output
      0x28EF_E333_B266_F103,  // lint-ok: R13 JDK 17 SplittableRandom output
      0x4752_6757_130F_9F52,  // lint-ok: R13 JDK 17 SplittableRandom output
    ]
    var random = SplitMix64(seed: jdkSeed)

    let drawn = jdkFirstThreeLongs.map { _ in random.next() }

    #expect(drawn == jdkFirstThreeLongs)
  }

  @Test func theComparatorPassesAGoldenAgainstItself() throws {
    let golden = try ChainGoldenManifest.golden(ChainCell.seed(0).name)

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: golden)

    #expect(mismatches.isEmpty)
  }

  /// The padded canvas golden with its 10×10 mark moved right by `shift`: the flat pixels the
  /// move uncovers and the ones it covers are both reported.
  @Test func theComparatorFailsAShiftedBlock() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let markColor = ChainCell.paddedCanvasMarkColor.rgba
    let underMark = ChainCell.paddedCanvasRectColor.rgba
    let shift = 3
    let markPixels = (0..<golden.height).flatMap { y in
      (0..<golden.width).filter { golden.pixel(x: $0, y: y) == markColor }.map { (x: $0, y: y) }
    }
    var shifted = golden
    for pixel in markPixels { shifted.setPixel(x: pixel.x, y: pixel.y, underMark) }
    for pixel in markPixels { shifted.setPixel(x: pixel.x + shift, y: pixel.y, markColor) }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: shifted)

    #expect(mismatches.contains { $0.expected == underMark && $0.actual == markColor })
    #expect(mismatches.contains { $0.expected == markColor && $0.actual == underMark })
    #expect(mismatches.allSatisfy { [$0.expected, $0.actual].contains(markColor) })
  }

  /// A frame holding the golden from `rowOffset` rows down matches it at that offset only.
  @Test func theComparatorReadsTheFrameFromTheRowOffset() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let rowOffset = 7
    let rowsAbove = [UInt8](repeating: 0, count: golden.width * 4 * rowOffset)
    let frame = RGBAImage(
      width: golden.width, height: golden.height + rowOffset, bytes: rowsAbove + golden.bytes)

    let atTheOffset = try ChainPixelComparison.mismatches(
      expected: golden, actual: frame, rowOffset: rowOffset)
    let fromTheTop = try ChainPixelComparison.mismatches(expected: golden, actual: frame)

    #expect(atTheOffset.isEmpty)
    #expect(!fromTheTop.isEmpty)
  }

  /// A frame too small for the golden is an error, not a row of transparent pixels.
  @Test func theComparatorRefusesAFrameSmallerThanTheGolden() throws {
    let golden = try ChainGoldenManifest.golden(ChainCell.seed(0).name)
    let shorter = RGBAImage(
      width: golden.width, height: golden.height - 1,
      bytes: Array(golden.bytes.dropLast(golden.width * 4)))

    #expect(throws: ChainPixelComparison.FrameCannotHoldTheGolden.self) {
      try ChainPixelComparison.mismatches(expected: golden, actual: shorter)
    }
  }

  /// AndroidX centres a 1 px border on the edge, so the golden shows its outer half as a blend
  /// just outside the box; a frame painting the page there instead fails at each of those pixels.
  @Test func theComparatorFailsARemovedOnePixelBorder() throws {
    let cell = ChainCell.seed(Self.seedWithAOnePixelRedBorder)
    let box = Self.borderedBoxSize
    let firstChild = try #require(
      cell.document.description.split(separator: "\n").dropFirst().first)
    let words = firstChild.drop { $0 == " " }.split(separator: " ", maxSplits: 2)
    try #require(words.count == 3 && words[0] == "box")
    try #require(
      words[2].hasPrefix("border(1, red).height(\(box.height))")
        && words[2].hasSuffix("width(\(box.width)).clipRect"))
    let golden = try ChainGoldenManifest.golden(cell.name)
    let page = ModifierChainDocument.Color.white.rgba
    let outsideRight = (0...box.height).map { (x: box.width, y: $0) }
    let outsideBottom = (0..<box.width).map { (x: $0, y: box.height) }
    let borderPixels = outsideRight + outsideBottom
    try #require(borderPixels.allSatisfy { golden.pixel(x: $0.x, y: $0.y) != page })
    var withoutBorder = golden
    for pixel in borderPixels { withoutBorder.setPixel(x: pixel.x, y: pixel.y, page) }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: withoutBorder)

    #expect(mismatches.count == borderPixels.count)
  }

  /// A seed whose first child box, at the page's top-left corner, has a 1 px red rectangular
  /// border and is drawn on the white page.
  private nonisolated static let seedWithAOnePixelRedBorder = 7
  /// That box's size, as its document writes it.
  private nonisolated static let borderedBoxSize = (width: 29, height: 67)

  /// A crisp line painted a pixel wider, a pixel narrower or a pixel to the side fails along its
  /// whole length: crisp edge pixels are compared exactly.
  @Test(arguments: [
    (golden: 4..<5, frame: 4..<6), (golden: 4..<6, frame: 4..<5), (golden: 4..<5, frame: 5..<6),
  ])
  func theComparatorFailsALineOnePixelOff(golden: Range<Int>, frame: Range<Int>) throws {
    let side = 9

    let mismatches = try ChainPixelComparison.mismatches(
      expected: Self.whitePage(side: side, blueColumns: golden),
      actual: Self.whitePage(side: side, blueColumns: frame))

    #expect(mismatches.count >= side)
  }

  /// A `side`×`side` white image, blue in `blueColumns`.
  private static func whitePage(side: Int, blueColumns: Range<Int> = 0..<0) -> RGBAImage {
    let (white, blue) = (
      ModifierChainDocument.Color.white.rgba, ModifierChainDocument.Color.blue.rgba
    )
    let row = (0..<side).flatMap { blueColumns.contains($0) ? blue : white }
    return RGBAImage(width: side, height: side, bytes: Array((0..<side).map { _ in row }.joined()))
  }

  /// One differing pixel inside a flat area is the antialiasing disagreement the comparator
  /// tolerates; two adjacent ones are not.
  @Test func theComparatorDropsALonePixelButNotTwoAdjacentOnes() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let canvas = ChainCell.paddedCanvasGeometry
    // The middle of the component-sized rect, which the canvas draws at its padding.
    let (x, y) = (Int(canvas.padding + canvas.width / 2), Int(canvas.padding + canvas.height / 2))
    let changed = golden.pixel(x: x, y: y).map { 255 - $0 }.dropLast() + [255]
    var onePixel = golden
    onePixel.setPixel(x: x, y: y, Array(changed))
    var twoPixels = onePixel
    twoPixels.setPixel(x: x + 1, y: y, Array(changed))

    #expect(
      try ChainPixelComparison.mismatches(expected: golden, actual: onePixel).isEmpty)
    #expect(try ChainPixelComparison.mismatches(expected: golden, actual: twoPixels).count == 2)
  }

  /// Compares `cell` with its golden. A cell with `knownIssues` must keep its fingerprint, so any
  /// repaint fails until remeasured.
  private func expectMatchesGolden(
    _ cell: ChainCell, rightToLeft: Bool, knownIssues: [ChainKnownIssue]
  ) throws {
    let comparison = try Self.compareWithGolden(cell, rightToLeft: rightToLeft)
    guard !knownIssues.isEmpty else { return try Self.recordIfDiffers(comparison) }

    let measured = try ChainMeasuredFingerprints.onThisPlatform.get()
    let pinned = try #require(
      measured.cells[comparison.name],
      """
      \(comparison.name) is a known issue with no fingerprint: record it with \
      \(Self.reRecordCommand)
      """)
    #expect(
      comparison.fingerprint == pinned,
      """
      \(comparison.name) was repainted: \(comparison.fingerprint) differ, pinned \(pinned); \
      re-record with \(Self.reRecordCommand) and update the known issues
      """)
    let causes = knownIssues.map(\.description).joined(separator: "; ")
    try withKnownIssue("\(comparison.name): \(causes), tracked separately") {
      try Self.recordIfDiffers(comparison)
    } matching: { issue in
      issue.comments.contains { $0.rawValue.contains(Self.differsFromAndroidX) }
    }
  }

  /// The words a pixel mismatch report carries, which a known issue must match.
  private nonisolated static let differsFromAndroidX = "differs from AndroidX"

  /// How to re-record this platform's fingerprints file in the source tree.
  private nonisolated static let reRecordCommand: String = {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/\(ChainMeasuredFingerprints.fixturePath)").path
    #if canImport(UIKit)
      return """
        `TEST_RUNNER_\(measuredFingerprintsVariable)=\(file)` on xcodebuild test \
        -only-testing:RcNativePlayerUIKitTests/NativeModifierChainGeneratorTests/\
        writeMeasuredFingerprints()
        """
    #else
      return """
        `RC_COMPOSE_PLAYER_NATIVE_ONLY=1 \(measuredFingerprintsVariable)=\(file) swift test \
        --filter writeMeasuredFingerprints`
        """
    #endif
  }()

  /// When set, `writeMeasuredFingerprints` writes there each differing cell's fingerprint on this
  /// platform, and its frame to `failedFramesVariable`, listed or not (on a simulator, pass it as
  /// `TEST_RUNNER_RC_CHAIN_MEASURED_FINGERPRINTS`).
  nonisolated static let measuredFingerprintsVariable = "RC_CHAIN_MEASURED_FINGERPRINTS"

  @Test(.enabled(if: ProcessInfo.processInfo.environment[measuredFingerprintsVariable] != nil))
  func writeMeasuredFingerprints() throws {
    let path = try #require(ProcessInfo.processInfo.environment[Self.measuredFingerprintsVariable])
    var directions = ChainCell.onThisPlatform.map { ($0, false) }
    #if canImport(UIKit)
      directions += ChainCell.rightToLeftChecked.map { ($0, true) }
    #endif
    var cells: [String: ChainMismatchFingerprint] = [:]
    for (cell, rightToLeft) in directions {
      let comparison = try Self.compareWithGolden(cell, rightToLeft: rightToLeft)
      guard let failure = comparison.failure else { continue }
      cells[comparison.name] = comparison.fingerprint
      try Self.writeFailure(failure.frame, report: failure.report, name: comparison.name)
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let measured = ChainMeasuredFingerprints(cells: cells)
    try encoder.encode(measured).write(to: URL(fileURLWithPath: path))
  }

  /// Every listed cell has a fingerprint and every fingerprint belongs to a listed cell.
  @Test func theFingerprintsCoverExactlyTheListedCells() throws {
    var names = ChainCell.onThisPlatform.map(\.name)
    #if canImport(UIKit)
      names += ChainCell.rightToLeftChecked.map(\.rightToLeftName)
    #endif
    let listed = Set(names.filter { !ChainKnownIssue.of($0).isEmpty })

    #expect(Set(try ChainMeasuredFingerprints.onThisPlatform.get().cells.keys) == listed)
  }

  /// The same number of mismatches one pixel to the right, or painted another wrong colour, is
  /// another fingerprint; the order the comparator reports them in is not.
  @Test func aFingerprintPinsPositionsAndColoursNotOnlyTheCount() {
    let (red, white, blue) = (
      ModifierChainDocument.Color.red.rgba, ModifierChainDocument.Color.white.rgba,
      ModifierChainDocument.Color.blue.rgba
    )
    let mismatches = [(3, 4), (4, 4), (3, 5)].map { x, y in
      ChainPixelComparison.Mismatch(x: x, y: y, expected: red, actual: white)
    }
    let movedRight = mismatches.map {
      ChainPixelComparison.Mismatch(x: $0.x + 1, y: $0.y, expected: red, actual: white)
    }
    let repaintedBlue = mismatches.map {
      ChainPixelComparison.Mismatch(x: $0.x, y: $0.y, expected: red, actual: blue)
    }

    #expect(ChainMismatchFingerprint(mismatches) == ChainMismatchFingerprint(mismatches.reversed()))
    #expect(ChainMismatchFingerprint(mismatches) != ChainMismatchFingerprint(movedRight))
    #expect(ChainMismatchFingerprint(mismatches) != ChainMismatchFingerprint(repaintedBlue))
  }

  /// A cell painted by this platform and compared with its golden.
  private struct GoldenComparison {
    /// The cell's name, `-rtl` when painted right to left.
    let name: String
    let fingerprint: ChainMismatchFingerprint
    /// The pixel report and the frame, when any pixel differs.
    let failure: (report: String, frame: CGImage)?
  }

  private static func compareWithGolden(_ cell: ChainCell, rightToLeft: Bool) throws
    -> GoldenComparison
  {
    let document = cell.document
    let manifest = try ChainGoldenManifest.shared.get()
    let entry = try #require(
      manifest.documents[cell.name], "no golden for \(cell.name): regenerate the goldens")
    let hash = ChainPixelComparison.hex(SHA256.hash(data: document.wireBytes))
    try #require(
      entry.sha256 == hash,
      "the golden for \(cell.name) is stale (the generator changed): regenerate the goldens")
    let golden = try ChainGoldenManifest.golden(cell.name)
    let frame = try Self.frame(document, rightToLeft: rightToLeft)
    let name = rightToLeft ? cell.rightToLeftName : cell.name

    let mismatches = try ChainPixelComparison.mismatches(
      expected: golden, actual: RGBAImage(frame), rowOffset: entry.rowOffset)

    let fingerprint = ChainMismatchFingerprint(mismatches)
    guard !mismatches.isEmpty else {
      return GoldenComparison(name: name, fingerprint: fingerprint, failure: nil)
    }
    let direction = rightToLeft ? " right to left" : ""
    let report = """
      \(cell.name)\(direction) \(Self.differsFromAndroidX) \(manifest.androidxRevision): \
      \(ChainPixelComparison.summary(mismatches, of: golden.width * golden.height))
      document \(document.width)×\(document.height):
      \(document.description)
      """
    return GoldenComparison(
      name: name, fingerprint: fingerprint, failure: (report, frame))
  }

  private static func recordIfDiffers(_ comparison: GoldenComparison) throws {
    guard let failure = comparison.failure else { return }
    Issue.record(Comment(rawValue: failure.report))
    try writeFailure(failure.frame, report: failure.report, name: comparison.name)
  }

  private static func writeFailure(_ frame: CGImage, report: String, name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment[failedFramesVariable] else { return }
    let base = URL(fileURLWithPath: directory)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    try report.write(
      to: base.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    let url = base.appendingPathComponent("\(name).png")
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, frame, nil)
    try #require(CGImageDestinationFinalize(destination))
  }

  private static func frame(_ document: ChainDocument, rightToLeft: Bool) throws -> CGImage {
    #if canImport(UIKit)
      try ModifierChainPixels.frame(
        document.wireBytes, width: document.width, height: document.height, rightToLeft: rightToLeft
      )
    #else
      try ModifierChainPixels.frame(
        document.wireBytes, width: document.width, height: document.height)
    #endif
  }
}
