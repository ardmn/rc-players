import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// SplitMix64 (Steele, Lea and Flood, "Fast splittable pseudorandom number generators", 2014), with
/// its own range and shuffle arithmetic, so a seed builds the same document on every platform and
/// Swift version and the AndroidX goldens stay valid.
struct SplitMix64 {
  private var state: UInt64

  /// The paper's state increment, 2^64 divided by the golden ratio.
  private static let goldenGamma: UInt64 = 0x9E37_79B9_7F4A_7C15
  /// The paper's finalizer (its `mix64`): three xor-shifts and two multipliers.
  private static let mixShifts: (first: UInt64, second: UInt64, last: UInt64) = (
    first: 30, second: 27, last: 31
  )
  private static let mixMultipliers: (first: UInt64, second: UInt64) = (
    first: 0xBF58_476D_1CE5_E9B9, second: 0x94D0_49BB_1331_11EB
  )

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= Self.goldenGamma
    var mixed = state
    mixed = (mixed ^ (mixed >> Self.mixShifts.first)) &* Self.mixMultipliers.first
    mixed = (mixed ^ (mixed >> Self.mixShifts.second)) &* Self.mixMultipliers.second
    return mixed ^ (mixed >> Self.mixShifts.last)
  }

  /// A value in `range`; the modulo bias is irrelevant for ranges this small.
  mutating func int(in range: ClosedRange<Int>) -> Int {
    range.lowerBound + Int(next() % UInt64(range.count))
  }

  mutating func float(in range: ClosedRange<Int>) -> Float { Float(int(in: range)) }

  /// True with `percent` percent probability.
  mutating func chance(_ percent: Int) -> Bool { int(in: 0...99) < percent }

  mutating func element<Element>(of elements: [Element]) -> Element {
    elements[int(in: 0...elements.count - 1)]
  }

  /// Fisher–Yates.
  mutating func shuffled<Element>(_ elements: [Element]) -> [Element] {
    var result = elements
    for index in result.indices.reversed() where index > 0 {
      result.swapAt(index, int(in: 0...index))
    }
    return result
  }
}

/// A component of a generated document, which the wire writer and the failure report both read.
indirect enum ChainNode {
  typealias Modifier = ModifierChainDocument.Modifier
  typealias Color = ModifierChainDocument.Color

  case box(componentID: Int, modifiers: [Modifier], children: [ChainNode])
  /// A `CanvasLayout` that draws `sizedRectColor` over its own component width and height (read
  /// with `ComponentValue`) when set, then a `markSide` square of `markColor` at its local origin.
  case canvas(
    componentID: Int, modifiers: [Modifier], wrapsDrawing: Bool, sizedRectColor: Color?,
    markColor: Color)
  /// A `ColumnLayout` of `children`, which wraps them.
  case column(componentID: Int, modifiers: [Modifier], children: [ChainNode])
  /// An `ImageLayout` stretching the `imageSide` square of `imageColor` over its content box.
  case image(componentID: Int, modifiers: [Modifier])
  /// A `TextLayout` in `textColor`, the background its cells paint behind it, so its glyphs do
  /// not show inside that background: the golden player draws no glyphs.
  case text(componentID: Int, modifiers: [Modifier])

  /// The side of the square every canvas draws at its local origin.
  static let markSide: Float = 10
  /// The bitmap every image shows: its id, side and colour, and its PNG bytes, fixed so the
  /// document's hash does not depend on a platform's PNG encoder.
  static let imageBitmapID = 800
  static let imageSide = 16
  static let imageColor = ModifierChainDocument.Color.red
  static let imagePNG =
    Data(
      base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mP4z8DwnxLMMGrAqAGjBgwXAwAwxP4QisZM5QAAAABJRU5ErkJggg=="
    ) ?? Data()
  /// The string every text shows, its id and its colour.
  static let textID = 801
  static let text = "Hi"
  static let textColor = ModifierChainDocument.Color.blue

  /// Whether this node or one below it matches `isMatch`.
  func contains(where isMatch: (ChainNode) -> Bool) -> Bool {
    switch self {
    case .box(_, _, let children), .column(_, _, let children):
      isMatch(self) || children.contains { $0.contains(where: isMatch) }
    case .canvas, .image, .text: isMatch(self)
    }
  }

  /// One line per component, indented by depth, for failure reports.
  func describe(depth: Int = 0) -> [String] {
    let indent = String(repeating: "  ", count: depth)
    switch self {
    case .box(let componentID, let modifiers, let children):
      return ["\(indent)box \(componentID) \(modifiers.words)"]
        + children.flatMap { $0.describe(depth: depth + 1) }
    case .canvas(
      let componentID, let modifiers, let wrapsDrawing, let sizedRectColor, let markColor):
      let sized = sizedRectColor.map { ", rect(0, 0, componentWidth, componentHeight) \($0)" } ?? ""
      let wrapper = wrapsDrawing ? "CanvasContent" : "LayoutContent"
      return [
        "\(indent)canvas \(componentID) \(modifiers.words) in \(wrapper)\(sized), "
          + "rect(0, 0, \(Int(Self.markSide)), \(Int(Self.markSide))) \(markColor)"
      ]
    case .column(let componentID, let modifiers, let children):
      return ["\(indent)column \(componentID) \(modifiers.words) of \(children.count) children"]
    case .image(let componentID, let modifiers):
      return ["\(indent)image \(componentID) \(modifiers.words), \(Self.imageColor) bitmap"]
    case .text(let componentID, let modifiers):
      return ["\(indent)text \(componentID) \(modifiers.words) in \(Self.textColor)"]
    }
  }
}

/// A generated document: its wire bytes, its size and its component tree.
struct ChainDocument {
  let width: Int
  let height: Int
  let root: ChainNode
  let wireBytes: Data

  /// The id of the root box under `RootLayoutComponent`.
  static let rootBoxID = 2
  /// Float ids the canvases' `ComponentValue`s write: two per canvas from here.
  static let firstComponentValueID = 900

  /// A `width`×`height` document whose root box, of that size with a white background, places
  /// `children` at `horizontal` and `vertical`.
  init(width: Int, height: Int, horizontal: Int, vertical: Int, children: [ChainNode]) {
    let root = ChainNode.box(
      componentID: Self.rootBoxID,
      modifiers: [.width(Float(width)), .height(Float(height)), .background(.white)],
      children: children)
    let wire = NativeTestWire()
    wire.header(width: width, height: height)
    if root.contains(where: { if case .image = $0 { true } else { false } }) {
      wire.inlinePNG(
        id: ChainNode.imageBitmapID, ChainNode.imagePNG, width: ChainNode.imageSide,
        height: ChainNode.imageSide)
    }
    if root.contains(where: { if case .text = $0 { true } else { false } }) {
      wire.u8(NativeSwiftWireOpcode.dataText).int(ChainNode.textID).utf8(ChainNode.text)
    }
    wire.beginRoot()
    var nextValueID = Self.firstComponentValueID
    Self.write(
      root, to: wire, horizontal: horizontal, vertical: vertical, nextValueID: &nextValueID)
    wire.end()
    self.width = width
    self.height = height
    self.root = root
    self.wireBytes = wire.data
  }

  var description: String { root.describe().joined(separator: "\n") }

  private static func write(
    _ node: ChainNode, to wire: NativeTestWire, horizontal: Int, vertical: Int,
    nextValueID: inout Int
  ) {
    typealias Op = NativeSwiftWireOpcode
    switch node {
    case .box(let componentID, let modifiers, let children):
      // A leaf has no content wrapper, so the tall column's hundreds of rows need no wrapper ids.
      wire.box(
        componentID, modifiers, wrapsContent: !children.isEmpty, horizontal: horizontal,
        vertical: vertical
      ) {
        for child in children {
          write(
            child, to: wire, horizontal: horizontal, vertical: vertical, nextValueID: &nextValueID)
        }
      }
    case .column(let componentID, let modifiers, let children):
      wire.u8(Op.layoutColumn).int(componentID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      for modifier in modifiers { wire.modifier(modifier) }
      wire.u8(Op.layoutContent).int(componentID + ModifierChainDocument.contentIDOffset)
      for child in children {
        write(
          child, to: wire, horizontal: horizontal, vertical: vertical, nextValueID: &nextValueID)
      }
      wire.end(2)
    case .canvas(
      let componentID, let modifiers, let wrapsDrawing, let sizedRectColor, let markColor):
      wire.u8(Op.layoutCanvas).int(componentID).int(NativeTestWire.noAnimationID)
      for modifier in modifiers { wire.modifier(modifier) }
      let contentID = componentID + ModifierChainDocument.contentIDOffset
      wire.u8(Op.layoutContent).int(contentID)
      if wrapsDrawing { wire.u8(Op.layoutCanvasContent).int(contentID + 1) }
      if let sizedRectColor {
        let (widthID, heightID) = (nextValueID, nextValueID + 1)
        nextValueID += 2
        wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width).int(componentID)
          .int(widthID)
        wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.height).int(componentID)
          .int(heightID)
        paintColor(sizedRectColor, wire)
        wire.u8(Op.drawRect).float(0).float(0)
          .int(NativeTestWire.reference(widthID)).int(NativeTestWire.reference(heightID))
      }
      paintColor(markColor, wire)
      wire.u8(Op.drawRect).float(0).float(0).float(ChainNode.markSide).float(ChainNode.markSide)
      wire.end(wrapsDrawing ? 3 : 2)
    case .image(let componentID, let modifiers):
      wire.u8(Op.layoutImage).int(componentID).int(NativeTestWire.noAnimationID)
        .int(ChainNode.imageBitmapID).int(NativeSwiftImageScaleType.fillBounds).float(1)
      for modifier in modifiers { wire.modifier(modifier) }
      wire.end()
    case .text(let componentID, let modifiers):
      wire.textLayout(componentID, textID: ChainNode.textID, argb: opaqueARGB(ChainNode.textColor))
      for modifier in modifiers { wire.modifier(modifier) }
      wire.end()
    }
  }

  /// A `PaintData` that sets only the colour, opaque.
  private static func paintColor(_ color: ChainNode.Color, _ wire: NativeTestWire) {
    wire.u8(NativeSwiftWireOpcode.paintValues).int(2).int(NativeSwiftPaintCommand.color)
      .int(Int(Int32(bitPattern: opaqueARGB(color))))
  }

  private static func opaqueARGB(_ color: ChainNode.Color) -> UInt32 {
    NativeSwiftColorMath.argbColor(
      alpha: 1, red: color.channels[0], green: color.channels[1], blue: color.channels[2])
  }
}

/// Builds a random document from a seed: 1–3 nested boxes, each with a random modifier chain in
/// random order, and leaves that are coloured boxes or canvases.
struct ChainGenerator {
  typealias Modifier = ModifierChainDocument.Modifier

  /// Six saturated colours that differ by a full channel from each other and from white.
  static let palette: [ModifierChainDocument.Color] = [
    .red, .blue, .green, .cyan, .magenta, .yellow,
  ]
  static let documentSides = 60...120
  static let nestingDepths = 1...3
  static let boxSides = 10...70
  static let leafSides = 6...40
  static let canvasSides = 12...60
  static let paddings = 0...12
  static let negativePaddings = -8...0
  static let borderWidths = 1...4
  static let cornerRadii = 2...16
  static let asymmetricCornerRadii = 0...16
  /// Percent chances of each optional part: they set the documents' mix, and changing one changes
  /// every seed's document and golden.
  static let boxSizeChance = 85
  static let canvasSizeChance = 100
  static let leadingLeafChance = 40
  static let trailingChildChance = 25
  static let canvasChance = 50
  static let leafPaddingChance = 30
  static let sizedRectChance = 50
  static let wrapsDrawingChance = 50
  static let borderChance = 30
  static let clipRectChance = 30
  static let roundedClipChance = 40
  static let negativePaddingChance = 20
  static let asymmetricClipChance = 50
  /// Component ids are multiples of 3 from `firstID`; a content wrapper adds `contentIDOffset`
  /// (1 mod 3) and a canvas's drawing wrapper 1 more (2 mod 3), so no wrapper takes a component id.
  static let firstID = 3
  static let idStep = 3

  private var random: SplitMix64
  private var nextID = firstID

  init(seed: Int) { random = SplitMix64(seed: UInt64(seed)) }

  mutating func document(horizontal: Int, vertical: Int) -> ChainDocument {
    let width = random.int(in: Self.documentSides)
    let height = random.int(in: Self.documentSides)
    let depth = random.int(in: Self.nestingDepths)
    return ChainDocument(
      width: width, height: height, horizontal: horizontal, vertical: vertical,
      children: [box(level: 1, depth: depth)])
  }

  private mutating func newID() -> Int {
    defer { nextID += Self.idStep }
    return nextID
  }

  private mutating func box(level: Int, depth: Int) -> ChainNode {
    let componentID = newID()
    let modifiers = chain(
      sizes: Self.boxSides, allowsNegativePadding: true, sizeChance: Self.boxSizeChance)
    var children: [ChainNode] = []
    if random.chance(Self.leadingLeafChance) { children.append(leaf()) }
    children.append(level < depth ? box(level: level + 1, depth: depth) : leafOrCanvas())
    if random.chance(Self.trailingChildChance) { children.append(leafOrCanvas()) }
    return .box(componentID: componentID, modifiers: modifiers, children: children)
  }

  private mutating func leafOrCanvas() -> ChainNode {
    random.chance(Self.canvasChance) ? canvas() : leaf()
  }

  private mutating func leaf() -> ChainNode {
    var modifiers: [Modifier] = [
      .width(random.float(in: Self.leafSides)), .height(random.float(in: Self.leafSides)),
      .background(random.element(of: Self.palette)),
    ]
    if random.chance(Self.leafPaddingChance) {
      modifiers.insert(padding(allowsNegative: false), at: 0)
    }
    return .box(componentID: newID(), modifiers: modifiers, children: [])
  }

  private mutating func canvas() -> ChainNode {
    let componentID = newID()
    let modifiers = chain(
      sizes: Self.canvasSides, allowsNegativePadding: false, sizeChance: Self.canvasSizeChance)
    let sizedRectColor =
      random.chance(Self.sizedRectChance) ? random.element(of: Self.palette) : nil
    return .canvas(
      componentID: componentID, modifiers: modifiers,
      wrapsDrawing: random.chance(Self.wrapsDrawingChance),
      sizedRectColor: sizedRectColor, markColor: random.element(of: Self.palette))
  }

  /// A shuffled chain: exact width and height (each with `sizeChance` percent), up to two
  /// paddings, up to two backgrounds, and sometimes a border, a clip rect and a rounded clip.
  private mutating func chain(
    sizes: ClosedRange<Int>, allowsNegativePadding: Bool, sizeChance: Int
  ) -> [Modifier] {
    var modifiers: [Modifier] = []
    if random.chance(sizeChance) { modifiers.append(.width(random.float(in: sizes))) }
    if random.chance(sizeChance) { modifiers.append(.height(random.float(in: sizes))) }
    for _ in 0..<random.int(in: 0...2) {
      modifiers.append(padding(allowsNegative: allowsNegativePadding))
    }
    for _ in 0..<random.int(in: 0...2) {
      modifiers.append(.background(random.element(of: Self.palette)))
    }
    if random.chance(Self.borderChance) { modifiers.append(border()) }
    if random.chance(Self.clipRectChance) { modifiers.append(.clipRect) }
    if random.chance(Self.roundedClipChance) { modifiers.append(roundedClip()) }
    return random.shuffled(modifiers)
  }

  /// Per edge: mostly 0–12, one edge in five −8–0 when negatives are allowed.
  private mutating func padding(allowsNegative: Bool) -> Modifier {
    var edges: [Float] = []
    for _ in 0..<4 {
      let negative = allowsNegative && random.chance(Self.negativePaddingChance)
      edges.append(random.float(in: negative ? Self.negativePaddings : Self.paddings))
    }
    return .padding(left: edges[0], top: edges[1], right: edges[2], bottom: edges[3])
  }

  private mutating func border() -> Modifier {
    let shapes: [ModifierChainDocument.BorderShape] = [
      .rectangle, .circle, .rounded(random.float(in: Self.cornerRadii)),
    ]
    return .border(
      width: random.float(in: Self.borderWidths), random.element(of: Self.palette),
      shape: random.element(of: shapes))
  }

  private mutating func roundedClip() -> Modifier {
    guard random.chance(Self.asymmetricClipChance) else {
      return .roundedClip(radius: random.float(in: Self.cornerRadii))
    }
    return .asymmetricClip(
      topLeft: random.float(in: Self.asymmetricCornerRadii),
      topRight: random.float(in: Self.asymmetricCornerRadii),
      bottomLeft: random.float(in: Self.asymmetricCornerRadii),
      bottomRight: random.float(in: Self.asymmetricCornerRadii))
  }
}

/// A test cell: a seeded document, its centred twin, or a fixed document.
enum ChainCell: Sendable, Hashable, CustomTestStringConvertible {
  /// Children at start/top, as the remaining cases of the generator.
  case seed(Int)
  /// The same generator with every box centring its children, for the right-to-left check.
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
  /// The cells this platform's player can open: the AppKit host refuses a document taller than
  /// 16,384 points (`canvasTooLarge(actual: 21016.0, maximum: 16384.0)` from `makeView`), so on
  /// AppKit the tall column is checked only through `tallInsetClipShiftedUp`.
  static var onThisPlatform: [ChainCell] {
    #if canImport(UIKit)
      all
    #else
      all.filter { $0 != .tallInsetClip }
    #endif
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

  var testDescription: String { name }

  /// The tall column: rows of `tallRowHeight` alternating colours, inside an 8-point padding.
  static let tallRowCount = 300
  static let tallRowHeight: Float = 70
  static let tallRowWidth: Float = 24
  static let tallInset: Float = 8
  static let tallClipRadius: Float = 4
  static let tallRowColors: [ModifierChainDocument.Color] = [.green, .blue]
  /// The largest texture side Core Animation and Metal draw (16,384): rows past it were lost.
  static let textureLimit = 16_384
  /// Rows the golden keeps above and below the texture limit: enough to show both sides of it.
  static let tallGoldenRowsAboveLimit = 128
  static let tallGoldenRowsBelowLimit = 384
  /// The golden keeps only these rows of the tall document, across the texture limit.
  static let tallGoldenRows =
    (textureLimit - tallGoldenRowsAboveLimit)..<(textureLimit + tallGoldenRowsBelowLimit)
  /// How far the shifted column moves up: the texture limit lands `tallGoldenRows`' first rows
  /// further down, at `shiftedLimitRow` of the short document.
  static let shiftedLimitRow = 384
  static let tallShift = Float(textureLimit - shiftedLimitRow)
  static let shiftedTallHeight = 768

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
      let documentSide = Int(
        Self.paddedCanvasGeometry.width + 4 * Self.paddedCanvasGeometry.padding)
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
    let rowOffset: Int
    let error: String?
  }

  let androidxRevision: String
  let documents: [String: Entry]

  static let directory = "androidx-chain-goldens"

  static func load() throws -> ChainGoldenManifest {
    try JSONDecoder().decode(
      ChainGoldenManifest.self, from: NativeTestFixtures.data("\(directory)/manifest.json"))
  }

  static func golden(_ name: String) throws -> RGBAImage {
    try RGBAImage(png: NativeTestFixtures.data("\(directory)/\(name).png"))
  }
}

/// Seeded random modifier chains, painted by the platform's own player, against pixels from real
/// AndroidX remote-core (`scripts/modifier-chain-androidx-goldens`).
@MainActor @Suite struct NativeModifierChainGeneratorTests {
  /// The directory `writeDocumentsForTheGoldenGenerator` writes every cell's document to.
  nonisolated static let documentsVariable = "RC_CHAIN_ANDROIDX_DOCUMENTS"
  nonisolated static let documentsDirectory = ProcessInfo.processInfo
    .environment[documentsVariable]
  /// When set, a failing cell's platform frame and report are written there as
  /// `<cell>[-rtl].png` and `.txt` (on a simulator, pass it as `TEST_RUNNER_RC_CHAIN_FAILED_FRAMES`).
  nonisolated static let failedFramesVariable = "RC_CHAIN_FAILED_FRAMES"

  @Test(arguments: ChainCell.onThisPlatform)
  func matchesAndroidX(_ cell: ChainCell) throws {
    try expectMatchesGolden(cell, rightToLeft: false, knownIssues: ChainKnownIssue.of(cell.name))
  }

  #if canImport(UIKit)
    /// AndroidX remote-core lays out without a direction (`BoxLayout.java:176-186` at
    /// eea249910d72 places START at 0 always), so a right-to-left host paints the same pixels.
    @Test(arguments: (0..<ChainCell.centredSeedCount).map(ChainCell.centred))
    func rightToLeftMatchesAndroidX(_ cell: ChainCell) throws {
      try expectMatchesGolden(
        cell, rightToLeft: true, knownIssues: ChainKnownIssue.of(cell.name + "-rtl"))
    }
  #endif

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

  /// AndroidX cuts a box's content clipped twice by the same rounded rect as it cuts it once: its
  /// two goldens cover the same area to within `clipCoverageTolerance`. The golden comparison
  /// skips the edge pixels, so this checks that a second clip does not thin the antialiased edge.
  @Test func aSecondClipOfTheSameShapeCoversTheAreaOfOneClip() throws {
    let once = ChainCell.nestedClip(inner: .none)
    let twice = ChainCell.nestedClip(inner: .sameShape)
    let goldenChange =
      try ChainGoldenManifest.golden(twice.name).redlessCoverageOnWhite
      - ChainGoldenManifest.golden(once.name).redlessCoverageOnWhite

    let paintedChange =
      try RGBAImage(Self.frame(twice.document, rightToLeft: false)).redlessCoverageOnWhite
      - RGBAImage(Self.frame(once.document, rightToLeft: false)).redlessCoverageOnWhite

    #expect(abs(goldenChange) <= Self.clipCoverageTolerance)
    // Each clip is its own mask, so a shared edge is antialiased twice (about -11 px here).
    withKnownIssue("nested masks thin a shared clip edge, tracked separately") {
      #expect(abs(paintedChange) <= Self.clipCoverageTolerance, "painted change \(paintedChange)")
    }
  }

  /// Pixels by which two clips of one shape may cover differently: the golden player clips without
  /// antialiasing, so its second arc rounds a few edge pixels the other way (net one pixel).
  private nonisolated static let clipCoverageTolerance = 2.0

  /// The image cells' bitmap literal decodes to the square their documents declare; a broken
  /// literal would otherwise become an empty bitmap.
  @Test func theImageBitmapIsASquareOfItsColour() throws {
    let bitmap = try RGBAImage(png: ChainNode.imagePNG)

    #expect(bitmap.width == ChainNode.imageSide && bitmap.height == ChainNode.imageSide)
    #expect(bitmap.pixel(x: 0, y: 0) == ChainNode.imageColor.rgba)
  }

  @Test func theComparatorPassesAGoldenAgainstItself() throws {
    let golden = try ChainGoldenManifest.golden(ChainCell.seed(0).name)

    let result = try ChainPixelComparison.mismatches(expected: golden, actual: golden)

    #expect(result.mismatches.isEmpty)
    #expect(result.compared > golden.width * golden.height / 2)
  }

  /// The padded canvas golden with its 10×10 mark moved right by `shift`: the flat pixels the
  /// move uncovers and the ones it covers are both reported.
  @Test func theComparatorFailsAShiftedBlock() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let markColor = ChainCell.paddedCanvasMarkColor.rgba
    let underMark = ChainCell.paddedCanvasRectColor.rgba
    let shift = 3
    let markPixels = (0..<golden.height).flatMap { y in
      (0..<golden.width).filter { golden.pixel(x: $0, y: y) == markColor }.map { (x: $0, y: y) }
    }
    var shifted = golden
    for pixel in markPixels { shifted.setPixel(x: pixel.x, y: pixel.y, underMark) }
    for pixel in markPixels { shifted.setPixel(x: pixel.x + shift, y: pixel.y, markColor) }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: shifted)
      .mismatches

    #expect(mismatches.contains { $0.expected == underMark && $0.actual == markColor })
    #expect(mismatches.contains { $0.expected == markColor && $0.actual == underMark })
    #expect(mismatches.allSatisfy { [$0.expected, $0.actual].contains(markColor) })
  }

  /// A frame holding the golden from `rowOffset` rows down matches it at that offset only.
  @Test func theComparatorReadsTheFrameFromTheRowOffset() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let rowOffset = 7
    let rowsAbove = [UInt8](repeating: 0, count: golden.width * 4 * rowOffset)
    let frame = RGBAImage(
      width: golden.width, height: golden.height + rowOffset, bytes: rowsAbove + golden.bytes)

    let atTheOffset = try ChainPixelComparison.mismatches(
      expected: golden, actual: frame, rowOffset: rowOffset)
    let fromTheTop = try ChainPixelComparison.mismatches(expected: golden, actual: frame)

    #expect(atTheOffset.mismatches.isEmpty)
    #expect(!fromTheTop.mismatches.isEmpty)
  }

  /// A frame too small for the golden is an error, not a row of transparent pixels.
  @Test func theComparatorRefusesAFrameSmallerThanTheGolden() throws {
    let golden = try ChainGoldenManifest.golden(ChainCell.seed(0).name)
    let shorter = RGBAImage(
      width: golden.width, height: golden.height - 1,
      bytes: Array(golden.bytes.dropLast(golden.width * 4)))

    #expect(throws: ChainPixelComparison.FrameCannotHoldTheGolden.self) {
      try ChainPixelComparison.mismatches(expected: golden, actual: shorter)
    }
  }

  /// One differing pixel inside a flat area is the antialiasing disagreement the comparator
  /// tolerates; two adjacent ones are not.
  @Test func theComparatorDropsALonePixelButNotTwoAdjacentOnes() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let canvas = ChainCell.paddedCanvasGeometry
    // The middle of the component-sized rect, which the canvas draws at its padding.
    let (x, y) = (Int(canvas.padding + canvas.width / 2), Int(canvas.padding + canvas.height / 2))
    let changed = golden.pixel(x: x, y: y).map { 255 - $0 }.dropLast() + [255]
    var onePixel = golden
    onePixel.setPixel(x: x, y: y, Array(changed))
    var twoPixels = onePixel
    twoPixels.setPixel(x: x + 1, y: y, Array(changed))

    #expect(
      try ChainPixelComparison.mismatches(expected: golden, actual: onePixel).mismatches.isEmpty)
    #expect(
      try ChainPixelComparison.mismatches(expected: golden, actual: twoPixels).mismatches.count
        == 2)
  }

  /// Compares `cell` with its golden; a cell with `knownIssues` must still differ, and only in
  /// pixels, so a fixed cause fails until it leaves the list.
  private func expectMatchesGolden(
    _ cell: ChainCell, rightToLeft: Bool, knownIssues: [ChainKnownIssue]
  ) throws {
    guard !knownIssues.isEmpty else { return try expectPixelsMatchGolden(cell, rightToLeft) }
    let causes = knownIssues.map(\.description).joined(separator: "; ")
    try withKnownIssue("\(cell.name): \(causes), tracked separately") {
      try expectPixelsMatchGolden(cell, rightToLeft)
    } matching: { issue in
      issue.comments.contains { $0.rawValue.contains(Self.differsFromAndroidX) }
    }
  }

  /// The words a pixel mismatch report carries, which a known issue must match.
  private nonisolated static let differsFromAndroidX = "differs from AndroidX"

  private func expectPixelsMatchGolden(_ cell: ChainCell, _ rightToLeft: Bool) throws {
    let document = cell.document
    let manifest = try ChainGoldenManifest.load()
    let entry = try #require(
      manifest.documents[cell.name], "no golden for \(cell.name): regenerate the goldens")
    let hash = SHA256.hash(data: document.wireBytes).map { String(format: "%02x", $0) }.joined()
    try #require(
      entry.sha256 == hash,
      "the golden for \(cell.name) is stale (the generator changed): regenerate the goldens")
    try #require(entry.error == nil, "AndroidX refused \(cell.name): \(entry.error ?? "")")
    let golden = try ChainGoldenManifest.golden(cell.name)
    let frame = try Self.frame(document, rightToLeft: rightToLeft)
    let actual = try RGBAImage(frame)

    let result = try ChainPixelComparison.mismatches(
      expected: golden, actual: actual, rowOffset: entry.rowOffset)

    if !result.mismatches.isEmpty {
      let direction = rightToLeft ? " right to left" : ""
      let report = """
        \(cell.name)\(direction) \(Self.differsFromAndroidX) \(manifest.androidxRevision): \
        \(ChainPixelComparison.summary(result.mismatches, compared: result.compared))
        document \(document.width)×\(document.height):
        \(document.description)
        """
      Issue.record(Comment(rawValue: report))
      try Self.writeFailure(frame, report: report, name: cell.name + (rightToLeft ? "-rtl" : ""))
    }
  }

  private static func writeFailure(_ frame: CGImage, report: String, name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment[failedFramesVariable] else { return }
    let base = URL(fileURLWithPath: directory)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    try report.write(
      to: base.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    let url = base.appendingPathComponent("\(name).png")
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, frame, nil)
    try #require(CGImageDestinationFinalize(destination))
  }

  private static func frame(_ document: ChainDocument, rightToLeft: Bool) throws -> CGImage {
    #if canImport(UIKit)
      try ModifierChainPixels.frame(
        document.wireBytes, width: document.width, height: document.height, rightToLeft: rightToLeft
      )
    #else
      try ModifierChainPixels.frame(
        document.wireBytes, width: document.width, height: document.height)
    #endif
  }
}

extension ModifierChainDocument.Modifier {
  /// The modifier as a document author writes it, e.g. `padding(0, 11, 0, 12)`.
  var words: String {
    func number(_ value: Float) -> String { String(Int(value)) }
    return switch self {
    case .padding(let left, let top, let right, let bottom):
      "padding(\([left, top, right, bottom].map(number).joined(separator: ", ")))"
    case .width(let side): "width(\(number(side)))"
    case .height(let side): "height(\(number(side)))"
    case .background(let color): "background(\(color))"
    case .border(let width, let color, let shape):
      switch shape {
      case .rectangle: "border(\(number(width)), \(color))"
      case .circle: "border(\(number(width)), \(color), circle)"
      case .rounded(let radius): "border(\(number(width)), \(color), rounded \(number(radius)))"
      }
    case .roundedClip(let radius): "roundedClip(\(number(radius)))"
    case .asymmetricClip(let topLeft, let topRight, let bottomLeft, let bottomRight):
      "roundedClip(\([topLeft, topRight, bottomLeft, bottomRight].map(number).joined(separator: ", ")))"
    case .clipRect: "clipRect"
    }
  }
}

extension [ModifierChainDocument.Modifier] {
  var words: String { map(\.words).joined(separator: ".") }
}

extension ModifierChainDocument.Color {
  /// The colour as opaque 8-bit RGBA.
  var rgba: [UInt8] { channels.map { UInt8($0 * 255) } + [255] }
}
