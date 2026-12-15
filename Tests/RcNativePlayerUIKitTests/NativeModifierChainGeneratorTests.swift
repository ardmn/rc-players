import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing
import UniformTypeIdentifiers

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Seeded random modifier chains, painted by the platform's own player, against frames of
/// AndroidX's View player (`scripts/modifier-chain-androidx-goldens`).
@MainActor @Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  nonisolated static let documentsDirectory = (try? ChainGoldenNames.shared.get()).flatMap {
    ProcessInfo.processInfo.environment[$0.documentsVariable]
  }
  /// When set, a failing check's frame and report go there as `<check>.png` and `.txt`; on a
  /// simulator, pass it as `TEST_RUNNER_RC_CHAIN_FAILED_FRAMES`.
  nonisolated static let failedFramesVariable = "RC_CHAIN_FAILED_FRAMES"

  @Test(arguments: ChainCell.onThisPlatform)
  func matchesAndroidX(_ cell: ChainCell) throws {
    try expectMatchesGolden(
      ChainCheck(cell: cell, rightToLeft: false),
      pinned: ChainMeasuredAreas.onThisPlatform.get().cells)
  }

  #if canImport(UIKit)
    /// AndroidX remote-core lays out without a direction (`BoxLayout.java:176-186` at
    /// eea249910d72 places START at 0 always), so a right-to-left host paints the same pixels.
    @Test(arguments: ChainCell.rightToLeftChecked)
    func rightToLeftMatchesAndroidX(_ cell: ChainCell) throws {
      try expectMatchesGolden(
        ChainCheck(cell: cell, rightToLeft: true),
        pinned: ChainMeasuredAreas.onThisPlatform.get().cells)
    }

    /// A right-to-left check whose views were never told the direction fails, although its
    /// centred cell paints the same pixels left to right.
    @Test func aRightToLeftCheckWhoseDirectionWasLostFails() throws {
      let viewLeftToRight = try Self.laidOutRightToLeftCheckedView()

      try withKnownIssue("the views lay out left to right") {
        try ModifierChainPixels.requireEveryView(under: viewLeftToRight, toLayOut: .rightToLeft)
      } matching: { issue in
        issue.comments.contains { $0.rawValue.contains(ModifierChainPixels.directionNotApplied) }
      }
    }

    /// The direction set on the root reaches every component view under it, so the requirement
    /// checks the children the checks paint and not the root alone.
    @Test func theRootsDirectionReachesEveryComponentViewUnderIt() throws {
      let view = try Self.laidOutRightToLeftCheckedView()

      view.layoutDirection = .rightToLeft

      #expect(ModifierChainPixels.componentViews(under: view).count > 1)
      try ModifierChainPixels.requireEveryView(under: view, toLayOut: .rightToLeft)
    }

    /// The first right-to-left checked cell's view, laid out at its document's size.
    private static func laidOutRightToLeftCheckedView() throws -> NativeComponentView {
      let document = try #require(ChainCell.rightToLeftChecked.first).document
      let view = try ModifierChainPixels.componentView(document)
      view.frame = CGRect(x: 0, y: 0, width: document.width, height: document.height)
      view.layoutIfNeeded()
      return view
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

  /// What a golden can get wrong against its cell: one field of its manifest record, or its PNG
  /// (`otherPNG`: a PNG of the right size that is not the one the manifest records).
  enum GoldenDefect: CaseIterable {
    case none, otherDocument, otherFirstRow, otherRowCount, noPNG, otherPNG, otherWidth,
      otherHeight
  }

  /// A golden is accepted only with the whole record the generator writes and the PNG the record
  /// names, of the document's width and the record's row count, for a cell from row 0 and one
  /// cropped lower.
  @Test(arguments: [ChainCell.seed(0), .tallInsetClip], GoldenDefect.allCases)
  func aGoldenIsRefusedForAnyDefect(cell: ChainCell, defect: GoldenDefect) throws {
    let (expected, width) = cell.expectedGolden
    let pngWidth = width + (defect == .otherWidth ? 1 : 0)
    let pngHeight = expected.rowCount + (defect == .otherHeight ? 1 : 0)
    let png = try Self.blankPNG(width: pngWidth, height: pngHeight, opaque: false)
    let otherPNG = try Self.blankPNG(width: pngWidth, height: pngHeight, opaque: true)
    let recorded = ChainGoldenManifest.Record(
      entry: ChainGoldenManifest.Entry(
        sha256: defect == .otherDocument
          ? ChainGoldenManifest.hex(SHA256.hash(data: Data())) : expected.sha256,
        rowOffset: expected.rowOffset + (defect == .otherFirstRow ? 1 : 0),
        rowCount: expected.rowCount + (defect == .otherRowCount ? 1 : 0)),
      pngSha256: ChainGoldenManifest.hex(SHA256.hash(data: png)))
    let manifest = ChainGoldenManifest(
      androidxRevision: Self.anyRevision, documents: [cell.name: recorded])
    let goldenPNG: (String) throws -> Data = { name in
      switch defect {
      case .noPNG: throw NativeTestFixtures.Missing(name: name)
      case .otherPNG: otherPNG
      default: png
      }
    }

    let entry = Result { try manifest.entry(for: cell, goldenPNG: goldenPNG) }

    #expect((try? entry.get()) == (defect == .none ? expected : nil))
  }

  /// The revision of a made-up manifest: `entry(for:)` does not read it.
  private static let anyRevision = "any revision"

  /// A PNG of a `width`×`height` image, transparent or, when `opaque`, black.
  private static func blankPNG(width: Int, height: Int, opaque: Bool) throws -> Data {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    if opaque {
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    let png = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))
    return png as Data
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
  /// comparison reports only corner pixels past the edge tolerance; the covered area shows it all.
  @Test func aSecondClipOfTheSameShapeThinsTheEdgeAsMuchAsInAndroidX() throws {
    // Pixels by which Core Graphics and Skia may round the coverage of one antialiased clip
    // differently: a pixel per clip.
    let clipCoverageTolerance = 2.0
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

  /// Compares `check` with its golden. A listed check must keep its area in `pinned`, so a
  /// repaint that moves or grows what differs fails until remeasured.
  private func expectMatchesGolden(
    _ check: ChainCheck, pinned: [String: ChainMismatchArea]
  ) throws {
    let comparison = try Self.compareWithGolden(check)
    let knownIssues = ChainKnownIssue.of(check.name)
    guard !knownIssues.isEmpty else { return try Self.recordIfDiffers(comparison) }

    let reRecordCommand = try Self.reRecordCommand()
    let pinnedArea = try #require(
      pinned[check.name],
      "\(check.name) is a known issue with no area: record it with \(reRecordCommand)")
    let area = comparison.failure?.area
    #expect(
      area?.isWithinMargin(of: pinnedArea) == true,
      """
      \(check.name) \(Self.repaintedSincePinned): \(area.map(String.init(describing:)) ?? "none") \
      differ, pinned \(pinnedArea); re-record with \(reRecordCommand) and update the known issues
      """)
    let causes = knownIssues.map(\.description).joined(separator: "; ")
    try withKnownIssue("\(check.name): \(causes), tracked separately") {
      try Self.recordIfDiffers(comparison)
    } matching: { issue in
      issue.comments.contains { $0.rawValue.contains(Self.differsFromAndroidX) }
    }
  }

  /// The words a pixel mismatch report carries, which a known issue must match.
  private nonisolated static let differsFromAndroidX = "differs from AndroidX"
  /// The words the report of a listed check whose area changed carries.
  private nonisolated static let repaintedSincePinned = "was repainted since its area was measured"

  /// A listed check whose differing pixels sit past the margin from its pinned area fails, even
  /// though the check is a known issue.
  @Test func aListedCheckWhoseAreaMovedFails() throws {
    let check = try #require(
      ChainCheck.onThisPlatform.first { ChainKnownIssue.listedCellNames.contains($0.name) })
    let measured = try #require(ChainMeasuredAreas.onThisPlatform.get().cells[check.name])
    let movedPastTheMargin = measured.offset(columns: ChainMismatchArea.boundsMargin + 1)

    try withKnownIssue("the pinned area is not where this check differs") {
      try expectMatchesGolden(check, pinned: [check.name: movedPastTheMargin])
    } matching: { issue in
      issue.comments.contains { $0.rawValue.contains(Self.repaintedSincePinned) }
    }
  }

  /// How to re-record this platform's areas file in the source tree.
  private static func reRecordCommand() throws -> String {
    let file = try URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/\(ChainMeasuredAreas.fixturePath.get())").path
    return """
      \(measuredAreasVariable)=\(file) (on a simulator with the TEST_RUNNER_ prefix), \
      running only writeMeasuredAreas from the package root
      """
  }

  /// When set, `writeMeasuredAreas` writes there the area of every check that differs here; on a
  /// simulator, pass it as `TEST_RUNNER_RC_CHAIN_MEASURED_AREAS`.
  nonisolated static let measuredAreasVariable = "RC_CHAIN_MEASURED_AREAS"

  @Test(.enabled(if: ProcessInfo.processInfo.environment[measuredAreasVariable] != nil))
  func writeMeasuredAreas() throws {
    let path = try #require(ProcessInfo.processInfo.environment[Self.measuredAreasVariable])
    var cells: [String: ChainMismatchArea] = [:]
    for check in ChainCheck.onThisPlatform {
      guard let failure = try Self.compareWithGolden(check).failure else { continue }
      cells[check.name] = failure.area
      try Self.writeFailure(failure.frame, report: failure.report, name: check.name)
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(ChainMeasuredAreas(cells: cells)).write(to: URL(fileURLWithPath: path))
  }

  /// Every listed cell is a check this platform runs and has an area, and every area belongs to a
  /// listed cell.
  @Test func theAreasCoverExactlyTheListedCells() throws {
    let checkedNames = Set(ChainCheck.onThisPlatform.map(\.name))
    let listed = ChainKnownIssue.listedCellNames

    #expect(listed.subtracting(checkedNames).isEmpty)
    #expect(Set(try ChainMeasuredAreas.onThisPlatform.get().cells.keys) == listed)
  }

  /// The left column and top row of `pinnedBand`, any place inside a frame.
  private nonisolated static let bandOrigin = (x: 20, y: 30)  // lint-ok: R13 any place in a frame
  /// The size of `pinnedBand`: wider than tall, like a mismatch along an edge.
  private nonisolated static let bandSize = (width: 20, height: 5)  // lint-ok: R13 any band

  /// A band of mismatched pixels at `bandOrigin`, `bandSize` big.
  private nonisolated static func band(left: Int = bandOrigin.x, right: Int? = nil)
    -> [ChainPixelComparison.Mismatch]
  {
    let right = right ?? bandOrigin.x + bandSize.width - 1
    let rows = bandOrigin.y..<(bandOrigin.y + bandSize.height)
    let (red, white) = (
      ModifierChainDocument.Color.red.rgba, ModifierChainDocument.Color.white.rgba
    )
    return rows.flatMap { y in
      (left...right).map {
        ChainPixelComparison.Mismatch(x: $0, y: y, expected: red, actual: white)
      }
    }
  }

  /// The pinned area of `band()`.
  private nonisolated static var pinnedBand: ChainMismatchArea {
    get throws { try #require(ChainMismatchArea(band())) }
  }

  /// The perimeter counts the pixels on the band's outline, once each.
  @Test func anAreasPerimeterIsItsOutlinePixels() throws {
    let outline = 2 * Self.bandSize.width + 2 * (Self.bandSize.height - 2)

    #expect(try Self.pinnedBand.perimeter == outline)
  }

  /// The band one antialiased column wider keeps its pin.
  @Test func anAreaOneColumnWiderKeepsItsPin() throws {
    let wider = try #require(
      ChainMismatchArea(Self.band(right: Self.bandOrigin.x + Self.bandSize.width)))

    #expect(wider.isWithinMargin(of: try Self.pinnedBand))
  }

  /// The band moved two pixels right, one more than an antialiased pixel, loses its pin.
  @Test func anAreaMovedTwoPixelsLosesItsPin() throws {
    let moved = try Self.pinnedBand.offset(columns: 2)

    #expect(!moved.isWithinMargin(of: try Self.pinnedBand))
  }

  /// The band with only its left edge two pixels further left loses its pin.
  @Test func anAreaWhoseLeftEdgeMovedTwoPixelsLosesItsPin() throws {
    let widenedLeft = try #require(ChainMismatchArea(Self.band(left: Self.bandOrigin.x - 2)))

    #expect(!widenedLeft.isWithinMargin(of: try Self.pinnedBand))
  }

  /// The band grown two rows down, its count grown with it, loses its pin.
  @Test func anAreaGrownTwoRowsLosesItsPin() throws {
    let band = try Self.pinnedBand
    let extraRows = 2
    let grown = ChainMismatchArea(
      count: band.count + extraRows * Self.bandSize.width, perimeter: band.perimeter,
      left: band.left, top: band.top, right: band.right, bottom: band.bottom + extraRows)

    #expect(!grown.isWithinMargin(of: band))
  }

  /// Half the pixels inside the same bounds, more than the band's outline, lose the pin.
  @Test func anAreaWithHalfThePixelsLosesItsPin() throws {
    let band = try Self.pinnedBand
    let sparser = ChainMismatchArea(
      count: band.count / 2, perimeter: band.perimeter, left: band.left, top: band.top,
      right: band.right, bottom: band.bottom)

    #expect(!sparser.isWithinMargin(of: band))
  }

  /// A check painted by this platform and compared with its golden.
  private struct GoldenComparison {
    /// The check's name, `-rtl` when painted right to left.
    let name: String
    /// What differs, its report and the frame; nil when the frame matches the golden.
    let failure: (area: ChainMismatchArea, report: String, frame: CGImage)?
  }

  private static func compareWithGolden(_ check: ChainCheck) throws -> GoldenComparison {
    let cell = check.cell
    let document = cell.document
    let manifest = try ChainGoldenManifest.shared.get()
    let entry = try manifest.entry(for: cell)
    let golden = try ChainGoldenManifest.golden(cell.name)
    let frame = try Self.frame(document, rightToLeft: check.rightToLeft)

    let mismatches = try ChainPixelComparison.mismatches(
      expected: golden, actual: RGBAImage(frame), rowOffset: entry.rowOffset)

    guard let area = ChainMismatchArea(mismatches) else {
      return GoldenComparison(name: check.name, failure: nil)
    }
    let direction = check.rightToLeft ? " right to left" : ""
    let report = """
      \(cell.name)\(direction) \(Self.differsFromAndroidX) \(manifest.androidxRevision): \
      \(ChainPixelComparison.summary(mismatches, of: golden.width * golden.height))
      document \(document.width)×\(document.height):
      \(document.description)
      """
    return GoldenComparison(name: check.name, failure: (area, report, frame))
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

extension ChainMismatchArea {
  /// The same area `columns` pixels to the right.
  fileprivate func offset(columns: Int) -> ChainMismatchArea {
    ChainMismatchArea(
      count: count, perimeter: perimeter, left: left + columns, top: top, right: right + columns,
      bottom: bottom)
  }
}
