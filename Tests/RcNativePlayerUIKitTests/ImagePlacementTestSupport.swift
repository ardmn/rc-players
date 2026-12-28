import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// A scale type by its wire value (AndroidX ImageScaling.java:29-36 @81a15b38f0c7).
enum ImageScale: Int, CaseIterable {
  case none, inside, fillWidth, fillHeight, fit, crop, fillBounds, fixedScale
}

/// The size of a bitmap in pixels.
struct BitmapSize: Hashable, CustomStringConvertible {
  let width: Int
  let height: Int

  static let landscape = BitmapSize(width: 60, height: 40)
  static let portrait = BitmapSize(width: 40, height: 60)
  static let banner = BitmapSize(width: 90, height: 30)
  static let square = BitmapSize(width: 32, height: 32)
  /// One point wider and higher than `ContentSize.even`.
  static let odd = BitmapSize(width: 31, height: 31)
  /// One point wide.
  static let line = BitmapSize(width: 1, height: 80)
  static let tall = BitmapSize(width: 60, height: 80)

  var description: String { "\(width)x\(height)" }
}

/// The size of the box a picture is scaled in.
struct ContentSize: Hashable, CustomStringConvertible {
  let width: Int
  let height: Int

  static let square = ContentSize(width: 80, height: 80)
  static let wide = ContentSize(width: 100, height: 30)
  static let tall = ContentSize(width: 37, height: 91)
  /// Smaller than every bitmap, on both axes.
  static let small = ContentSize(width: 20, height: 20)
  static let empty = ContentSize(width: 0, height: 0)
  static let even = ContentSize(width: 30, height: 30)

  static let all: [ContentSize] = [.square, .wide, .tall, .small, .empty]

  var description: String { "\(width)x\(height)" }
}

/// The sizes and paddings around the picture; a "frame" is the box the size modifiers give.
enum ImageSurroundings: Hashable, CustomStringConvertible {
  /// A box of this size without padding.
  case exact(ContentSize)
  /// Padding 10 after the size 80×80, so within it.
  case inside
  /// Padding 10 before the size 80×80, so around it.
  case outside
  /// Padding 10 around the size 80×80 and 6 within it.
  case both
  /// A different padding on each edge within the size 80×80.
  case uneven
  /// Padding that leaves nothing of the size 40×40.
  case swallowing
  /// `width(50).widthIn(60, 100)` and padding 5: the first size stands, 50 wide.
  case bounded
  /// Padding 10 before the size 20×20, together as wide as that size.
  case smallOutside
  /// Padding 10 after the width 50 and before the height 80.
  case between
  /// Padding 30 within the size 40×40.
  case overflowing
  /// Padding 10 and then 6 within the size 80×80.
  case twice
  /// Padding 10 without a size.
  case wrapped
  /// Padding 10 within the whole 120×120 there is, and a later size 80×80, which does not count.
  case filling
  /// Padding 10 before the size 200×200, more than there is.
  case tooLarge
  /// Padding 10 before the size 120×120, all there is.
  case asLargeAsRoom
  /// Padding 10 before `width(50).widthIn(60, 100)`, 50 wide.
  case boundedOutside
  /// A size that wraps, then padding 10 and the size 80×80.
  case wrapFirst
  /// Two images of 40×40 in a row with a gap of 12.
  case row

  static let padded: [ImageSurroundings] = [
    .inside, .outside, .both, .uneven, .swallowing, .bounded, .smallOutside, .between,
    .overflowing, .twice, .wrapped, .filling, .tooLarge, .asLargeAsRoom,
    .boundedOutside, .wrapFirst,
  ]

  var description: String {
    switch self {
    case .exact(let size): "exact\(size)"
    case .inside: "inside"
    case .outside: "outside"
    case .both: "both"
    case .uneven: "uneven"
    case .swallowing: "swallowing"
    case .bounded: "bounded"
    case .smallOutside: "smallOutside"
    case .between: "between"
    case .overflowing: "overflowing"
    case .twice: "twice"
    case .wrapped: "wrapped"
    case .filling: "filling"
    case .tooLarge: "tooLarge"
    case .asLargeAsRoom: "asLargeAsRoom"
    case .boundedOutside: "boundedOutside"
    case .wrapFirst: "wrapFirst"
    case .row: "row"
    }
  }
}

/// One document with one image component, or two in a row, and where their pictures belong.
struct ImagePlacementScene: Hashable, CustomTestStringConvertible {
  var surroundings: ImageSurroundings
  var scale: ImageScale
  var bitmaps: [BitmapSize]

  /// The scene's key in the table of places.
  var testDescription: String {
    let sizes = bitmaps.map(\.description).joined(separator: "+")
    return "\(surroundings) \(scale) \(sizes)"
  }

  static let everyBitmap: [BitmapSize] = [.landscape, .portrait, .banner, .square]

  /// Every scale type with every bitmap in every content size.
  static let scaling = ImageScale.allCases.flatMap { scale in
    everyBitmap.flatMap { bitmap in
      ContentSize.all.map { size in
        ImagePlacementScene(surroundings: .exact(size), scale: scale, bitmaps: [bitmap])
      }
    }
  }

  /// Every padding, and the gap of a row, with every scale type.
  static let padding = ImageScale.allCases.flatMap { scale in
    let single = ImageSurroundings.padded.flatMap { surroundings in
      [BitmapSize.landscape, .portrait].map { bitmap in
        ImagePlacementScene(surroundings: surroundings, scale: scale, bitmaps: [bitmap])
      }
    }
    let row = ImagePlacementScene(
      surroundings: .row, scale: scale, bitmaps: [.landscape, .portrait])
    return single + [row]
  }

  /// A bitmap one point too wide and too high for its box.
  static let oddPoint = ImagePlacementScene(
    surroundings: .exact(.even), scale: .none, bitmaps: [.odd])

  /// The scenes one live player shows one after another.
  static let reloads: [ImagePlacementScene] = {
    let first = ImagePlacementScene(
      surroundings: .exact(.square), scale: .crop, bitmaps: [.landscape])
    var otherRatio = first
    otherRatio.bitmaps = [.portrait]
    var otherScale = otherRatio
    otherScale.scale = .fit
    var otherSize = otherScale
    otherSize.surroundings = .exact(.wide)
    var empty = otherSize
    empty.surroundings = .exact(.empty)
    return [first, first, otherRatio, otherScale, otherSize, empty, otherSize, first]
  }()

  /// The content sizes one live player is resized to: the same size, others, nothing and back.
  static let resizes: [ContentSize] = [.square, .square, .wide, .tall, .empty, .square]
}

extension ImagePlacementScene {
  /// Where each picture of this scene belongs.
  func places() throws -> [ImagePlace] {
    try AndroidXImagePlaces.whole.get().places(testDescription, bitmaps: bitmaps)
  }
}

// MARK: - The document

enum ImagePlacementDocument {
  /// The width and height of a document of a fixed size, and the space around its content.
  static let side = 160
  static let inset = 20
  static let widthName = "pictureWidth"
  static let heightName = "pictureHeight"
  static let alphaName = "pictureAlpha"
  /// The alpha a press on the picture of `fading` writes.
  static let fadedAlpha: Float = 0.5
  static let label = "Harbour"

  private typealias Op = NativeSwiftWireOpcode
  private typealias Dimension = NativeSwiftDimensionType
  private static let outerBoxID = 2
  private static let rowID = 4
  private static let firstImageID = 10
  private static let firstBitmapID = 40
  private static let widthID = 50
  private static let heightID = 51
  private static let alphaID = 52
  private static let labelID = 53
  /// The sizes and paddings `ImageSurroundings` describes, as the table was made with.
  private static let frameSide: Float = 80
  private static let smallFrameSide: Float = 40
  private static let framePadding: Float = 10
  private static let paddingWithinBoth: Float = 6
  private static let unevenPadding: [Float] = [4, 8, 16, 24]
  /// Below the minimum, which only measure version 4 raises it to.
  private static let boundedWidth: Float = 50
  private static let minimumWidth: Float = 60
  private static let maximumWidth: Float = 100
  private static let boundedPadding: Float = 5
  private static let sideWithinPadding: Float = 20
  private static let betweenWidth: Float = 50
  private static let overflowingPadding: Float = 30
  private static let rowGap: Float = 12
  /// What the document leaves its content between the insets.
  private static let room = Float(side - 2 * inset)
  private static let tooLargeSide: Float = 200

  /// The document of `scene`.
  static func data(
    _ scene: ImagePlacementScene, measureVersion: Int = NativeSwiftMeasureVersion.compositional
  ) throws -> Data {
    try document(scene.bitmaps, measureVersion: measureVersion) { wire in
      guard scene.surroundings == .row else {
        image(0, scene.scale, in: wire) { modifiers(scene.surroundings, in: wire) }
        return
      }
      wire.u8(Op.layoutRow).declare(rowID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(rowGap)
      wire.u8(Op.layoutContent).declare(rowID + NativeTestWire.contentIDOffset)
      for index in scene.bitmaps.indices {
        image(index, scene.scale, in: wire) {
          size(smallFrameSide, smallFrameSide, in: wire)
        }
      }
      wire.end(2)
    }
  }

  /// An image of a photo stored turned or mirrored; the document declares the size of the stored
  /// pixels.
  static func photo(
    _ orientation: StoredOrientation, of seenSize: BitmapSize = .landscape,
    in surroundings: ImageSurroundings, _ scale: ImageScale,
    measureVersion: Int = NativeSwiftMeasureVersion.compositional
  ) throws -> Data {
    let stored = orientation.storedSize(of: seenSize)
    let png = try PlacementBitmap.png(seenSize, stored: orientation)
    return try document([stored], pngs: [png], measureVersion: measureVersion) { wire in
      image(0, scale, in: wire) { modifiers(surroundings, in: wire) }
    }
  }

  /// The document of `scene`, its one image a PNG that names a resolution.
  static func data(_ scene: ImagePlacementScene, pixelsPerInch: Int) throws -> Data {
    let pngs = try scene.bitmaps.map {
      try PlacementBitmap.png($0, pixelsPerInch: pixelsPerInch)
    }
    return try document(scene.bitmaps, pngs: pngs) { wire in
      image(0, scene.scale, in: wire) { modifiers(scene.surroundings, in: wire) }
    }
  }

  /// A document whose image fills the player's view, less the inset.
  static func filling(_ bitmap: BitmapSize, _ scale: ImageScale) throws -> Data {
    try document([bitmap], size: (Dimension.fill, 1)) { wire in
      image(0, scale, in: wire) { size(1, 1, type: Dimension.fill, in: wire) }
    }
  }

  /// A document whose image has the size of the variables `widthName` and `heightName`, 80×80 at
  /// first.
  static func sized(_ bitmap: BitmapSize, _ scale: ImageScale) throws -> Data {
    try document([bitmap]) { wire in
      image(0, scale, in: wire) {
        wire.u8(Op.modifierWidth).int(Dimension.exact).int(NativeTestWire.reference(widthID))
        wire.u8(Op.modifierHeight).int(Dimension.exact).int(NativeTestWire.reference(heightID))
      }
    }
  }

  /// An 80×80 image whose alpha is the variable `alphaName`; a press writes `fadedAlpha` to it.
  static func fading(_ bitmap: BitmapSize, _ scale: ImageScale) throws -> Data {
    try document([bitmap]) { wire in
      image(0, scale, alpha: NativeTestWire.reference(alphaID), in: wire) {
        size(frameSide, frameSide, in: wire)
        semantics(in: wire)
        wire.u8(Op.modifierClick).u8(Op.valueFloatChangeAction).int(alphaID).float(fadedAlpha)
        wire.end()
      }
    }
  }

  /// An 80×80 image with the content description `label` and the image role.
  static func labelled(_ bitmap: BitmapSize, _ scale: ImageScale) throws -> Data {
    try document([bitmap]) { wire in
      image(0, scale, in: wire) {
        size(frameSide, frameSide, in: wire)
        semantics(in: wire)
      }
    }
  }

  /// The document of `content` in a box with the padding `inset`, of `boxSize` on both axes.
  static func document(
    _ bitmaps: [BitmapSize], pngs: [Data]? = nil,
    measureVersion: Int = NativeSwiftMeasureVersion.compositional,
    size boxSize: (type: Int, value: Float) = (Dimension.exact, Float(side)),
    content: (NativeTestWire) -> Void
  ) throws -> Data {
    let wire = NativeTestWire()
    let properties = [
      (NativeSwiftHeaderKey.documentWidth, side), (NativeSwiftHeaderKey.documentHeight, side),
      (NativeSwiftHeaderKey.featureMeasureVersion, measureVersion),
    ]
    wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(properties.count)
    for (key, property) in properties {
      wire.u16(key).u16(MemoryLayout<Int32>.size).int(property)
    }
    for (index, bitmap) in bitmaps.enumerated() {
      wire.inlinePNG(
        id: firstBitmapID + index, try pngs?[index] ?? PlacementBitmap.png(bitmap),
        width: bitmap.width, height: bitmap.height)
    }
    let variables = [
      (widthID, widthName, frameSide), (heightID, heightName, frameSide), (alphaID, alphaName, 1),
    ]
    for (variableID, name, start) in variables {
      wire.u8(Op.dataFloat).int(variableID).float(start)
      wire.named(variableID, NativeTestWire.NamedType.float, name)
    }
    wire.u8(Op.dataText).int(labelID).utf8(label)
    wire.beginRoot()
    wire.u8(Op.layoutBox).declare(outerBoxID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    size(boxSize.value, boxSize.value, type: boxSize.type, in: wire)
    padding(Float(inset), in: wire)
    wire.u8(Op.layoutContent).declare(outerBoxID + NativeTestWire.contentIDOffset)
    content(wire)
    wire.end(3)
    return wire.data
  }

  /// The image component of the document's bitmap `index`; `alpha` is a float word.
  static func image(
    _ index: Int, _ scale: ImageScale, alpha: Int = Int(Float(1).bitPattern),
    in wire: NativeTestWire, modifiers: () -> Void
  ) {
    wire.u8(Op.layoutImage).declare(firstImageID + index).int(NativeTestWire.noAnimationID)
      .int(firstBitmapID + index).int(scale.rawValue).int(alpha)
    modifiers()
    wire.end()
  }

  private static func modifiers(_ surroundings: ImageSurroundings, in wire: NativeTestWire) {
    switch surroundings {
    case .exact(let content): size(Float(content.width), Float(content.height), in: wire)
    case .inside:
      size(frameSide, frameSide, in: wire)
      padding(framePadding, in: wire)
    case .outside:
      padding(framePadding, in: wire)
      size(frameSide, frameSide, in: wire)
    case .both:
      padding(framePadding, in: wire)
      size(frameSide, frameSide, in: wire)
      padding(paddingWithinBoth, in: wire)
    case .uneven:
      size(frameSide, frameSide, in: wire)
      wire.u8(Op.modifierPadding)
      for edge in unevenPadding { wire.float(edge) }
    case .swallowing:
      size(smallFrameSide, smallFrameSide, in: wire)
      padding(smallFrameSide / 2, in: wire)
    case .bounded:
      boundedSize(in: wire)
      padding(boundedPadding, in: wire)
    case .boundedOutside:
      padding(framePadding, in: wire)
      boundedSize(in: wire)
    case .wrapFirst:
      wire.u8(Op.modifierWidth).int(Dimension.wrap).float(0)
      wire.u8(Op.modifierHeight).int(Dimension.wrap).float(0)
      padding(framePadding, in: wire)
      size(frameSide, frameSide, in: wire)
    case .smallOutside:
      padding(framePadding, in: wire)
      size(sideWithinPadding, sideWithinPadding, in: wire)
    case .between:
      wire.u8(Op.modifierWidth).int(Dimension.exact).float(betweenWidth)
      padding(framePadding, in: wire)
      wire.u8(Op.modifierHeight).int(Dimension.exact).float(frameSide)
    case .overflowing:
      size(smallFrameSide, smallFrameSide, in: wire)
      padding(overflowingPadding, in: wire)
    case .twice:
      size(frameSide, frameSide, in: wire)
      padding(framePadding, in: wire)
      padding(paddingWithinBoth, in: wire)
    case .wrapped: padding(framePadding, in: wire)
    case .filling:
      wire.u8(Op.modifierWidth).int(Dimension.fill).float(1)
      wire.u8(Op.modifierHeight).int(Dimension.fill).float(1)
      padding(framePadding, in: wire)
      size(frameSide, frameSide, in: wire)
    case .tooLarge:
      padding(framePadding, in: wire)
      size(tooLargeSide, tooLargeSide, in: wire)
    case .asLargeAsRoom:
      padding(framePadding, in: wire)
      size(room, room, in: wire)
    case .row: preconditionFailure("A row holds images, it does not surround one")
    }
  }

  private static func size(
    _ width: Float, _ height: Float, type: Int = Dimension.exact, in wire: NativeTestWire
  ) {
    wire.u8(Op.modifierWidth).int(type).float(width)
    wire.u8(Op.modifierHeight).int(type).float(height)
  }

  private static func boundedSize(in wire: NativeTestWire) {
    wire.u8(Op.modifierWidth).int(Dimension.exact).float(boundedWidth)
    wire.u8(Op.modifierWidthIn).float(minimumWidth).float(maximumWidth)
    wire.u8(Op.modifierHeight).int(Dimension.exact).float(frameSide)
  }

  private static func padding(_ edge: Float, in wire: NativeTestWire) {
    wire.u8(Op.modifierPadding).float(edge).float(edge).float(edge).float(edge)
  }

  /// `CoreSemantics`: the description `label`, the image role, no text or state description.
  private static func semantics(in wire: NativeTestWire) {
    wire.u8(Op.accessibilitySemantics).int(labelID).u8(NativeSwiftAccessibilityRole.image)
      .int(0).int(0).u8(NativeSwiftAccessibilityMode.set).u8(1).u8(0)
  }
}
