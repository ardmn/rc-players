/// A pre-existing difference from AndroidX, tracked separately, that some generator cells still
/// show; each cell listed here was attributed to its causes by fixing them experimentally.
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
  /// The native hosts fold the modifier chain (the last padding wins, one background, border and
  /// clip per box, leaves and canvases ignore their padding) where AndroidX applies each modifier
  /// in order (ComponentModifiers.java:148-191 at eea249910d72). The pull requests that apply the
  /// chain in order each remove the cells they fix, and the last one deletes this case.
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

  /// The centred cells whose chain has a `border` modifier.
  private static let centredCellsWithABorder = [0, 3, 30, 31, 33, 36]
  /// The centred cell whose canvas the AppKit host measures as the whole document.
  private static let centredCellsMeasuringACanvas = [4]
  /// Seeded cells whose AppKit pixels change when the border is stroked centred on the edge.
  private static let appKitSeedsWithAnInsideBorder = [
    0, 31, 36, 46, 47, 48, 64, 111, 121, 127, 137, 145, 158, 160, 164, 168, 170, 176, 193, 197,
    213, 225, 228, 232, 240, 244, 250, 254, 274, 280, 285, 289, 295, 310, 316, 317, 319,
  ]
  /// Seeded cells whose AppKit pixels change when a canvas is measured after its children.
  private static let appKitSeedsMeasuringACanvas = [
    4, 43, 46, 67, 84, 143, 148, 181, 184, 188, 189, 191, 195, 207, 208, 214, 229, 233, 254, 262,
    264, 310,
  ]
  /// Seeded cells whose padding exceeds a component's size, on both hosts.
  private static let seedsWithPaddingPastTheSize = [102, 131, 143, 148, 156, 189, 312, 317]
  /// Seeded cells whose UIKit pixels change when the border is painted.
  private static let uikitSeedsWithAnUnpaintedBorder = [
    0, 31, 36, 46, 47, 48, 64, 111, 121, 127, 137, 158, 160, 164, 168, 171, 176, 197, 213, 225,
    228, 232, 240, 244, 250, 254, 257, 258, 270, 280, 285, 289, 295, 310, 316, 317, 319,
  ]

  /// Seeded cells AppKit does not paint in chain order yet.
  private static let appKitSeedsNotYetInChainOrder = [
    1, 2, 3, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
    30, 32, 33, 34, 35, 37, 38, 39, 40, 41, 42, 44, 45, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59,
    60, 61, 62, 63, 65, 66, 69, 70, 71, 73, 74, 76, 77, 79, 80, 81, 83, 85, 86, 87, 88, 89, 90, 93,
    95, 96, 97, 98, 99, 100, 101, 103, 104, 105, 106, 107, 108, 109, 110, 112, 113, 114, 115, 116,
    117, 118, 119, 120, 122, 123, 124, 125, 126, 128, 129, 130, 132, 133, 134, 135, 136, 138, 139,
    140, 141, 142, 144, 146, 147, 149, 150, 151, 152, 153, 154, 155, 157, 159, 161, 162, 163, 165,
    166, 167, 169, 171, 172, 173, 174, 175, 177, 178, 179, 180, 182, 183, 185, 186, 187, 190, 192,
    194, 198, 199, 200, 201, 202, 203, 204, 205, 206, 209, 210, 211, 212, 215, 216, 217, 218, 219,
    220, 221, 222, 223, 224, 226, 227, 230, 231, 234, 235, 236, 237, 238, 239, 241, 242, 245, 246,
    247, 248, 249, 252, 255, 256, 257, 258, 259, 261, 265, 266, 267, 268, 269, 270, 271, 272, 273,
    275, 276, 277, 278, 279, 281, 282, 283, 284, 286, 288, 290, 291, 292, 293, 294, 296, 297, 298,
    299, 300, 301, 303, 304, 305, 306, 307, 308, 309, 311, 313, 314, 315, 318,
  ]
  /// Seeded cells UIKit does not paint in chain order yet.
  private static let uikitSeedsNotYetInChainOrder = [
    1, 2, 4, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
    30, 32, 34, 35, 37, 38, 39, 40, 41, 43, 44, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61,
    62, 63, 65, 66, 67, 69, 70, 71, 73, 74, 76, 77, 79, 80, 81, 83, 84, 85, 86, 87, 88, 89, 90, 93,
    95, 96, 98, 99, 100, 101, 103, 104, 105, 106, 107, 108, 109, 110, 112, 114, 115, 116, 117, 118,
    119, 120, 122, 123, 124, 125, 126, 128, 129, 130, 132, 133, 134, 135, 136, 138, 139, 140, 141,
    142, 144, 145, 146, 147, 149, 150, 151, 152, 153, 154, 157, 159, 161, 162, 163, 165, 166, 167,
    169, 170, 172, 173, 174, 175, 177, 178, 179, 181, 182, 183, 184, 185, 186, 187, 188, 190, 191,
    192, 193, 194, 195, 198, 200, 201, 202, 204, 205, 206, 207, 208, 209, 210, 211, 212, 214, 215,
    216, 217, 218, 219, 220, 221, 222, 223, 224, 226, 227, 229, 230, 231, 233, 234, 235, 236, 238,
    239, 241, 242, 245, 246, 247, 248, 249, 252, 255, 256, 259, 261, 262, 264, 265, 266, 267, 268,
    269, 271, 272, 273, 274, 275, 276, 277, 278, 279, 281, 282, 283, 284, 286, 287, 288, 290, 291,
    292, 293, 294, 297, 298, 300, 301, 303, 304, 305, 306, 307, 308, 309, 311, 313, 314, 315, 318,
  ]
  /// Centred cells AppKit does not paint in chain order yet.
  private static let appKitCentredCellsNotYetInChainOrder = [
    1, 2, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 24, 25, 26, 27, 28, 29, 32,
    34, 35, 37, 38, 39,
  ]
  /// Centred cells UIKit does not paint in chain order yet, in both directions.
  private static let uikitCentredCellsNotYetInChainOrder = [
    1, 2, 4, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
    32, 34, 35, 37, 38, 39,
  ]
  /// Fixed cells neither host paints in chain order yet: an inset clip, a padded image and a
  /// padded text.
  private static let fixedCellsNotYetInChainOrder: [ChainCell] =
    [.nestedClip(inner: .none), .tallInsetClipShiftedUp]
    + ChainImageSizing.allCases.map(ChainCell.paddedImage)
    + [false, true].map(ChainCell.decoratedText)

  private var appKitCells: Set<String> {
    switch self {
    case .borderStrokedInside:
      Self.names(centred: Self.centredCellsWithABorder)
        .union(Self.names(seeds: Self.appKitSeedsWithAnInsideBorder))
    case .canvasMeasuredBeforeChildren:
      Self.names(centred: Self.centredCellsMeasuringACanvas).union(Self.paddedCanvasNames)
        .union(Self.names(seeds: Self.appKitSeedsMeasuringACanvas))
    case .negativeContentBox: Self.names(seeds: Self.seedsWithPaddingPastTheSize)
    case .borderNotPainted: []
    case .notYetInChainOrder:
      Self.names(centred: Self.appKitCentredCellsNotYetInChainOrder)
        .union(Self.names(seeds: Self.appKitSeedsNotYetInChainOrder))
        .union(Self.fixedCellsNotYetInChainOrder.map(\.name))
    }
  }

  private var uikitCells: Set<String> {
    switch self {
    case .borderStrokedInside: []
    case .canvasMeasuredBeforeChildren: []
    case .negativeContentBox: Self.names(seeds: Self.seedsWithPaddingPastTheSize)
    case .borderNotPainted:
      Self.namesInBothDirections(centred: Self.centredCellsWithABorder)
        .union(Self.names(seeds: Self.uikitSeedsWithAnUnpaintedBorder))
    case .notYetInChainOrder:
      Self.namesInBothDirections(centred: Self.uikitCentredCellsNotYetInChainOrder)
        .union(Self.names(seeds: Self.uikitSeedsNotYetInChainOrder))
        .union(Self.fixedCellsNotYetInChainOrder.map(\.name)).union(Self.paddedCanvasNames)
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
