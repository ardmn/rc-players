import CryptoKit
import Foundation

/// A pre-existing difference from AndroidX, tracked separately. A failing cell is listed under each
/// cause its document has (border, self-sized canvas, padding past a size), else chain order, until
/// all are fixed; fixing one repaints it, which fails its fingerprint until the lists are remeasured.
enum ChainKnownIssue: CaseIterable, CustomStringConvertible {
  /// AndroidX strokes a legacy `border` centred on the component's edge
  /// (BorderModifierOperation.java:330-339 at eea249910d72); the native views stroke it inside.
  case borderStrokedInside
  /// The AppKit host refines a canvas's `ComponentValue` size before its children are laid out,
  /// so a canvas measures as the whole document.
  case canvasMeasuredBeforeChildren
  /// Padding larger than the component leaves a negative content box, which moves the children
  /// by the overflow; AndroidX keeps them at the padding.
  case negativeContentBox
  /// The UIKit host paints no `border` modifier.
  case borderNotPainted
  /// The UIKit host covers the antialiased edge pixels of a rounded clip's corner less than
  /// AndroidX does, alone with uneven radii or under a second rounded clip.
  case roundedClipCornerThinner
  /// The native hosts fold the modifier chain; AndroidX applies each modifier in order
  /// (ComponentModifiers.java:148-191 at eea249910d72).
  case notYetInChainOrder

  var description: String {
    switch self {
    case .borderStrokedInside: "border stroked inside the edge, AndroidX centres it"
    case .canvasMeasuredBeforeChildren: "AppKit measures a canvas before its children"
    case .negativeContentBox: "padding past the size moves the children"
    case .borderNotPainted: "UIKit paints no border"
    case .roundedClipCornerThinner: "UIKit covers a rounded clip's corner pixels less"
    case .notYetInChainOrder: "the modifier chain is not applied in order yet"
    }
  }

  /// The cells that show this difference on this platform, by golden name; `-rtl` names the
  /// right-to-left check of a cell.
  var cells: Set<String> {
    #if canImport(UIKit)
      uikitCells
    #else
      appKitCells
    #endif
  }

  /// The known issues `cellName` shows on this platform.
  static func of(_ cellName: String) -> [ChainKnownIssue] {
    allCases.filter { $0.cells.contains(cellName) }
  }

  /// AppKit's failing seeded and centred cells by cause.
  // swift-format-ignore: measured data, one lint-ok marker per line
  private static let appKitIndices: [ChainKnownIssue: (seeds: [Int], centred: [Int])] = [
    .borderStrokedInside: (
      seeds: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20,  // lint-ok: R13 measured cells
        21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38, 46,  // lint-ok: R13 measured cells
        51, 52, 54, 55, 56, 59, 61, 62, 64, 66, 67, 70,  // lint-ok: R13 measured cells
        72, 73, 74, 76, 78, 80, 81, 82, 84, 85, 87, 88,  // lint-ok: R13 measured cells
        89, 91, 92, 93, 95, 97, 101, 103, 107, 109, 110,  // lint-ok: R13 measured cells
        111, 112, 114, 115, 117, 119, 120, 122, 123, 124,  // lint-ok: R13 measured cells
        126, 127, 128, 131, 132, 134, 135, 137, 138, 139,  // lint-ok: R13 measured cells
        140, 141, 142, 144, 145, 146, 147, 155, 156, 157,  // lint-ok: R13 measured cells
        159, 165, 167, 170, 171, 172, 175, 179, 181, 182,  // lint-ok: R13 measured cells
        183, 184, 185, 187, 188, 189, 191, 192, 193, 194,  // lint-ok: R13 measured cells
        195, 196, 197, 198, 202, 203, 204, 205, 206, 207,  // lint-ok: R13 measured cells
        208, 211, 212, 214, 217, 218, 222, 224, 225, 227,  // lint-ok: R13 measured cells
        229, 231, 234, 235, 236, 237, 240, 242, 244, 248,  // lint-ok: R13 measured cells
        249, 250, 251, 252, 253, 254, 256, 257, 260, 261,  // lint-ok: R13 measured cells
        262, 265, 268, 269, 270, 271, 272, 274, 275, 278,  // lint-ok: R13 measured cells
        279, 281, 282, 283, 284, 285, 287, 290, 291, 292,  // lint-ok: R13 measured cells
        293, 294, 295, 298, 299, 300, 301, 303, 304, 306,  // lint-ok: R13 measured cells
        307, 310, 315, 316, 317, 319,  // lint-ok: R13 measured cells
      ],
      centred: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20,  // lint-ok: R13 measured cells
        21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38,  // lint-ok: R13 measured cells
      ]
    ),
    .canvasMeasuredBeforeChildren: (
      seeds: [
        0, 3, 7, 8, 14, 15, 16, 19, 20, 22, 25, 30, 31,  // lint-ok: R13 measured cells
        32, 34, 35, 36, 38, 39, 44, 52, 53, 54, 57, 58,  // lint-ok: R13 measured cells
        66, 67, 72, 73, 81, 83, 87, 90, 91, 97, 99, 101,  // lint-ok: R13 measured cells
        103, 106, 109, 110, 111, 113, 115, 118, 124, 125,  // lint-ok: R13 measured cells
        127, 129, 131, 132, 133, 134, 135, 136, 137, 138,  // lint-ok: R13 measured cells
        141, 147, 154, 157, 158, 159, 162, 166, 168, 171,  // lint-ok: R13 measured cells
        177, 181, 182, 183, 184, 186, 188, 189, 191, 194,  // lint-ok: R13 measured cells
        195, 197, 199, 201, 203, 208, 209, 210, 212, 218,  // lint-ok: R13 measured cells
        225, 227, 229, 231, 234, 241, 242, 245, 253, 256,  // lint-ok: R13 measured cells
        262, 264, 265, 270, 271, 274, 278, 279, 280, 282,  // lint-ok: R13 measured cells
        284, 285, 290, 291, 293, 295, 304, 307, 310, 311,  // lint-ok: R13 measured cells
        315, 319,  // lint-ok: R13 measured cells
      ],
      centred: [
        0, 3, 7, 8, 14, 15, 16, 19, 20, 22, 25, 30, 31,  // lint-ok: R13 measured cells
        32, 34, 35, 36, 38, 39,  // lint-ok: R13 measured cells
      ]
    ),
    .negativeContentBox: (
      seeds: [
        5, 11, 15, 23, 31, 36, 55, 56, 62, 64, 67, 68, 69,  // lint-ok: R13 measured cells
        76, 78, 83, 90, 91, 112, 115, 116, 122, 134, 135,  // lint-ok: R13 measured cells
        136, 139, 145, 147, 154, 155, 157, 171, 176, 200,  // lint-ok: R13 measured cells
        201, 202, 212, 220, 226, 246, 248, 260, 269, 271,  // lint-ok: R13 measured cells
        301, 312, 313, 314,  // lint-ok: R13 measured cells
      ],
      centred: [
        5, 11, 15, 23, 31, 36,  // lint-ok: R13 measured cells
      ]
    ),
    .notYetInChainOrder: (
      seeds: [
        1, 2, 10, 24, 28, 29, 37, 40, 41, 42, 45, 47, 48,  // lint-ok: R13 measured cells
        49, 50, 60, 63, 71, 75, 77, 86, 94, 96, 98, 102,  // lint-ok: R13 measured cells
        104, 105, 108, 121, 130, 143, 148, 149, 150, 151,  // lint-ok: R13 measured cells
        152, 153, 160, 161, 163, 164, 169, 173, 174, 178,  // lint-ok: R13 measured cells
        190, 213, 215, 216, 219, 221, 223, 228, 230, 232,  // lint-ok: R13 measured cells
        238, 239, 243, 247, 258, 259, 263, 266, 267, 273,  // lint-ok: R13 measured cells
        277, 286, 288, 289, 296, 297, 302, 305, 308, 309,  // lint-ok: R13 measured cells
        318,  // lint-ok: R13 measured cells
      ],
      centred: [
        1, 2, 10, 24, 28, 29, 37,  // lint-ok: R13 measured cells
      ]
    ),
  ]
  /// UIKit's failing seeded and centred cells by cause, the same in both directions.
  // swift-format-ignore: measured data, one lint-ok marker per line
  private static let uikitIndices: [ChainKnownIssue: (seeds: [Int], centred: [Int])] = [
    .borderNotPainted: (
      seeds: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20,  // lint-ok: R13 measured cells
        21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38, 46, 51,  // lint-ok: R13 measured cells
        52, 54, 55, 56, 59, 61, 62, 64, 66, 67, 70, 72,  // lint-ok: R13 measured cells
        73, 74, 76, 78, 80, 81, 82, 84, 85, 87, 88, 89,  // lint-ok: R13 measured cells
        91, 92, 93, 95, 97, 101, 103, 107, 109, 110, 111,  // lint-ok: R13 measured cells
        112, 114, 115, 117, 119, 120, 122, 123, 124, 126,  // lint-ok: R13 measured cells
        127, 128, 131, 132, 134, 135, 137, 138, 139, 140,  // lint-ok: R13 measured cells
        141, 142, 144, 145, 146, 147, 155, 156, 157, 159,  // lint-ok: R13 measured cells
        165, 167, 170, 171, 172, 175, 179, 181, 182, 183,  // lint-ok: R13 measured cells
        184, 185, 187, 188, 189, 191, 192, 193, 194, 195,  // lint-ok: R13 measured cells
        196, 197, 198, 202, 203, 204, 205, 206, 207, 208,  // lint-ok: R13 measured cells
        211, 212, 214, 217, 218, 222, 224, 225, 227, 229,  // lint-ok: R13 measured cells
        231, 234, 235, 236, 237, 240, 242, 244, 248, 249, 250,  // lint-ok: R13 measured cells
        252, 253, 254, 256, 257, 260, 261, 262, 265, 268,  // lint-ok: R13 measured cells
        269, 270, 271, 272, 274, 275, 278, 279, 281, 282,  // lint-ok: R13 measured cells
        283, 284, 285, 287, 290, 291, 292, 293, 294, 295,  // lint-ok: R13 measured cells
        298, 299, 300, 301, 303, 304, 306, 307, 310, 315,  // lint-ok: R13 measured cells
        316, 317, 319,  // lint-ok: R13 measured cells
      ],
      centred: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20,  // lint-ok: R13 measured cells
        21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38,  // lint-ok: R13 measured cells
      ]
    ),
    .roundedClipCornerThinner: (seeds: [79], centred: []),  // lint-ok: R13 measured cells
    .negativeContentBox: (
      seeds: [
        5, 11, 15, 23, 31, 36, 55, 56, 62, 64, 67, 68, 69,  // lint-ok: R13 measured cells
        76, 78, 83, 90, 91, 112, 115, 116, 122, 134, 135,  // lint-ok: R13 measured cells
        136, 139, 145, 147, 154, 155, 157, 171, 176, 200,  // lint-ok: R13 measured cells
        201, 202, 212, 220, 226, 246, 248, 260, 269, 271,  // lint-ok: R13 measured cells
        301, 312, 313, 314,  // lint-ok: R13 measured cells
      ],
      centred: [
        5, 11, 15, 23, 31, 36,  // lint-ok: R13 measured cells
      ]
    ),
    .notYetInChainOrder: (
      seeds: [
        0, 1, 2, 3, 10, 14, 22, 24, 25, 28, 29, 37, 39,  // lint-ok: R13 measured cells
        40, 41, 42, 44, 45, 47, 48, 49, 50, 53, 57, 58,  // lint-ok: R13 measured cells
        60, 63, 71, 75, 77, 86, 94, 96, 98, 99, 102, 104,  // lint-ok: R13 measured cells
        105, 106, 108, 113, 118, 121, 125, 129, 130, 133,  // lint-ok: R13 measured cells
        143, 148, 149, 150, 151, 152, 153, 158, 160, 161,  // lint-ok: R13 measured cells
        162, 163, 164, 166, 168, 169, 173, 174, 177, 178,  // lint-ok: R13 measured cells
        186, 190, 199, 209, 210, 213, 215, 216, 219, 221,  // lint-ok: R13 measured cells
        223, 228, 230, 232, 238, 239, 241, 243, 245, 247,  // lint-ok: R13 measured cells
        258, 259, 263, 264, 266, 267, 273, 277, 280, 286,  // lint-ok: R13 measured cells
        288, 289, 296, 297, 302, 305, 308, 309, 311, 318,  // lint-ok: R13 measured cells
      ],
      centred: [
        0, 1, 2, 3, 10, 14, 22, 24, 25, 28, 29, 37, 39,  // lint-ok: R13 measured cells
      ]
    ),
  ]
  /// Fixed cells neither host paints in chain order yet: an inset clip, a padded image and a
  /// padded text.
  private static let fixedCellsNotYetInChainOrder: [ChainCell] =
    [.nestedClip(inner: .none), .tallInsetClipShiftedUp]
    + ChainImageSizing.allCases.map(ChainCell.paddedImage)
    + [false, true].map(ChainCell.decoratedText)

  private var appKitCells: Set<String> {
    let indices = Self.appKitIndices[self] ?? ([], [])
    let measured = Self.names(seeds: indices.seeds).union(Self.names(centred: indices.centred))
    return switch self {
    case .canvasMeasuredBeforeChildren: measured.union(Self.paddedCanvasNames)
    case .notYetInChainOrder: measured.union(Self.fixedCellsNotYetInChainOrder.map(\.name))
    default: measured
    }
  }

  private var uikitCells: Set<String> {
    let indices = Self.uikitIndices[self] ?? ([], [])
    let measured = Self.names(seeds: indices.seeds)
      .union(Self.namesInBothDirections(centred: indices.centred))
    return switch self {
    case .notYetInChainOrder:
      measured.union(Self.fixedCellsNotYetInChainOrder.map(\.name)).union(Self.paddedCanvasNames)
    case .roundedClipCornerThinner:
      measured.union([ChainCell.nestedClip(inner: .largerRadius).name])
    default: measured
    }
  }

  private static func namesInBothDirections(centred: [Int]) -> Set<String> {
    names(centred: centred).union(names(centred: centred).map { $0 + "-rtl" })
  }

  private static func names(seeds: [Int]) -> Set<String> {
    Set(seeds.map { ChainCell.seed($0).name })
  }

  private static func names(centred: [Int]) -> Set<String> {
    Set(centred.map { ChainCell.centred($0).name })
  }

  private static var paddedCanvasNames: Set<String> {
    Set(
      ChainCell.all.filter {
        if case .paddedCanvas = $0 { true } else { false }
      }.map(\.name))
  }
}

/// What a listed cell gets wrong on this platform, as `writeMeasuredFingerprints` measured it: any
/// repaint of the cell, better or worse, changes it and fails until the file is rewritten. A
/// regression pin, not an expected value; the expected pixels stay AndroidX's.
struct ChainMismatchFingerprint: Codable, Equatable, CustomStringConvertible {
  let count: Int
  /// SHA-256 of the mismatched pixels as `x,y,<frame RGBA in hex>` lines, sorted by row then
  /// column; the golden side is fixed by the golden itself.
  let sha256: String

  init(_ mismatches: [ChainPixelComparison.Mismatch]) {
    // lint-ok: R15 one sort of a cell's mismatches, so the hash ignores the comparator's order
    let pixels = mismatches.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
      .map { "\($0.x),\($0.y),\(ChainPixelComparison.hex($0.actual))\n" }.joined()
    count = mismatches.count
    sha256 = ChainPixelComparison.hex(SHA256.hash(data: Data(pixels.utf8)))
  }

  var description: String { "\(count) pixels at \(sha256)" }
}

/// The fingerprints of this platform's listed cells and the OS they were measured on: the frames
/// come from that OS's Core Graphics, which another release may antialias differently.
struct ChainMeasuredFingerprints: Codable {
  /// `operatingSystemVersionString` of the macOS or simulator runtime that painted the frames.
  let measuredOn: String
  /// By cell name, `-rtl` for a right-to-left check.
  let cells: [String: ChainMismatchFingerprint]

  /// The OS this test runs on, in the form `measuredOn` records.
  static let thisOS = ProcessInfo.processInfo.operatingSystemVersionString

  /// Whether this run can require exact fingerprints, on the OS that measured them.
  var areExactHere: Bool { measuredOn == Self.thisOS }

  /// This platform's file, decoded once.
  static let onThisPlatform = Result { try load() }

  private static func load() throws -> ChainMeasuredFingerprints {
    #if canImport(UIKit)
      let platform = "uikit"
    #else
      let platform = "appkit"
    #endif
    let path = "\(ChainGoldenManifest.directory)/known-issue-fingerprints-\(platform).json"
    return try JSONDecoder().decode(Self.self, from: NativeTestFixtures.data(path))
  }
}
