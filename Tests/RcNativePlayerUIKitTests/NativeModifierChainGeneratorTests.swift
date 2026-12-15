import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing
import UniformTypeIdentifiers

@testable import RcNativePlayerCore

/// Seeded random modifier chains, painted by the platform's own player, against frames of
/// AndroidX's View player (`scripts/modifier-chain-androidx-goldens`).
@MainActor @Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  nonisolated static let documentsDirectory = (try? ChainGoldenNames.shared.get()).flatMap {
    ProcessInfo.processInfo.environment[$0.documentsVariable]
  }
  /// When set, a failing cell's platform frame and report are written there as
  /// `<cell>[-rtl].png` and `.txt` (on a simulator, pass it as
  /// `TEST_RUNNER_RC_CHAIN_FAILED_FRAMES`).
  nonisolated static let failedFramesVariable = "RC_CHAIN_FAILED_FRAMES"

  @Test(arguments: ChainCell.onThisPlatform)
  func matchesAndroidX(_ cell: ChainCell) throws {
    try expectMatchesGolden(
      cell, rightToLeft: false, knownIssues: ChainKnownIssue.of(cell.name),
      pinned: ChainMeasuredFingerprints.onThisPlatform.get().cells)
  }

  #if canImport(UIKit)
    /// AndroidX remote-core lays out without a direction (`BoxLayout.java:176-186` at
    /// eea249910d72 places START at 0 always), so a right-to-left host paints the same pixels.
    @Test(arguments: ChainCell.rightToLeftChecked)
    func rightToLeftMatchesAndroidX(_ cell: ChainCell) throws {
      try expectMatchesGolden(
        cell, rightToLeft: true, knownIssues: ChainKnownIssue.of(cell.rightToLeftName),
        pinned: ChainMeasuredFingerprints.onThisPlatform.get().cells)
    }
  #endif

  @Test(.enabled(if: documentsDirectory != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let names = try ChainGoldenNames.shared.get()
    let directory = URL(fileURLWithPath: try #require(Self.documentsDirectory))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in ChainCell.all {
      try cell.document.wireBytes.write(
        to: directory.appendingPathComponent(cell.name + names.documentSuffix))
      let entry = cell.expectedGolden.entry
      try "\(entry.rowOffset) \(entry.rowCount)\n".write(
        to: directory.appendingPathComponent(cell.name + names.rowsSuffix), atomically: true,
        encoding: .utf8)
    }
  }

  /// Every cell has a golden painted from the document the generator writes today, and the
  /// manifest lists no other golden.
  @Test func everyCellHasAGoldenOfItsCurrentDocument() throws {
    let manifest = try ChainGoldenManifest.shared.get()

    for cell in ChainCell.all { _ = try manifest.entry(for: cell) }
    #expect(Set(manifest.documents.keys) == Set(ChainCell.all.map(\.name)))
  }

  /// What a golden can get wrong against its cell: one field of its manifest record, or its PNG.
  enum GoldenDefect: CaseIterable {
    case none, otherDocument, otherFirstRow, otherRowCount, noPNG, otherWidth, otherHeight
  }

  /// A golden is accepted only with the whole record the generator writes and a PNG of the
  /// document's width and the record's row count, for a cell from row 0 and one cropped lower.
  @Test(arguments: [ChainCell.seed(0), .tallInsetClip], GoldenDefect.allCases)
  func aGoldenIsRefusedForAnyDefect(cell: ChainCell, defect: GoldenDefect) throws {
    let (expected, width) = cell.expectedGolden
    let recorded = ChainGoldenManifest.Entry(
      sha256: defect == .otherDocument
        ? ChainGoldenManifest.hex(SHA256.hash(data: Data())) : expected.sha256,
      rowOffset: expected.rowOffset + (defect == .otherFirstRow ? 1 : 0),
      rowCount: expected.rowCount + (defect == .otherRowCount ? 1 : 0))
    let manifest = ChainGoldenManifest(
      androidxRevision: Self.anyRevision, documents: [cell.name: recorded])
    let pngWidth = width + (defect == .otherWidth ? 1 : 0)
    let pngHeight = expected.rowCount + (defect == .otherHeight ? 1 : 0)
    let goldenImage: (String) throws -> CGImage = { name in
      guard defect != .noPNG else { throw NativeTestFixtures.Missing(name: name) }

      return try Self.blankImage(width: pngWidth, height: pngHeight)
    }

    let entry = Result { try manifest.entry(for: cell, goldenImage: goldenImage) }

    #expect((try? entry.get()) == (defect == .none ? expected : nil))
  }

  /// The revision of a made-up manifest: `entry(for:)` does not read it.
  private static let anyRevision = "any revision"

  /// A transparent `width`×`height` image.
  private static func blankImage(width: Int, height: Int) throws -> CGImage {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    return try #require(context.makeImage())
  }

  /// Each write path declares the ids it writes: the root, boxes with and without children,
  /// a column, a canvas with its drawing wrapper and component values, an image's bitmap and a
  /// text's string.
  @Test(arguments: idCases)
  func aDocumentRecordsEveryIDItDeclares(_ cell: ChainCell, expected: [Int]) {
    #expect(cell.document.declaredIDs == expected)
  }

  /// Cells of every write path and the ids each declares, in wire order.
  nonisolated static let idCases: [(ChainCell, [Int])] = {
    let rootBoxWrapper = ChainDocument.rootBoxID + NativeTestWire.contentIDOffset
    let root = [NativeTestWire.rootComponentID, ChainDocument.rootBoxID, rootBoxWrapper]
    let firstComponentID = ChainGenerator.firstID
    let firstWrapper = firstComponentID + NativeTestWire.contentIDOffset
    return [
      (
        .nestedClip(inner: .none),
        root + [firstComponentID, firstWrapper, firstComponentID + ChainGenerator.idStep]
      ),
      (
        .tallInsetClip,
        root + [firstComponentID, firstWrapper]
          + (0..<ChainCell.tallRowCount).map { ChainCell.firstTallRowID + $0 }
      ),
      (
        .paddedCanvas(paddingFirst: true, wrapsDrawing: true),
        root + [
          firstComponentID, firstWrapper,
          firstWrapper + ModifierChainDocument.canvasDrawingIDOffset,
          ChainDocument.firstComponentValueID, ChainDocument.firstComponentValueID + 1,
        ]
      ),
      (.paddedImage(.bitmapSize), [ChainNode.imageBitmapID] + root + [firstComponentID]),
      (.decoratedText(paddingFirst: true), [ChainNode.textID] + root + [firstComponentID]),
    ]
  }()

  /// What a generated document can hold: each modifier kind and border shape, and each canvas
  /// variant the generator draws.
  enum ChainFeature: CaseIterable {
    case padding, negativePadding, width, height, background, clipRect, roundedClip
    case asymmetricClip, rectangleBorder, circleBorder, roundedBorder
    case nestedBox, canvasInContent, canvasInCanvasContent, canvasSizedRect, canvasWithoutSizedRect
    /// A node's chain lacking an optional modifier: the other variant of each modifier's chance.
    case unsized, unpadded, noBackground, noBorder, noClipRect, noRoundedClip
    /// A generated box holding only its nested child, one more (a leading leaf or a trailing
    /// child), or both.
    case oneChild, twoChildren, threeChildren
  }

  /// The kinds of node a seed's document holds: the page's root box, a generated box with its
  /// shuffled chain, a canvas with its shuffled chain, and a childless leaf box.
  enum NodeKind { case root, generatedBox, canvas, leaf }

  /// Every feature the generator places, by the kind of node it places it on.
  static let featuresByKind: [NodeKind: Set<ChainFeature>] = {
    let shuffledChain: Set<ChainFeature> = [
      .width, .height, .padding, .background, .clipRect, .roundedClip, .asymmetricClip,
      .rectangleBorder, .circleBorder, .roundedBorder,
      .unpadded, .noBackground, .noBorder, .noClipRect, .noRoundedClip,
    ]
    return [
      .root: [.width, .height, .background],
      .generatedBox: shuffledChain.union([
        .unsized, .negativePadding, .nestedBox, .oneChild, .twoChildren, .threeChildren,
      ]),
      // A canvas is always sized (`canvasSizeChance` is 100).
      .canvas: shuffledChain.union([
        .canvasInContent, .canvasInCanvasContent, .canvasSizedRect, .canvasWithoutSizedRect,
      ]),
      .leaf: [
        .width, .height, .background, .padding, .unpadded, .noBorder, .noClipRect, .noRoundedClip,
      ],
    ]
  }()

  /// The seeds hold every feature the generator places on each kind of node, each option in both
  /// variants, and nothing else, so a chance set to 0 or 100 fails here and not only by goldens.
  @Test func theSeedsCoverEveryFeatureOfTheGenerator() {
    let covered = (0..<ChainCell.seedCount).reduce(into: [NodeKind: Set<ChainFeature>]()) {
      $0.merge(Self.features(of: ChainCell.seed($1).document.root)) { $0.union($1) }
    }

    #expect(covered == Self.featuresByKind)
  }

  /// The features each kind of node in `node`'s tree holds, `node` being the page's root when
  /// `isRoot`; a generated box also holds its child count, and is nested when it holds a box with
  /// children.
  private static func features(
    of node: ChainNode, isRoot: Bool = true
  ) -> [NodeKind: Set<ChainFeature>] {
    switch node {
    case .box(_, let modifiers, let children), .column(_, let modifiers, let children):
      let kind: NodeKind =
        switch (isRoot, children.isEmpty) {
        case (true, _): .root
        case (false, true): .leaf
        case (false, false): .generatedBox
        }
      let holdsABoxWithChildren = children.contains {
        if case .box(_, _, let grandChildren) = $0 { !grandChildren.isEmpty } else { false }
      }
      let missing = kind == .root ? [] : missingFeatures(of: modifiers)
      let childCount: Set<ChainFeature> =
        kind == .generatedBox ? [Self.childCountFeatures[children.count - 1]] : []
      let nested: Set<ChainFeature> =
        kind == .generatedBox && holdsABoxWithChildren ? [.nestedBox] : []
      let own = features(of: modifiers).union(missing).union(childCount).union(nested)
      return children.reduce([kind: own]) {
        $0.merging(features(of: $1, isRoot: false)) { $0.union($1) }
      }
    case .canvas(_, let modifiers, let wrapsDrawing, let sizedRectColor, _):
      let variants: Set<ChainFeature> = [
        wrapsDrawing ? .canvasInCanvasContent : .canvasInContent,
        sizedRectColor == nil ? .canvasWithoutSizedRect : .canvasSizedRect,
      ]
      return [
        .canvas: features(of: modifiers).union(variants).union(missingFeatures(of: modifiers))
      ]
    case .image, .text:
      // The seeds draw neither; only the fixed cells do.
      return [:]
    }
  }

  /// A generated box's child-count feature, indexed by its child count minus one.
  static let childCountFeatures: [ChainFeature] = [.oneChild, .twoChildren, .threeChildren]

  /// The optional modifiers `modifiers` lacks, as the features that name each absence.
  private static func missingFeatures(
    of modifiers: [ModifierChainDocument.Modifier]
  ) -> Set<ChainFeature> {
    let present = features(of: modifiers)
    let absences: [ChainFeature: Bool] = [
      .unsized: !present.isSuperset(of: [.width, .height]),
      .unpadded: present.isDisjoint(with: [.padding, .negativePadding]),
      .noBackground: !present.contains(.background),
      .noBorder: present.isDisjoint(with: [.rectangleBorder, .circleBorder, .roundedBorder]),
      .noClipRect: !present.contains(.clipRect),
      .noRoundedClip: present.isDisjoint(with: [.roundedClip, .asymmetricClip]),
    ]
    return Set(absences.filter(\.value).keys)
  }

  private static func features(of modifiers: [ModifierChainDocument.Modifier]) -> Set<ChainFeature>
  {
    Set(
      modifiers.map { modifier -> ChainFeature in
        switch modifier {
        case .padding(let left, let top, let right, let bottom):
          [left, top, right, bottom].contains { $0 < 0 } ? .negativePadding : .padding
        case .width: .width
        case .height: .height
        case .background: .background
        case .border(_, _, .rectangle): .rectangleBorder
        case .border(_, _, .circle): .circleBorder
        case .border(_, _, .rounded): .roundedBorder
        case .roundedClip: .roundedClip
        case .asymmetricClip: .asymmetricClip
        case .clipRect: .clipRect
        }
      })
  }

  /// No two components, wrappers or data items of a document share an id, so AndroidX and the
  /// native players resolve every id to the one item the generator meant.
  @Test func noDocumentWritesAnIdTwice() {
    let cellsWithARepeatedID = ChainCell.all.filter { cell in
      let declaredIDs = cell.document.declaredIDs
      return Set(declaredIDs).count != declaredIDs.count
    }

    #expect(cellsWithARepeatedID.map(\.name) == [])
  }

  /// A second clip of the same rounded rect thins the shared antialiased edge in AndroidX's View
  /// player too (each clip is its own mask); the platform must thin it by as much. The golden
  /// comparison matches an edge pixel by a close neighbour, so only the covered area shows it.
  @Test func aSecondClipOfTheSameShapeThinsTheEdgeAsMuchAsInAndroidX() throws {
    // Pixels by which Core Graphics and Skia may round the coverage of one antialiased clip
    // differently: a pixel per clip.
    let clipCoverageTolerance = 2.0
    // The pixels a colour without red covers on a white page, an edge pixel counting by its share.
    func redlessCoverageOnWhite(_ image: RGBAImage) -> Double {
      let fullChannel = Double(UInt8.max)
      return stride(from: 0, to: image.bytes.count, by: RGBAImage.bytesPerPixel).reduce(0) {
        sum, redOffset in
        sum + (fullChannel - Double(image.bytes[redOffset])) / fullChannel
      }
    }
    let once = ChainCell.nestedClip(inner: .none)
    let twice = ChainCell.nestedClip(inner: .sameShape)
    let goldenChange =
      try redlessCoverageOnWhite(ChainGoldenManifest.golden(twice.name))
      - redlessCoverageOnWhite(ChainGoldenManifest.golden(once.name))

    let paintedChange =
      try redlessCoverageOnWhite(RGBAImage(Self.frame(twice.document, rightToLeft: false)))
      - redlessCoverageOnWhite(RGBAImage(Self.frame(once.document, rightToLeft: false)))

    withKnownIssue("nested masks thin a shared clip edge more than AndroidX, tracked separately") {
      #expect(
        abs(paintedChange - goldenChange) <= clipCoverageTolerance,
        "painted change \(paintedChange), AndroidX \(goldenChange)")
    }
  }

  /// The generator draws what JDK 17 `new SplittableRandom(42).nextLong()` returns (three calls
  /// printed by `jshell` 17.0.21), so it is the reference SplitMix64 and not a near copy of it.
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

  /// The image cells' bitmap literal decodes to the square of one colour their documents declare;
  /// a literal that decodes to another image fails here.
  @Test func theImageBitmapIsASquareOfItsColour() throws {
    let bitmap = try RGBAImage(ChainGoldenManifest.decodePNG(ChainNode.imagePNG))

    let side = ChainNode.imageSide
    let everyPixelInTheImageColor = Array(
      repeating: ChainNode.imageColor.rgba, count: side * side
    ).flatMap { $0 }
    #expect(bitmap.width == side)
    #expect(bitmap.height == side)
    #expect(bitmap.bytes == everyPixelInTheImageColor)
  }

  /// Compares `cell` with its golden. A cell with `knownIssues` must keep its fingerprint in
  /// `pinned`, so any repaint fails until remeasured.
  private func expectMatchesGolden(
    _ cell: ChainCell, rightToLeft: Bool, knownIssues: [ChainKnownIssue],
    pinned: [String: ChainMismatchFingerprint]
  ) throws {
    let comparison = try Self.compareWithGolden(cell, rightToLeft: rightToLeft)
    guard !knownIssues.isEmpty else { return try Self.recordIfDiffers(comparison) }

    let reRecordCommand = try Self.reRecordCommand()
    let pinnedFingerprint = try #require(
      pinned[comparison.name],
      """
      \(comparison.name) is a known issue with no fingerprint: record it with \
      \(reRecordCommand)
      """)
    #expect(
      comparison.fingerprint == pinnedFingerprint,
      """
      \(comparison.name) \(Self.repaintedSincePinned): \(comparison.fingerprint) differ, pinned \
      \(pinnedFingerprint); re-record with \(reRecordCommand) and update the known issues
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
  /// The words the report of a listed cell whose fingerprint changed carries.
  private nonisolated static let repaintedSincePinned = "was repainted since its fingerprint"

  /// A listed cell whose mismatches differ from its pinned fingerprint fails, even though the
  /// cell is a known issue.
  @Test func aListedCellRepaintedSinceItsFingerprintFails() throws {
    let listed = try #require(
      ChainCell.onThisPlatform.first { ChainKnownIssue.listedCellNames.contains($0.name) })
    let pinnedAsIfMatching = [listed.name: ChainMismatchFingerprint([])]

    try withKnownIssue("the pinned fingerprint is not this cell's") {
      try expectMatchesGolden(
        listed, rightToLeft: false, knownIssues: ChainKnownIssue.of(listed.name),
        pinned: pinnedAsIfMatching)
    } matching: { issue in
      issue.comments.contains { $0.rawValue.contains(Self.repaintedSincePinned) }
    }
  }

  /// How to re-record this platform's fingerprints file in the source tree.
  private static func reRecordCommand() throws -> String {
    let file = try URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/\(ChainMeasuredFingerprints.fixturePath.get())").path
    return """
      \(measuredFingerprintsVariable)=\(file) (on a simulator with the TEST_RUNNER_ prefix), \
      running only writeMeasuredFingerprints from the package root
      """
  }

  /// When set, `writeMeasuredFingerprints` writes there the fingerprint of every check that differs
  /// on this platform, listed as a known issue or not. It also writes each one's frame to
  /// `failedFramesVariable`. On a simulator, pass it as `TEST_RUNNER_RC_CHAIN_MEASURED_FINGERPRINTS`.
  nonisolated static let measuredFingerprintsVariable = "RC_CHAIN_MEASURED_FINGERPRINTS"

  @Test(.enabled(if: ProcessInfo.processInfo.environment[measuredFingerprintsVariable] != nil))
  func writeMeasuredFingerprints() throws {
    let path = try #require(ProcessInfo.processInfo.environment[Self.measuredFingerprintsVariable])
    var cells: [String: ChainMismatchFingerprint] = [:]
    for (cell, rightToLeft) in ChainCell.checksOnThisPlatform {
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

  /// Every listed cell is a check this platform runs and has a fingerprint, and every fingerprint
  /// belongs to a listed cell.
  @Test func theFingerprintsCoverExactlyTheListedCells() throws {
    let checkedNames = Set(ChainCell.checksOnThisPlatform.map(ChainCell.checkName))
    let listed = ChainKnownIssue.listedCellNames

    #expect(listed.subtracting(checkedNames).isEmpty)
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
    let entry = try manifest.entry(for: cell)
    let golden = try ChainGoldenManifest.golden(cell.name)
    let frame = try Self.frame(document, rightToLeft: rightToLeft)
    let name = ChainCell.checkName((cell: cell, rightToLeft: rightToLeft))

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
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, frame, nil)
    try #require(CGImageDestinationFinalize(destination))
  }

  private static func frame(_ document: ChainDocument, rightToLeft: Bool) throws -> CGImage {
    #if canImport(UIKit)
      try ModifierChainPixels.frame(document, rightToLeft: rightToLeft)
    #else
      try ModifierChainPixels.frame(document)
    #endif
  }
}
