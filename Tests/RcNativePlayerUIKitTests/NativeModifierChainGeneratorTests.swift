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
      try cell.document.wireBytes.write(to: directory.appendingPathComponent("\(cell.name).rc"))
      let entry = cell.expectedGolden.entry
      try "\(entry.rowOffset) \(entry.rowCount)\n".write(
        to: directory.appendingPathComponent("\(cell.name).rows"), atomically: true,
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
  @Test(arguments: [
    ChainCell.nestedClip(inner: .none), .tallInsetClip,
    .paddedCanvas(paddingFirst: true, wrapsDrawing: true), .paddedImage(.bitmapSize),
    .decoratedText(paddingFirst: true),
  ])
  func aDocumentRecordsEveryIDItDeclares(_ cell: ChainCell) {
    let rootBoxWrapper = ChainDocument.rootBoxID + ModifierChainDocument.contentIDOffset
    let root = [NativeTestWire.rootComponentID, ChainDocument.rootBoxID, rootBoxWrapper]
    let first = ChainGenerator.firstID
    let firstWrapper = first + ModifierChainDocument.contentIDOffset
    let expected: [Int] =
      switch cell {
      case .nestedClip: root + [first, firstWrapper, first + ChainGenerator.idStep]
      case .tallInsetClip:
        root + [first, firstWrapper]
          + (0..<ChainCell.tallRowCount).map { ChainCell.firstTallRowID + $0 }
      case .paddedCanvas:
        root + [
          first, firstWrapper, firstWrapper + ModifierChainDocument.canvasDrawingIDOffset,
          ChainDocument.firstComponentValueID, ChainDocument.firstComponentValueID + 1,
        ]
      case .paddedImage: [ChainNode.imageBitmapID] + root + [first]
      default: [ChainNode.textID] + root + [first]
      }

    #expect(cell.document.writtenIDs == expected)
  }

  /// No two components, wrappers or data items of a document share an id, so AndroidX and the
  /// native players resolve every id to the one item the generator meant.
  @Test func noDocumentWritesAnIdTwice() {
    let cellsWithARepeatedID = ChainCell.all.filter { cell in
      let writtenIDs = cell.document.writtenIDs
      return Set(writtenIDs).count != writtenIDs.count
    }

    #expect(cellsWithARepeatedID.map(\.name) == [])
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
}
