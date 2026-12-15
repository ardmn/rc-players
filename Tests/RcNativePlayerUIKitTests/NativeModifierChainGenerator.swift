import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// SplitMix64 (Steele, Lea and Flood, "Fast splittable pseudorandom number generators", 2014), with
/// its own range and shuffle arithmetic, so a seed builds the same document on every platform and
/// Swift version and the AndroidX goldens stay valid.
struct SplitMix64 {
  private var state: UInt64

  /// The paper's state increment, 2^64 divided by the golden ratio.
  private static let goldenGamma: UInt64 = 0x9E37_79B9_7F4A_7C15
  /// The finalizer: Stafford's Mix13 (three xor-shifts, two multipliers), as JDK 17
  /// `SplittableRandom.mix64` uses it.
  private static let mixShifts: (first: UInt64, second: UInt64, last: UInt64) = (
    first: 30, second: 27, last: 31
  )
  private static let mixMultipliers: (first: UInt64, second: UInt64) = (
    first: 0xBF58_476D_1CE4_E5B9, second: 0x94D0_49BB_1331_11EB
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
  /// A `TextLayout` whose glyphs have the colour of the background its cells paint, so the font
  /// (which differs between AndroidX and the Apple hosts) never shows.
  case text(componentID: Int, modifiers: [Modifier])

  /// The side of the square every canvas draws at its local origin.
  static let markSide: Float = 10
  /// The bitmap every image shows: its id, side and colour, and its PNG bytes, fixed so the
  /// document's hash does not depend on a platform's PNG encoder.
  static let imageBitmapID = 800
  static let imageSide = 16
  static let imageColor = ModifierChainDocument.Color.red
  static let imagePNG: Data = {
    let base64 =
      "iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mP4z8DwnxLMMGrAqAGjBgwXAwAwxP4QisZM5QAAAABJRU5ErkJggg=="
    guard let png = Data(base64Encoded: base64) else {
      preconditionFailure("ChainNode.imagePNG is not valid base64")
    }
    return png
  }()
  /// The image's alpha: fully opaque.
  static let imageAlpha: Float = 1
  /// The column's spacing between its children: none.
  static let columnSpacing: Float = 0
  /// The string every text shows, its id and its colour.
  static let textID = 801
  static let shownString = "Hi"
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
      return ["\(indent)box \(componentID) \(modifiers.authorNotation)"]
        + children.flatMap { $0.describe(depth: depth + 1) }
    case .canvas(
      let componentID, let modifiers, let wrapsDrawing, let sizedRectColor, let markColor):
      let sized = sizedRectColor.map { ", rect(0, 0, componentWidth, componentHeight) \($0)" } ?? ""
      let wrapper = wrapsDrawing ? "CanvasContent" : "LayoutContent"
      return [
        "\(indent)canvas \(componentID) \(modifiers.authorNotation) in \(wrapper)\(sized), "
          + "rect(0, 0, \(Int(Self.markSide)), \(Int(Self.markSide))) \(markColor)"
      ]
    case .column(let componentID, let modifiers, let children):
      return [
        "\(indent)column \(componentID) \(modifiers.authorNotation) of \(children.count) children"
      ]
    case .image(let componentID, let modifiers):
      return [
        "\(indent)image \(componentID) \(modifiers.authorNotation), \(Self.imageColor) bitmap"
      ]
    case .text(let componentID, let modifiers):
      return ["\(indent)text \(componentID) \(modifiers.authorNotation) in \(Self.textColor)"]
    }
  }
}

/// A generated document: its wire bytes, its size and its component tree.
struct ChainDocument: CustomStringConvertible {
  let width: Int
  let height: Int
  let root: ChainNode
  let wireBytes: Data
  /// Every id the document writes: components, their wrappers, data and component values.
  let writtenIDs: [Int]

  /// The ids the writer hands out and has written so far.
  private struct IDLedger {
    var nextValueID = ChainDocument.firstComponentValueID
    var written: [Int] = []
  }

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
    var idLedger = IDLedger()
    if root.contains(where: { if case .image = $0 { true } else { false } }) {
      idLedger.written.append(ChainNode.imageBitmapID)
      wire.inlinePNG(
        id: ChainNode.imageBitmapID, ChainNode.imagePNG, width: ChainNode.imageSide,
        height: ChainNode.imageSide)
    }
    if root.contains(where: { if case .text = $0 { true } else { false } }) {
      idLedger.written.append(ChainNode.textID)
      wire.u8(NativeSwiftWireOpcode.dataText).int(ChainNode.textID).utf8(ChainNode.shownString)
    }
    idLedger.written.append(NativeTestWire.rootComponentID)
    wire.beginRoot()
    Self.write(root, to: wire, horizontal: horizontal, vertical: vertical, idLedger: &idLedger)
    wire.end()
    self.width = width
    self.height = height
    self.root = root
    self.wireBytes = wire.data
    self.writtenIDs = idLedger.written
  }

  var description: String { root.describe().joined(separator: "\n") }

  private static func write(
    _ node: ChainNode, to wire: NativeTestWire, horizontal: Int, vertical: Int,
    idLedger: inout IDLedger
  ) {
    typealias Op = NativeSwiftWireOpcode
    switch node {
    case .box(let componentID, let modifiers, let children):
      // A leaf has no content wrapper, so the tall column's hundreds of rows need no wrapper ids.
      idLedger.written.append(componentID)
      if !children.isEmpty {
        idLedger.written.append(componentID + ModifierChainDocument.contentIDOffset)
      }
      wire.chainBox(
        componentID, modifiers, wrapsContent: !children.isEmpty, horizontal: horizontal,
        vertical: vertical
      ) {
        for child in children {
          write(
            child, to: wire, horizontal: horizontal, vertical: vertical, idLedger: &idLedger)
        }
      }
    case .column(let componentID, let modifiers, let children):
      idLedger.written += [componentID, componentID + ModifierChainDocument.contentIDOffset]
      wire.u8(Op.layoutColumn).int(componentID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
        .float(ChainNode.columnSpacing)
      for modifier in modifiers { wire.modifier(modifier) }
      wire.u8(Op.layoutContent).int(componentID + ModifierChainDocument.contentIDOffset)
      for child in children {
        write(
          child, to: wire, horizontal: horizontal, vertical: vertical, idLedger: &idLedger)
      }
      wire.end(ModifierChainDocument.wrappedComponentContainers)
    case .canvas(
      let componentID, let modifiers, let wrapsDrawing, let sizedRectColor, let markColor):
      wire.u8(Op.layoutCanvas).int(componentID).int(NativeTestWire.noAnimationID)
      for modifier in modifiers { wire.modifier(modifier) }
      let contentID = componentID + ModifierChainDocument.contentIDOffset
      idLedger.written += [componentID, contentID]
      wire.u8(Op.layoutContent).int(contentID)
      if wrapsDrawing {
        let drawingID = contentID + ModifierChainDocument.canvasDrawingIDOffset
        idLedger.written.append(drawingID)
        wire.u8(Op.layoutCanvasContent).int(drawingID)
      }
      if let sizedRectColor {
        let (widthID, heightID) = (idLedger.nextValueID, idLedger.nextValueID + 1)
        idLedger.nextValueID += 2
        idLedger.written += [widthID, heightID]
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
      // The drawing wrapper is one more container inside the content wrapper.
      wire.end(ModifierChainDocument.wrappedComponentContainers + (wrapsDrawing ? 1 : 0))
    case .image(let componentID, let modifiers):
      idLedger.written.append(componentID)
      wire.u8(Op.layoutImage).int(componentID).int(NativeTestWire.noAnimationID)
        .int(ChainNode.imageBitmapID).int(NativeSwiftImageScaleType.fillBounds)
        .float(ChainNode.imageAlpha)
      for modifier in modifiers { wire.modifier(modifier) }
      wire.end()
    case .text(let componentID, let modifiers):
      idLedger.written.append(componentID)
      wire.textLayout(
        id: componentID, reading: ChainNode.textID,
        color: opaqueARGBWord(ChainNode.textColor),
        animationID: NativeTestWire.noAnimationID)
      for modifier in modifiers { wire.modifier(modifier) }
      wire.end()
    }
  }

  /// The words of a `PaintData` that sets only the colour: the command and the colour.
  private static let colorPaintWords = 2

  /// A `PaintData` that sets only the colour, opaque.
  private static func paintColor(_ color: ChainNode.Color, _ wire: NativeTestWire) {
    wire.u8(NativeSwiftWireOpcode.paintValues).int(colorPaintWords)
      .int(NativeSwiftPaintCommand.color).int(opaqueARGBWord(color))
  }

  /// `color`, opaque, as the signed ARGB word the wire carries.
  private static func opaqueARGBWord(_ color: ChainNode.Color) -> Int {
    let argb = NativeSwiftColorMath.argbColor(
      alpha: 1, red: color.channels[0], green: color.channels[1], blue: color.channels[2])
    return Int(Int32(bitPattern: argb))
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
  /// The root's wrapper, 102, is 0 mod 3 but above the 10 ids (3...30) a document can draw.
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
      topStart: random.float(in: Self.asymmetricCornerRadii),
      topEnd: random.float(in: Self.asymmetricCornerRadii),
      bottomStart: random.float(in: Self.asymmetricCornerRadii),
      bottomEnd: random.float(in: Self.asymmetricCornerRadii))
  }
}

extension ModifierChainDocument.Modifier {
  /// The modifier as a document author writes it, e.g. `padding(0, 11, 0, 12)`.
  var authorNotation: String {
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
    case .asymmetricClip(let topStart, let topEnd, let bottomStart, let bottomEnd):
      "roundedClip("
        + [topStart, topEnd, bottomStart, bottomEnd].map(number).joined(separator: ", ") + ")"
    case .clipRect: "clipRect"
    }
  }
}

extension [ModifierChainDocument.Modifier] {
  var authorNotation: String { map(\.authorNotation).joined(separator: ".") }
}
