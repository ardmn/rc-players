import Foundation

/// A pre-existing difference from AndroidX, tracked separately, that some generator cells still
/// show. A failing cell is listed under each cause its document has (a border, a canvas that
/// reads its own size, padding past a size); a failing cell with none of them is not yet in chain
/// order.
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
  /// The native hosts fold the modifier chain; AndroidX applies each modifier in order
  /// (ComponentModifiers.java:148-191 at eea249910d72). Each fix removes the cells it fixes.
  case notYetInChainOrder

  var description: String {
    switch self {
    case .borderStrokedInside: "border stroked inside the edge, AndroidX centres it"
    case .canvasMeasuredBeforeChildren: "AppKit measures a canvas before its children"
    case .negativeContentBox: "padding past the size moves the children"
    case .borderNotPainted: "UIKit paints no border"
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
  private static let appKitIndices: [ChainKnownIssue: (seeds: [Int], centred: [Int])] = [
    .borderStrokedInside: (
      seeds: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20, 21, 23, 26, 27, 30, 31, 32, 33, 34, 35,
        38, 46, 51, 52, 54, 55, 56, 59, 61, 62, 64, 66, 67, 70, 72, 73, 74, 76, 78, 80, 81, 82, 84,
        85, 87, 88, 89, 91, 92, 93, 95, 97, 101, 103, 107, 109, 110, 111, 112, 114, 115, 117, 119,
        120, 122, 123, 124, 126, 127, 128, 131, 132, 134, 135, 137, 138, 139, 140, 141, 142, 144,
        145, 147, 155, 156, 157, 159, 165, 167, 170, 171, 172, 175, 179, 181, 182, 183, 184, 185,
        187, 188, 189, 191, 192, 193, 194, 195, 196, 197, 198, 202, 203, 204, 205, 206, 207, 208,
        211, 212, 214, 217, 218, 222, 224, 225, 227, 229, 231, 234, 235, 236, 237, 240, 242, 244,
        248, 249, 250, 251, 252, 253, 254, 256, 257, 260, 261, 262, 265, 268, 269, 270, 271, 272,
        274, 275, 278, 279, 281, 282, 283, 284, 285, 287, 290, 291, 292, 293, 294, 295, 298, 299,
        300, 301, 303, 304, 306, 307, 310, 315, 316, 317, 319,
      ],
      centred: [
        4, 5, 6, 7, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20, 21, 23, 26, 27, 30, 31, 32, 33, 34, 35,
        38,
      ]
    ),
    .canvasMeasuredBeforeChildren: (
      seeds: [
        0, 3, 7, 8, 14, 15, 16, 19, 20, 22, 25, 30, 31, 32, 34, 35, 38, 39, 44, 52, 53, 54, 57, 58,
        66, 67, 72, 73, 81, 83, 87, 90, 91, 97, 99, 101, 103, 106, 109, 110, 111, 113, 115, 118,
        124, 125, 127, 129, 131, 132, 133, 134, 135, 136, 137, 138, 141, 147, 154, 157, 158, 159,
        162, 166, 168, 171, 177, 181, 182, 183, 184, 186, 188, 189, 191, 194, 195, 197, 199, 201,
        203, 208, 209, 210, 212, 218, 225, 227, 229, 231, 234, 241, 242, 245, 253, 256, 262, 264,
        265, 270, 271, 274, 278, 279, 280, 282, 284, 285, 290, 291, 293, 295, 304, 307, 310, 311,
        315, 319,
      ],
      centred: [
        0, 3, 7, 8, 14, 15, 16, 19, 20, 22, 25, 30, 31, 32, 34, 35, 38, 39,
      ]
    ),
    .negativeContentBox: (
      seeds: [
        5, 11, 15, 23, 31, 55, 56, 62, 64, 67, 69, 76, 78, 83, 90, 91, 112, 115, 116, 122, 134, 135,
        136, 139, 145, 147, 154, 155, 157, 171, 176, 201, 202, 212, 220, 226, 246, 248, 260, 269,
        271, 301, 312, 313, 314,
      ],
      centred: [
        5, 11, 15, 23, 31,
      ]
    ),
    .notYetInChainOrder: (
      seeds: [
        1, 2, 10, 24, 28, 29, 37, 40, 41, 42, 45, 47, 48, 49, 50, 60, 63, 71, 75, 79, 86, 94, 96,
        98, 102, 104, 105, 108, 121, 130, 143, 148, 149, 150, 151, 152, 153, 160, 161, 163, 164,
        169, 173, 174, 178, 190, 213, 215, 216, 219, 221, 223, 228, 230, 232, 238, 239, 243, 247,
        258, 259, 263, 266, 267, 273, 277, 286, 288, 289, 296, 297, 302, 305, 308, 309, 318,
      ],
      centred: [
        1, 2, 10, 24, 28, 29, 37,
      ]
    ),
  ]
  /// UIKit's failing seeded and centred cells by cause, the same in both directions.
  private static let uikitIndices: [ChainKnownIssue: (seeds: [Int], centred: [Int])] = [
    .borderNotPainted: (
      seeds: [
        4, 5, 6, 8, 9, 12, 13, 15, 16, 17, 18, 19, 20, 21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38,
        46, 51, 52, 54, 55, 56, 59, 61, 62, 64, 66, 67, 70, 72, 73, 74, 78, 80, 81, 82, 84, 85, 87,
        88, 89, 91, 92, 93, 95, 97, 101, 103, 107, 109, 110, 111, 112, 114, 115, 117, 119, 120, 122,
        123, 124, 126, 127, 128, 131, 132, 134, 135, 137, 138, 139, 140, 141, 142, 144, 146, 147,
        155, 156, 157, 159, 165, 167, 170, 171, 172, 175, 179, 181, 182, 183, 184, 185, 187, 188,
        189, 191, 192, 193, 194, 195, 196, 197, 198, 202, 203, 204, 205, 206, 207, 208, 211, 212,
        214, 217, 218, 222, 224, 225, 227, 229, 234, 235, 236, 237, 240, 242, 244, 248, 249, 250,
        252, 253, 254, 256, 257, 260, 261, 262, 265, 268, 269, 270, 271, 272, 274, 275, 278, 279,
        281, 282, 283, 284, 285, 287, 290, 291, 292, 293, 294, 295, 298, 299, 300, 301, 303, 304,
        306, 307, 310, 315, 316, 317, 319,
      ],
      centred: [
        4, 5, 6, 9, 12, 13, 15, 16, 17, 18, 19, 20, 21, 23, 26, 27, 30, 31, 32, 33, 34, 35, 38,
      ]
    ),
    .negativeContentBox: (
      seeds: [
        5, 11, 15, 23, 31, 55, 56, 62, 64, 67, 69, 78, 83, 90, 91, 112, 115, 116, 122, 134, 135,
        139, 147, 154, 155, 157, 171, 176, 200, 201, 202, 212, 220, 226, 246, 248, 260, 269, 271,
        301, 312, 313, 314,
      ],
      centred: [
        5, 11, 15, 23, 31,
      ]
    ),
    .notYetInChainOrder: (
      seeds: [
        0, 1, 2, 3, 10, 14, 22, 24, 25, 28, 29, 37, 39, 40, 41, 42, 44, 45, 47, 48, 49, 50, 53, 57,
        58, 60, 63, 71, 75, 77, 79, 86, 94, 96, 98, 99, 102, 104, 105, 106, 108, 113, 118, 121, 125,
        130, 133, 143, 148, 149, 150, 151, 152, 153, 158, 160, 161, 162, 163, 164, 166, 168, 169,
        173, 174, 177, 178, 186, 190, 199, 209, 210, 213, 215, 216, 219, 221, 223, 228, 230, 232,
        238, 239, 241, 243, 245, 247, 258, 259, 263, 264, 266, 267, 273, 277, 280, 286, 288, 289,
        296, 297, 302, 305, 308, 309, 311, 318,
      ],
      centred: [
        0, 1, 2, 3, 10, 14, 22, 24, 25, 28, 29, 37, 39,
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

/// The most pixels each listed cell may differ from its golden on this platform, as
/// `writeMeasuredCeilings` measured them: a listed cell that gets worse fails, one that improves
/// passes. A regression bound, not an expected value; the expected pixels stay AndroidX's.
enum ChainMismatchCeilings {
  /// Ceilings by cell name, `-rtl` for a right-to-left check.
  static func load() throws -> [String: Int] {
    #if canImport(UIKit)
      let platform = "uikit"
    #else
      let platform = "appkit"
    #endif
    let path = "\(ChainGoldenManifest.directory)/known-issue-ceilings-\(platform).json"
    return try JSONDecoder().decode([String: Int].self, from: NativeTestFixtures.data(path))
  }
}
