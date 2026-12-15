import Foundation

/// A pre-existing difference from AndroidX, tracked separately. A failing cell is listed under
/// each cause it has; fixing one fails its pinned area until remeasured.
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
  /// The native hosts antialias a rounded clip's corner unlike AndroidX: with uneven radii both
  /// keep more of the parent outside the corner, and UIKit covers an even clip's edge less.
  case roundedClipCornerCoverage
  /// The native hosts fold the modifier chain; AndroidX applies each modifier in order
  /// (ComponentModifiers.java:148-191 at eea249910d72).
  case notYetInChainOrder
  /// The UIKit host draws a canvas at its frame's origin; AndroidX draws it inside the canvas's
  /// own padding. Measured: the canvas's 10-pixel mark moves by exactly that padding.
  case canvasDrawnWithoutItsPadding
  /// Not diagnosed yet. Ruled out on UIKit: AppKit's whole-document canvas size (the sized rect
  /// never covers the document) and the canvas padding alone (the mark moves by another offset).
  case undiagnosed

  var description: String {
    switch self {
    case .borderStrokedInside: "border stroked inside the edge, AndroidX centres it"
    case .canvasMeasuredBeforeChildren: "AppKit measures a canvas before its children"
    case .negativeContentBox: "padding past the size moves the children"
    case .borderNotPainted: "UIKit paints no border"
    case .roundedClipCornerCoverage: "a rounded clip's corner antialiased unlike AndroidX"
    case .notYetInChainOrder: "the modifier chain is not applied in order yet"
    case .canvasDrawnWithoutItsPadding: "UIKit draws a canvas without its padding"
    case .undiagnosed: "not diagnosed yet"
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
  static func of(_ cellName: String) -> [ChainKnownIssue] { byCell[cellName] ?? [] }

  /// The checks listed under any cause on this platform.
  static var listedCellNames: Set<String> { Set(byCell.keys) }

  /// Each listed cell's known issues, built once from every cause's cells.
  private static let byCell: [String: [ChainKnownIssue]] = allCases.reduce(into: [:]) {
    byCell, issue in
    for cell in issue.cells { byCell[cell, default: []].append(issue) }
  }

  /// The seeds whose padding outgrows their size, failing alike on both platforms.
  // swift-format-ignore: measured data, one lint-ok marker per line
  private static let negativeContentBoxSeeds = [
    5, 11, 15, 23, 31, 36, 55, 56, 62, 64, 67, 68, 69,  // lint-ok: R13 measured cells
    76, 78, 83, 90, 91, 112, 115, 116, 122, 134, 135,  // lint-ok: R13 measured cells
    136, 139, 145, 147, 154, 155, 157, 171, 176, 200,  // lint-ok: R13 measured cells
    201, 202, 212, 220, 226, 246, 248, 260, 269, 271,  // lint-ok: R13 measured cells
    301, 312, 313, 314,  // lint-ok: R13 measured cells
  ]
  /// AppKit's failing seeds by cause; a seed below `centredSeedCount` fails centred too.
  // swift-format-ignore: measured data, one lint-ok marker per line
  private static let appKitFailingSeeds: [ChainKnownIssue: [Int]] = [
    .borderStrokedInside: [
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
    .canvasMeasuredBeforeChildren: [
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
    .roundedClipCornerCoverage: [79],  // lint-ok: R13 measured cells
    .negativeContentBox: negativeContentBoxSeeds,
    .notYetInChainOrder: [
      1, 2, 10, 24, 28, 29, 37, 40, 41, 42, 45, 47, 48,  // lint-ok: R13 measured cells
      49, 50, 60, 63, 71, 75, 77, 86, 94, 96, 98, 102,  // lint-ok: R13 measured cells
      104, 105, 108, 121, 130, 143, 148, 149, 150, 151,  // lint-ok: R13 measured cells
      152, 153, 160, 161, 163, 164, 169, 173, 174, 178,  // lint-ok: R13 measured cells
      190, 213, 215, 216, 219, 221, 223, 228, 230, 232,  // lint-ok: R13 measured cells
      238, 239, 243, 247, 258, 259, 263, 266, 267, 273,  // lint-ok: R13 measured cells
      277, 286, 288, 289, 296, 297, 302, 305, 308, 309,  // lint-ok: R13 measured cells
      318,  // lint-ok: R13 measured cells
    ],
  ]
  /// UIKit's failing seeds by cause; a seed below `centredSeedCount` fails centred too, in both
  /// directions.
  // swift-format-ignore: measured data, one lint-ok marker per line
  private static let uikitFailingSeeds: [ChainKnownIssue: [Int]] = [
    .borderNotPainted: [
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
    .roundedClipCornerCoverage: [79, 251],  // lint-ok: R13 measured cells
    .negativeContentBox: negativeContentBoxSeeds,
    .notYetInChainOrder: [
      1, 2, 10, 24, 28, 29, 37, 40, 41, 42, 45, 47, 48,  // lint-ok: R13 measured cells
      49, 50, 60, 63, 71, 75, 77, 86, 94, 96, 98, 102,  // lint-ok: R13 measured cells
      104, 105, 108, 121, 130, 143, 148, 149, 150, 151,  // lint-ok: R13 measured cells
      152, 153, 160, 161, 163, 164, 169, 173, 174, 178,  // lint-ok: R13 measured cells
      190, 213, 215, 216, 219, 221, 223, 228, 230, 232,  // lint-ok: R13 measured cells
      238, 239, 243, 247, 258, 259, 263, 266, 267, 273,  // lint-ok: R13 measured cells
      277, 286, 288, 289, 296, 297, 302, 305, 308, 309,  // lint-ok: R13 measured cells
      318,  // lint-ok: R13 measured cells
    ],
    // The mark moves by the canvas's leading padding: on both axes, or on x only (3 and 209).
    .canvasDrawnWithoutItsPadding: [
      3, 39, 44, 53, 162, 177, 209, 245,  // lint-ok: R13 measured cells
    ],
    .undiagnosed: [
      0, 3, 14, 22, 25, 57, 58, 99, 106, 113, 118, 125, 129,  // lint-ok: R13 measured cells
      133, 158, 166, 168, 186, 199, 209, 210, 241, 264, 280,  // lint-ok: R13 measured cells
      311,  // lint-ok: R13 measured cells
    ],
  ]
  /// Fixed cells neither host paints in chain order yet: an inset clip, a padded image and a
  /// padded text.
  private static let fixedCellsNotYetInChainOrder: [ChainCell] =
    [.nestedClip(inner: .none), .tallInsetClipShiftedUp]
    + ChainImageSizing.allCases.map(ChainCell.paddedImage)
    + [false, true].map(ChainCell.decoratedText)

  /// Nested-clip cells whose clip edge UIKit covers less: a larger inner radius, and the same
  /// shape under any outer clip (under the same rounded clip only its four corner pixels differ).
  private static let nestedClipsCoveredLessOnUIKit =
    [ChainCell.nestedClip(inner: .largerRadius)]
    + ChainOuterClip.allCases.map { ChainCell.nestedClip(outer: $0, inner: .sameShape) }

  private var appKitCells: Set<String> {
    let measured = Self.names(seeds: Self.appKitFailingSeeds[self] ?? [])
    return switch self {
    case .canvasMeasuredBeforeChildren: measured.union(Self.paddedCanvasNames)
    case .notYetInChainOrder: measured.union(Self.fixedCellsNotYetInChainOrder.map(\.name))
    default: measured
    }
  }

  private var uikitCells: Set<String> {
    let seeds = Self.uikitFailingSeeds[self] ?? []
    let measured = Self.names(seeds: seeds)
      .union(Self.centredCells(seeds: seeds).map(\.rightToLeftName))
    return switch self {
    case .notYetInChainOrder: measured.union(Self.fixedCellsNotYetInChainOrder.map(\.name))
    case .canvasDrawnWithoutItsPadding: measured.union(Self.paddedCanvasNames)
    // Padding before the size also gives AndroidX a canvas that measures its padding.
    case .undiagnosed:
      measured.union(
        [false, true].map { ChainCell.paddedCanvas(paddingFirst: true, wrapsDrawing: $0).name })
    case .roundedClipCornerCoverage:
      measured.union(Self.nestedClipsCoveredLessOnUIKit.map(\.name))
    default: measured
    }
  }

  /// The seeded cells of `seeds` and their centred cells, measured to fail alike.
  private static func names(seeds: [Int]) -> Set<String> {
    Set((seeds.map(ChainCell.seed) + centredCells(seeds: seeds)).map(\.name))
  }

  /// The centred cells of the seeds in `seeds` that have one.
  private static func centredCells(seeds: [Int]) -> [ChainCell] {
    seeds.filter { $0 < ChainCell.centredSeedCount }.map(ChainCell.centred)
  }

  private static var paddedCanvasNames: Set<String> {
    Set(
      ChainCell.all.filter {
        if case .paddedCanvas = $0 { true } else { false }
      }.map(\.name))
  }
}

/// Where and how much a listed check differs from its golden, as `writeMeasuredAreas` measured
/// it: a regression pin that another OS's antialiasing keeps but a moved or grown difference fails.
struct ChainMismatchArea: Codable, CustomStringConvertible {
  /// One antialiased pixel: all 406 UIKit areas were the same on the iOS 26.4.1 and 27.2 simulators.
  static let boundsMargin = 1

  /// The mismatched pixels.
  let count: Int
  /// The mismatched pixels next to a pixel that matches (or the frame's edge), up, down, left or
  /// right: what an antialiased edge of the area gains or loses by moving one pixel.
  let perimeter: Int
  /// The first and last mismatched column and frame row, inclusive.
  let left: Int
  let top: Int
  let right: Int
  let bottom: Int

  /// Whether each side is within `boundsMargin` of `pinned`'s and the count within its perimeter.
  func isWithinMargin(of pinned: ChainMismatchArea) -> Bool {
    let sides = [
      (left, pinned.left), (top, pinned.top), (right, pinned.right), (bottom, pinned.bottom),
    ]
    return sides.allSatisfy { abs($0 - $1) <= Self.boundsMargin }
      && abs(count - pinned.count) <= pinned.perimeter
  }

  var description: String {
    "\(count) pixels (perimeter \(perimeter)) in x \(left)...\(right), y \(top)...\(bottom)"
  }
}

extension ChainMismatchArea {
  /// The area of `mismatches`; nil when there are none.
  init?(_ mismatches: [ChainPixelComparison.Mismatch]) {
    let columns = mismatches.map(\.x)
    let rows = mismatches.map(\.y)
    guard let left = columns.min(), let right = columns.max(), let top = rows.min(),
      let bottom = rows.max()
    else { return nil }

    let positions = Set(mismatches.map { SIMD2(x: $0.x, y: $0.y) })
    let sideSteps = [SIMD2(x: 1, y: 0), SIMD2(x: -1, y: 0), SIMD2(x: 0, y: 1), SIMD2(x: 0, y: -1)]
    let perimeter = positions.count(where: { position in
      sideSteps.contains { !positions.contains(position &+ $0) }
    })
    self.init(
      count: mismatches.count, perimeter: perimeter, left: left, top: top, right: right,
      bottom: bottom)
  }
}

/// The areas of this platform's listed checks.
struct ChainMeasuredAreas: Codable {
  /// By check name, `-rtl` for a right-to-left check.
  let cells: [String: ChainMismatchArea]

  /// This platform's file, relative to the test fixtures.
  static let fixturePath = Result {
    #if canImport(UIKit)
      let platform = "uikit"
    #else
      let platform = "appkit"
    #endif
    let goldensDirectory = try ChainGoldenNames.shared.get().goldensDirectory
    return "\(goldensDirectory)/known-issue-areas-\(platform).json"
  }

  /// This platform's file, decoded once.
  static let onThisPlatform = Result {
    try JSONDecoder().decode(Self.self, from: NativeTestFixtures.data(fixturePath.get()))
  }
}
