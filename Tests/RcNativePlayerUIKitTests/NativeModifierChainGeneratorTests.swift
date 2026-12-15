import Foundation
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

  /// Every cell has a golden painted from the document the generator writes today, and the
  /// manifest lists no other golden.
  @Test func everyCellHasAGoldenOfItsCurrentDocument() throws {
    let manifest = try ChainGoldenManifest.shared.get()

    for cell in ChainCell.all { _ = try manifest.entry(for: cell) }
    #expect(Set(manifest.documents.keys) == Set(ChainCell.all.map(\.name)))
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
