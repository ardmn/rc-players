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

  var description: String {
    switch self {
    case .borderStrokedInside: "border stroked inside the edge, AndroidX centres it"
    case .canvasMeasuredBeforeChildren: "AppKit measures a canvas before its children"
    case .negativeContentBox: "padding past the size moves the children"
    case .borderNotPainted: "UIKit paints no border"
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
