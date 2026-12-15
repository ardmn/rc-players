import CoreGraphics
import CryptoKit
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// Seeded random modifier chains and the frames AndroidX's View player paints of them
/// (`scripts/modifier-chain-androidx-goldens`).
@Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  static let documentsVariable = "RC_CHAIN_ANDROIDX_DOCUMENTS"
  static let documentsDirectory = ProcessInfo.processInfo.environment[documentsVariable]

  @Test(.enabled(if: documentsDirectory != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let directory = URL(fileURLWithPath: try #require(Self.documentsDirectory))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in ChainCell.all {
      try cell.document.wireBytes.write(
        to: directory.appendingPathComponent(cell.name + ChainGoldenFiles.documentSuffix))
      let entry = cell.expectedGolden.entry
      try "\(entry.rowOffset) \(entry.rowCount)\n".write(
        to: directory.appendingPathComponent(cell.name + ChainGoldenFiles.rowsSuffix),
        atomically: true,
        encoding: .utf8)
    }
  }

  /// The golden scripts spell the dump's variable and test and the shared file names as these
  /// tests do, so a rename on one side fails here and not at the next capture.
  @Test func theGoldenScriptsUseTheTestsNames() throws {
    let scripts = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../scripts/modifier-chain-androidx-goldens").standardized
    let python = try String(
      contentsOf: scripts.appendingPathComponent("generate_goldens.py"), encoding: .utf8)
    let kotlin = try String(
      contentsOf: scripts.appendingPathComponent(
        "view-player/src/androidTest/kotlin/ModifierChainViewCapture.kt"),
      encoding: .utf8)
    let pythonNames = [
      "DOCUMENTS_VARIABLE": Self.documentsVariable,
      "DUMP_TEST": "\(Self.self)/writeDocumentsForTheGoldenGenerator",
      "DOCUMENT_SUFFIX": ChainGoldenFiles.documentSuffix,
      "ROWS_SUFFIX": ChainGoldenFiles.rowsSuffix,
      "PNG_SUFFIX": ChainGoldenFiles.pngSuffix,
      "MANIFEST": ChainGoldenFiles.manifest,
      "OUTCOMES": ChainGoldenFiles.outcomes,
    ]
    let kotlinNames = [
      "documentSuffix": ChainGoldenFiles.documentSuffix,
      "rowsSuffix": ChainGoldenFiles.rowsSuffix,
      "pngSuffix": ChainGoldenFiles.pngSuffix,
      "outcomesFile": ChainGoldenFiles.outcomes,
    ]

    let pythonMismatches = pythonNames.filter { !python.contains("\n\($0.key) = \"\($0.value)\"") }
    let kotlinMismatches = kotlinNames.filter {
      !kotlin.contains("val \($0.key) = \"\($0.value)\"")
    }
    #expect(pythonMismatches.keys.sorted() == [])
    #expect(kotlinMismatches.keys.sorted() == [])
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
    let manifest = ChainGoldenManifest(documents: [cell.name: recorded])
    let pngWidth = width + (defect == .otherWidth ? 1 : 0)
    let pngHeight = expected.rowCount + (defect == .otherHeight ? 1 : 0)
    let goldenImage: (String) throws -> CGImage = { name in
      guard defect != .noPNG else { throw NativeTestFixtures.Missing(name: name) }

      return try Self.blankImage(width: pngWidth, height: pngHeight)
    }

    let entry = Result { try manifest.entry(for: cell, goldenImage: goldenImage) }

    #expect((try? entry.get()) == (defect == .none ? expected : nil))
  }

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
    case nestedBox, canvasInContent, canvasInCanvasContent, canvasSizedRect
  }

  /// The kinds of node a seed's document holds: the page's root box, a generated box with its
  /// shuffled chain, a canvas with its shuffled chain, and a childless leaf box.
  enum NodeKind { case root, generatedBox, canvas, leaf }

  /// Every feature the generator places, by the kind of node it places it on.
  static let featuresByKind: [NodeKind: Set<ChainFeature>] = {
    let shuffledChain: Set<ChainFeature> = [
      .width, .height, .padding, .background, .clipRect, .roundedClip, .asymmetricClip,
      .rectangleBorder, .circleBorder, .roundedBorder,
    ]
    return [
      .root: [.width, .height, .background],
      .generatedBox: shuffledChain.union([.negativePadding, .nestedBox]),
      .canvas: shuffledChain.union([.canvasInContent, .canvasInCanvasContent, .canvasSizedRect]),
      .leaf: [.width, .height, .background, .padding],
    ]
  }()

  /// The seeds hold every feature the generator places on each kind of node and nothing else, so
  /// a change to its chances that drops one from one kind fails here and not only by goldens.
  @Test func theSeedsCoverEveryFeatureOfTheGenerator() {
    let covered = (0..<ChainCell.seedCount).reduce(into: [NodeKind: Set<ChainFeature>]()) {
      $0.merge(Self.features(of: ChainCell.seed($1).document.root)) { $0.union($1) }
    }

    #expect(covered == Self.featuresByKind)
  }

  /// The features each kind of node in `node`'s tree holds, `node` being the page's root when
  /// `isRoot`; a generated box holding a box with children is nested.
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
      let nested: Set<ChainFeature> =
        kind == .generatedBox && holdsABoxWithChildren ? [.nestedBox] : []
      return children.reduce([kind: features(of: modifiers).union(nested)]) {
        $0.merging(features(of: $1, isRoot: false)) { $0.union($1) }
      }
    case .canvas(_, let modifiers, let wrapsDrawing, let sizedRectColor, _):
      let variants: Set<ChainFeature> = [wrapsDrawing ? .canvasInCanvasContent : .canvasInContent]
      return [
        .canvas: features(of: modifiers).union(variants)
          .union(sizedRectColor == nil ? [] : [.canvasSizedRect])
      ]
    case .image, .text:
      // The seeds draw neither; only the fixed cells do.
      return [:]
    }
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
}
