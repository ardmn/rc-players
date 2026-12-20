import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// Seeded random modifier chains and the frames AndroidX's View player paints of them
/// (`scripts/modifier-chain-androidx-goldens`).
@Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  static let documentsDirectory = (try? ChainGoldenNames.shared.get()).flatMap {
    ProcessInfo.processInfo.environment[$0.documentsVariable]
  }

  @Test(.enabled(if: documentsDirectory != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let names = try ChainGoldenNames.shared.get()
    let directory = URL(fileURLWithPath: try #require(Self.documentsDirectory))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in ChainCell.all {
      let document = cell.document
      try document.wireBytes.write(
        to: directory.appendingPathComponent(cell.name + names.documentSuffix))
      let entry = cell.expectedGolden.entry
      try "\(entry.rowOffset) \(entry.rowCount) \(document.width)\n".write(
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
    let manifest = ChainGoldenManifest(documents: [cell.name: recorded])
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

  /// The PNG uniform type identifier; `UTType.png` needs iOS 14 and the package supports iOS 13.
  private static let pngTypeIdentifier = "public.png"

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
      CGImageDestinationCreateWithData(png, Self.pngTypeIdentifier as CFString, 1, nil))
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
  static let idCases: [(ChainCell, [Int])] = {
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
  /// a broken literal would otherwise become an empty bitmap.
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
}
