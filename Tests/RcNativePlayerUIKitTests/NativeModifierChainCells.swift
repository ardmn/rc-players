import CryptoKit
import Foundation
import ImageIO
import Testing

@testable import RcNativePlayerCore

/// A test cell: a seeded document, its centred twin, or a fixed document.
enum ChainCell: Sendable, Equatable {
  /// A generated document whose boxes place their children at the start and top.
  case seed(Int)
  /// The same seed with every box centring its children, which a right-to-left host must paint
  /// the same, as AndroidX lays out without a direction.
  case centred(Int)
  /// A column taller than 16,384 points under `padding(8).roundedClip(4)`, in a document of its
  /// height.
  case tallInsetClip
  /// The same column moved up by a negative top padding, so that the rows past 16,384 points
  /// lie in a short document.
  case tallInsetClipShiftedUp
  /// A canvas with a 100×60 size and padding 10 (written before or after the size), drawing a
  /// rect of its own component width and height, its drawing in `CanvasContent` or not.
  case paddedCanvas(paddingFirst: Bool, wrapsDrawing: Bool)
  /// An image with padding 10 around its bitmap's own size, or with a 40×30 size and padding 10
  /// written before or after it.
  case paddedImage(ChainImageSizing)
  /// A 40×20 text with padding 6 and a blue background, the padding written first or last.
  case decoratedText(paddingFirst: Bool)
  /// A box with `padding(6)` and `outer`'s clip around a blue box that fills its content and clips
  /// again as `inner` says: the compact buttons' Box and Row.
  case nestedClip(outer: ChainOuterClip = .rounded, inner: ChainInnerClip)

  static let seedCount = 320
  static let centredSeedCount = 40
  /// Every cell with a golden.
  static let all: [ChainCell] =
    (0..<seedCount).map(ChainCell.seed) + (0..<centredSeedCount).map(ChainCell.centred)
    + [.tallInsetClip, .tallInsetClipShiftedUp]
    + [false, true].flatMap { paddingFirst in
      [false, true].map { ChainCell.paddedCanvas(paddingFirst: paddingFirst, wrapsDrawing: $0) }
    }
    + ChainImageSizing.allCases.map(ChainCell.paddedImage)
    + [false, true].map(ChainCell.decoratedText)
    + ChainInnerClip.allCases.map { ChainCell.nestedClip(inner: $0) }
    + [ChainOuterClip.smallerRadius, .none].map {
      ChainCell.nestedClip(outer: $0, inner: .sameShape)
    }

  /// The golden's file name, without extension.
  var name: String {
    switch self {
    case .seed(let seed): String(format: "seed-%03d", seed)
    case .centred(let seed): String(format: "centred-%03d", seed)
    case .tallInsetClip: "tall-inset-clip"
    case .tallInsetClipShiftedUp: "tall-inset-clip-shifted-up"
    case .paddedCanvas(let paddingFirst, let wrapsDrawing):
      "padded-canvas-\(paddingFirst ? "padding-then-size" : "size-then-padding")"
        + (wrapsDrawing ? "-canvas-content" : "")
    case .paddedImage(let sizing): "padded-image-\(sizing.rawValue)"
    case .decoratedText(let paddingFirst):
      "text-\(paddingFirst ? "padding-then-background" : "background-then-padding")"
    case .nestedClip(.rounded, let inner): "nested-clip-\(inner.rawValue)"
    case .nestedClip(let outer, let inner): "nested-clip-outer-\(outer.rawValue)-\(inner.rawValue)"
    }
  }

  /// The tall column: rows of `tallRowHeight` alternating colours, inside an 8-point padding.
  static let tallRowCount = 300
  static let tallRowHeight: Float = 70
  static let tallRowWidth: Float = 24
  static let tallInset: Float = 8
  static let tallClipRadius: Float = 4
  static let tallRowColors: [ModifierChainDocument.Color] = [.green, .blue]
  /// The largest texture side Core Animation and Metal draw (16,384).
  static let textureLimit = 16_384
  /// Rows the golden keeps above and below the texture limit: enough to show both sides of it.
  static let tallGoldenRowsAboveLimit = 128
  static let tallGoldenRowsBelowLimit = 384
  /// The golden keeps only these rows of the tall document, across the texture limit.
  static let tallGoldenRows =
    (textureLimit - tallGoldenRowsAboveLimit)..<(textureLimit + tallGoldenRowsBelowLimit)
  /// The shifted cell moves the column up by `tallShift`, so its row 16,000 is the document's
  /// row 0 and the texture limit falls at row `shiftedLimitRow`, mid-document.
  static let shiftedLimitRow = 384
  static let tallShift = Float(textureLimit - shiftedLimitRow)
  static let shiftedTallHeight = 2 * shiftedLimitRow

  static let paddedCanvasGeometry: (width: Float, height: Float, padding: Float) = (
    width: 100, height: 60, padding: 10
  )
  static let paddedImageGeometry: (width: Float, height: Float, padding: Float) = (
    width: 40, height: 30, padding: 10
  )
  static let decoratedTextGeometry: (width: Float, height: Float, padding: Float) = (
    width: 40, height: 20, padding: 6
  )
  static let decoratedTextBackground = ChainNode.textColor
  /// The nested-clip cells' content colour: no red, so its coverage reads off the red channel.
  static let nestedClipContentColor = ModifierChainDocument.Color.blue
  static let nestedClipGeometry: (width: Float, height: Float, padding: Float, radius: Float) = (
    width: 60, height: 40, padding: 6, radius: 12
  )
  /// The side of the documents holding one image or text, room for its padded box.
  static let singleComponentDocumentSide = 80
  static let paddedCanvasMarkColor = ModifierChainDocument.Color.blue
  static let paddedCanvasRectColor = ModifierChainDocument.Color.yellow

  var document: ChainDocument {
    switch self {
    case .seed(let seed):
      var generator = ChainGenerator(seed: seed)
      return generator.document(
        horizontal: NativeSwiftPositioning.start, vertical: NativeSwiftPositioning.top)
    case .centred(let seed):
      var generator = ChainGenerator(seed: seed)
      return generator.document(
        horizontal: NativeSwiftPositioning.center, vertical: NativeSwiftPositioning.center)
    case .tallInsetClip, .tallInsetClipShiftedUp:
      let firstRowID = 2_000
      let rows = (0..<Self.tallRowCount).map { index in
        ChainNode.box(
          componentID: firstRowID + index,
          modifiers: [
            .width(Self.tallRowWidth), .height(Self.tallRowHeight),
            .background(Self.tallRowColors[index % Self.tallRowColors.count]),
          ], children: [])
      }
      let shift: [ModifierChainDocument.Modifier] =
        self == .tallInsetClipShiftedUp ? [.padding(top: -Self.tallShift)] : []
      let column = ChainNode.column(
        componentID: ChainGenerator.firstID,
        modifiers: shift + [.padding(Self.tallInset), .roundedClip(radius: Self.tallClipRadius)],
        children: rows)
      let insets = 2 * Self.tallInset
      let columnHeight = Int(Float(Self.tallRowCount) * Self.tallRowHeight + insets)
      return ChainDocument(
        width: Int(Self.tallRowWidth + insets),
        height: self == .tallInsetClipShiftedUp ? Self.shiftedTallHeight : columnHeight,
        horizontal: NativeSwiftPositioning.start, vertical: NativeSwiftPositioning.top,
        children: [column])
    case .paddedCanvas(let paddingFirst, let wrapsDrawing):
      let size: [ModifierChainDocument.Modifier] = [
        .width(Self.paddedCanvasGeometry.width), .height(Self.paddedCanvasGeometry.height),
      ]
      let padding = ModifierChainDocument.Modifier.padding(Self.paddedCanvasGeometry.padding)
      let canvas = ChainNode.canvas(
        componentID: ChainGenerator.firstID,
        modifiers: paddingFirst ? [padding] + size : size + [padding],
        wrapsDrawing: wrapsDrawing, sizedRectColor: Self.paddedCanvasRectColor,
        markColor: Self.paddedCanvasMarkColor)
      // Room for the padding on both sides, and as much again, so a canvas painted past its
      // padding still shows in the frame.
      let paddingOnBothSides = 2 * Self.paddedCanvasGeometry.padding
      let documentSide = Int(Self.paddedCanvasGeometry.width + 2 * paddingOnBothSides)
      return ChainDocument(
        width: documentSide, height: documentSide, horizontal: NativeSwiftPositioning.start,
        vertical: NativeSwiftPositioning.top, children: [canvas])
    case .paddedImage(let sizing):
      let geometry = Self.paddedImageGeometry
      let size: [ModifierChainDocument.Modifier] = [
        .width(geometry.width), .height(geometry.height),
      ]
      let padding = ModifierChainDocument.Modifier.padding(geometry.padding)
      let modifiers: [ModifierChainDocument.Modifier] =
        switch sizing {
        case .bitmapSize: [padding]
        case .paddingThenSize: [padding] + size
        case .sizeThenPadding: size + [padding]
        }
      return Self.singleComponentDocument(
        .image(componentID: ChainGenerator.firstID, modifiers: modifiers))
    case .decoratedText(let paddingFirst):
      let geometry = Self.decoratedTextGeometry
      let padding = ModifierChainDocument.Modifier.padding(geometry.padding)
      let background = ModifierChainDocument.Modifier.background(Self.decoratedTextBackground)
      let decoration = paddingFirst ? [padding, background] : [background, padding]
      return Self.singleComponentDocument(
        .text(
          componentID: ChainGenerator.firstID,
          modifiers: decoration + [.width(geometry.width), .height(geometry.height)]))
    case .nestedClip(let outer, let inner):
      return Self.nestedClipDocument(
        outerClip: outer.clip(radius: Self.nestedClipGeometry.radius), inner: inner)
    }
  }

  /// A nested-clip cell's document with the box's clip `outerClip`.
  private static func nestedClipDocument(
    outerClip: [ModifierChainDocument.Modifier], inner: ChainInnerClip
  ) -> ChainDocument {
    let geometry = Self.nestedClipGeometry
    let contentHeight = geometry.height - 2 * geometry.padding
    let contentSize: [ModifierChainDocument.Modifier] = [
      .width(geometry.width - 2 * geometry.padding), .height(contentHeight),
    ]
    let content = ChainNode.box(
      componentID: ChainGenerator.firstID + ChainGenerator.idStep,
      modifiers: contentSize
        + inner.clip(enclosingRadius: geometry.radius, contentHeight: contentHeight)
        + [.background(Self.nestedClipContentColor)],
      children: [])
    return Self.singleComponentDocument(
      .box(
        componentID: ChainGenerator.firstID,
        modifiers: [.width(geometry.width), .height(geometry.height), .padding(geometry.padding)]
          + outerClip, children: [content]))
  }

  private static func singleComponentDocument(_ component: ChainNode) -> ChainDocument {
    ChainDocument(
      width: singleComponentDocumentSide, height: singleComponentDocumentSide,
      horizontal: NativeSwiftPositioning.start, vertical: NativeSwiftPositioning.top,
      children: [component])
  }

  /// The document rows the golden holds, from its first row.
  var goldenRowOffset: Int { self == .tallInsetClip ? Self.tallGoldenRows.lowerBound : 0 }
  var goldenRowCount: Int? { self == .tallInsetClip ? Self.tallGoldenRows.count : nil }
}

/// The clip a nested-clip cell's box cuts its padded content with.
enum ChainOuterClip: String, CaseIterable, Sendable {
  /// `roundedClip(radius)`: the compact buttons' Box.
  case rounded
  /// Half that radius, so a content clipping at the full radius cuts its own corners.
  case smallerRadius = "smaller-radius"
  /// No clip: the content's own clip is the only one.
  case none

  func clip(radius: Float) -> [ModifierChainDocument.Modifier] {
    switch self {
    case .rounded: [.roundedClip(radius: radius)]
    case .smallerRadius: [.roundedClip(radius: radius / 2)]
    case .none: []
    }
  }
}

/// The clip a nested-clip cell's content adds under its box's rounded clip.
enum ChainInnerClip: String, CaseIterable, Sendable {
  /// No clip of its own: the reference for `sameShape`.
  case none
  /// The box's rounded rect again, as the compact buttons' Row clips its Box's inset clip.
  case sameShape = "same-shape"
  /// A pill, half the content's height: a larger radius than the box's.
  case largerRadius = "larger-radius"

  func clip(enclosingRadius: Float, contentHeight: Float) -> [ModifierChainDocument.Modifier] {
    switch self {
    case .none: []
    case .sameShape: [.roundedClip(radius: enclosingRadius)]
    case .largerRadius: [.roundedClip(radius: contentHeight / 2)]
    }
  }
}

/// How a padded image cell sizes its image.
enum ChainImageSizing: String, CaseIterable, Sendable {
  /// No size modifier: the bitmap's own size.
  case bitmapSize = "bitmap-size"
  case paddingThenSize = "padding-then-size"
  case sizeThenPadding = "size-then-padding"
}

/// `Fixtures/androidx-chain-goldens/manifest.json`, written by
/// `scripts/modifier-chain-androidx-goldens/generate_goldens.py`.
struct ChainGoldenManifest: Decodable {
  struct Entry: Decodable {
    let sha256: String
    /// The document row the golden's first row shows.
    let rowOffset: Int
  }

  let documents: [String: Entry]

  static let directory = "androidx-chain-goldens"

  /// The manifest, decoded once.
  static let shared = Result { try load() }

  private static func load() throws -> ChainGoldenManifest {
    try JSONDecoder().decode(
      ChainGoldenManifest.self, from: NativeTestFixtures.data("\(directory)/manifest.json"))
  }

  /// `cell`'s entry, refused when the cell has no golden, or its golden was painted from another
  /// document or holds other rows than the cell names.
  func entry(for cell: ChainCell) throws -> Entry {
    let entry = try #require(
      documents[cell.name], "no golden for \(cell.name): regenerate the goldens")
    let hash = Self.hex(SHA256.hash(data: cell.document.wireBytes))
    try #require(
      entry.sha256 == hash,
      "the golden for \(cell.name) is stale (the generator changed): regenerate the goldens")
    try #require(
      entry.rowOffset == cell.goldenRowOffset,
      "the golden for \(cell.name) starts at another row: regenerate the goldens")
    if let rowCount = cell.goldenRowCount {
      let png = try NativeTestFixtures.data("\(Self.directory)/\(cell.name).png")
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      let golden = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      try #require(
        golden.height == rowCount,
        "the golden for \(cell.name) holds another number of rows: regenerate the goldens")
    }

    return entry
  }

  /// `bytes` as lowercase hexadecimal, two digits per byte.
  static func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }
}
