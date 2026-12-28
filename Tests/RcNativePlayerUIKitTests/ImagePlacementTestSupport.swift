import CoreGraphics
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// An `ImageLayout` scale type; the raw value is the wire value, AndroidX's `ImageScaling`
/// constant (ImageScaling.java:29-36 @81a15b38f0c7).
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
  /// `width(50).widthIn(60, 100)` and padding 5: 50 wide in measure version 5, 60 in version 4.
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
  /// Padding 10 before `width(50).widthIn(60, 100)`, 60 wide in version 4 and 50 in version 5.
  case boundedOutside
  /// A size that wraps, then padding 10 and the size 80×80: version 4 keeps the first size.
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

/// One document with one image component, or two in a row, and where AndroidX draws them.
struct ImagePlacementScene: Hashable, CustomTestStringConvertible {
  var surroundings: ImageSurroundings
  var measureVersion = NativeSwiftMeasureVersion.compositional
  var scale: ImageScale
  var bitmaps: [BitmapSize]

  /// The scene's key in the table of AndroidX's places.
  var testDescription: String {
    let sizes = bitmaps.map(\.description).joined(separator: "+")
    return "\(surroundings) v\(measureVersion) \(scale) \(sizes)"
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

  /// Every padding, and the gap of a row, in both measure versions with every scale type.
  static let padding = [
    NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
  ].flatMap { version in
    ImageScale.allCases.flatMap { scale in
      let single = ImageSurroundings.padded.flatMap { surroundings in
        [BitmapSize.landscape, .portrait].map { bitmap in
          ImagePlacementScene(
            surroundings: surroundings, measureVersion: version, scale: scale, bitmaps: [bitmap])
        }
      }
      let row = ImagePlacementScene(
        surroundings: .row, measureVersion: version, scale: scale,
        bitmaps: [.landscape, .portrait])
      return single + [row]
    }
  }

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

// MARK: - Where AndroidX draws

/// The box a picture is clipped to and the rectangle the whole bitmap is scaled into.
///
/// AndroidX: the content frame and its clip, ImageLayout.java:170-176; the rectangle inside it,
/// ImageScaling.java:134-227, in whole pixels (ImageLayout.java:204-207) @81a15b38f0c7.
struct ImagePlace {
  let bitmap: BitmapSize
  let box: CGRect
  let picture: CGRect
}

extension ImagePlacementScene {
  /// Each scene's rectangles: a box and a picture for each image.
  private static let table: Result<[String: [CGRect]], any Error> = Result {
    let text = String(
      decoding: try NativeTestFixtures.data("image-placement-androidx.txt"), as: UTF8.self)
    let rows = text.split(separator: "\n").filter { !$0.hasPrefix("#") }
    return try Dictionary(
      uniqueKeysWithValues: rows.map { row in
        let cells = row.components(separatedBy: " | ")
        return (cells[0], try cells.dropFirst().map(rectangle))
      })
  }

  private static func rectangle(_ edges: String) throws -> CGRect {
    let numbers = edges.split(separator: " ").compactMap { Int($0) }
    try #require(numbers.count == 4, "not `left top right bottom`: \(edges)")
    // AndroidX draws nothing in a rectangle whose edges have crossed.
    return CGRect(
      x: numbers[0], y: numbers[1], width: max(0, numbers[2] - numbers[0]),
      height: max(0, numbers[3] - numbers[1]))
  }

  /// Where AndroidX draws each picture of this scene.
  func places() throws -> [ImagePlace] {
    let rectangles = try #require(
      try Self.table.get()[testDescription], "no AndroidX place for \(testDescription)")
    try #require(rectangles.count == 2 * bitmaps.count)
    return bitmaps.enumerated().map { index, bitmap in
      ImagePlace(
        bitmap: bitmap, box: rectangles[2 * index], picture: rectangles[2 * index + 1])
    }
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
  /// The sizes and paddings `ImageSurroundings` describes, as AndroidX's table was made with.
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
  static func data(_ scene: ImagePlacementScene) throws -> Data {
    try document(scene.bitmaps, measureVersion: scene.measureVersion) { wire in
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

  /// The document of `content` in a box of `side` with the padding `inset`.
  private static func document(
    _ bitmaps: [BitmapSize], measureVersion: Int = NativeSwiftMeasureVersion.compositional,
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
        id: firstBitmapID + index, try PlacementBitmap.png(bitmap), width: bitmap.width,
        height: bitmap.height)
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
    size(Float(side), Float(side), in: wire)
    padding(Float(inset), in: wire)
    wire.u8(Op.layoutContent).declare(outerBoxID + NativeTestWire.contentIDOffset)
    content(wire)
    wire.end(3)
    return wire.data
  }

  /// The image component of the document's bitmap `index`; `alpha` is a float word.
  private static func image(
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

  private static func size(_ width: Float, _ height: Float, in wire: NativeTestWire) {
    wire.u8(Op.modifierWidth).int(Dimension.exact).float(width)
    wire.u8(Op.modifierHeight).int(Dimension.exact).float(height)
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

// MARK: - The bitmap

/// A colour of the test bitmap, or the white page where no picture is.
enum PlacementColour: UInt8 {
  /// One bit a channel: red 4, green 2, blue 1.
  case topLeft = 4
  case topRight = 2
  case bottomLeft = 1
  case bottomRight = 6
  case centre = 5
  case page = 7

  var channels: [UInt8] { [4, 2, 1].map { rawValue & $0 == 0 ? 0 : 255 } }
}

/// A bitmap with a colour in each quarter and a fifth in the middle, half as wide and high, so
/// that a stretch, a cut and a shift each show.
enum PlacementBitmap {
  static let colourSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  /// The colour at (`x`, `y`), both 0...1 from the top left; the page outside it.
  static func colour(x: CGFloat, y: CGFloat) -> PlacementColour {
    let whole: Range<CGFloat> = 0..<1
    let quarter: CGFloat = 0.25
    let middle = quarter..<(1 - quarter)
    guard whole.contains(x), whole.contains(y) else { return .page }
    if middle.contains(x), middle.contains(y) { return .centre }
    return switch (x < 0.5, y < 0.5) {
    case (true, true): .topLeft
    case (false, true): .topRight
    case (true, false): .bottomLeft
    case (false, false): .bottomRight
    }
  }

  static func image(_ size: BitmapSize) throws -> CGImage {
    var bytes: [UInt8] = []
    for y in 0..<size.height {
      for x in 0..<size.width {
        let pixel = colour(
          x: (CGFloat(x) + 0.5) / CGFloat(size.width), y: (CGFloat(y) + 0.5) / CGFloat(size.height))
        bytes += pixel.channels + [.max]
      }
    }
    let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
    return try #require(
      CGImage(
        width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: size.width * 4, space: colourSpace,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
  }

  static func png(_ size: BitmapSize) throws -> Data {
    let png = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try image(size), nil)
    try #require(CGImageDestinationFinalize(destination))
    return png as Data
  }
}

// MARK: - The comparison

/// What a player painted, on a white page, one point a pixel.
struct PlacementPixels {
  let width: Int
  let height: Int
  private let bytes: [UInt8]

  init(_ image: CGImage) throws {
    try self.init(width: image.width, height: image.height) { context in
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
  }

  /// The page after `draw` painted on it, in Quartz's coordinates (y up).
  init(width: Int, height: Int, draw: (CGContext) -> Void) throws {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: PlacementBitmap.colourSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    draw(context)
    let painted = try #require(context.data)
    self.width = width
    self.height = height
    bytes = Array(UnsafeRawBufferPointer(start: painted, count: width * height * 4))
  }

  /// How far a channel may be from a pure one after rounding and colour conversion: less than a
  /// twentieth of the alpha changes it at half alpha.
  private static let channelTolerance: CGFloat = 20

  /// The colour that painted (`x`, `y`) over the page with `alpha`; nil when it is a mixture.
  private func colour(x: Int, y: Int, alpha: CGFloat) -> PlacementColour? {
    let pageChannel: CGFloat = 255
    let offset = (y * width + x) * 4
    var bits: UInt8 = 0
    for channel in bytes[offset..<offset + 3] {
      let painted = (CGFloat(channel) - (1 - alpha) * pageChannel) / alpha
      let isOn = painted > pageChannel / 2
      guard abs(painted - (isOn ? pageChannel : 0)) < Self.channelTolerance else { return nil }
      bits = bits << 1 | (isOn ? 1 : 0)
    }
    return PlacementColour(rawValue: bits)
  }

  /// How the pixels differ from `places`; nil when every picture is where AndroidX draws it.
  func difference(from places: [ImagePlace], alpha: Float = 1) -> String? {
    var counts: [String: Int] = [:]
    for y in 0..<height {
      for x in 0..<width {
        let centre = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
        let place = places.first { $0.box.contains(centre) }
        guard let expected = place == nil ? .page : place?.colour(around: centre) else { continue }
        // The page itself is white at any alpha.
        let painted = colour(x: x, y: y, alpha: CGFloat(alpha))
        guard painted != expected else { continue }
        let kind =
          switch (place, expected, painted) {
          case (nil, _, _): "outside the box"
          case (_, .page, _): "in the box beside the picture"
          case (_, _, .page?): "not painted"
          default: "wrong part of the picture"
          }
        counts[kind, default: 0] += 1
      }
    }
    guard !counts.isEmpty else { return nil }
    return counts.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value) px" }
      .joined(separator: ", ")
  }
}

extension ImagePlace {
  /// The one colour within reach of `point`; nil next to an edge, where it depends on rounding.
  ///
  /// The reach is AndroidX's cut to whole pixels, less than 1, and half a scaled bitmap pixel of
  /// smoothing (ImageScaling.java:163-221 divides in integers).
  func colour(around point: CGPoint) -> PlacementColour? {
    let scaledBitmapPixel = max(
      1, picture.width / CGFloat(bitmap.width), picture.height / CGFloat(bitmap.height))
    let cutToWholePixels: CGFloat = 0.99
    let reach = cutToWholePixels + scaledBitmapPixel / 2
    let offsets = [-reach, 0, reach]
    let colours = Set(
      offsets.flatMap { dy in
        offsets.map { dx in
          PlacementBitmap.colour(
            x: (point.x + dx - picture.minX) / picture.width,
            y: (point.y + dy - picture.minY) / picture.height)
        }
      })
    return colours.count == 1 ? colours.first : nil
  }
}
