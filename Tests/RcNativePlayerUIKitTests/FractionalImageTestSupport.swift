import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// A size or padding modifier of an image or of a box around it.
enum ImageModifier: Hashable, CustomStringConvertible {
  case width(Float)
  case height(Float)
  /// A share of the width there is.
  case widthShare(Float)
  case heightShare(Float)
  /// The least and the greatest intrinsic width.
  case leastWidth
  case greatestWidth
  /// `before` at the left and the top, `after` at the right and the bottom.
  case padding(_ before: Float, _ after: Float)
  case sidePadding(left: Float, right: Float)

  var description: String {
    switch self {
    case .width(let points): "width \(points)"
    case .height(let points): "height \(points)"
    case .widthShare(let share): "widthShare \(share)"
    case .heightShare(let share): "heightShare \(share)"
    case .leastWidth: "leastWidth"
    case .greatestWidth: "greatestWidth"
    case .padding(let before, let after): "padding \(before) \(after)"
    case .sidePadding(let left, let right): "sidePadding \(left) \(right)"
    }
  }
}

/// How much of a document is painted, and how large.
struct PageScale {
  /// In points, from the top left.
  let side: Int
  let pixelsPerPoint: Int

  static let whole = PageScale(side: ImagePlacementDocument.side, pixelsPerPoint: 8)
  static let small = PageScale(side: 24, pixelsPerPoint: 24)
}

/// An image whose lengths, or those of the boxes around it, are fractions of a point.
struct FractionalImage: CustomTestStringConvertible {
  /// The modifiers of each box from the outer one in, and then of the image.
  let frames: [[ImageModifier]]
  let bitmap: BitmapSize
  let scale: ImageScale

  /// The image's key in the table of places.
  var testDescription: String {
    let frameNames = frames.map { $0.map(\.description).joined(separator: ", ") }
    return "\(frameNames.joined(separator: " > ")) \(scale) \(bitmap)"
  }

  func place() throws -> ImagePlace {
    try #require(
      try AndroidXImagePlaces.fractions.get().places(testDescription, bitmaps: [bitmap]).first)
  }

  /// The top left of the document that is looked at: a small picture alone, in more pixels, so that
  /// its colours are farther apart than smoothing mixes them.
  func page() throws -> PageScale {
    let box = try place().box
    return max(box.maxX, box.maxY) <= CGFloat(PageScale.small.side) ? .small : .whole
  }

  /// How far an edge may be from its place: the 1/64 of a point its table is cut to moves the box,
  /// and the picture by that times its aspect ratio more.
  var tolerance: CGFloat {
    let tableStep: CGFloat = 1 / 64
    let width = CGFloat(bitmap.width)
    let height = CGFloat(bitmap.height)
    // Only a proportional scale carries a loss from one axis to the other.
    let aspectRatio = scale == .fillBounds ? 0 : max(width / height, height / width)
    return (1 + aspectRatio) * tableStep
  }

  /// How the edges and the parts of the picture on `page` differ from the expected ones; nil when
  /// they do not.
  func difference(from page: PlacementPixels) throws -> String? {
    let place = try place()
    let pixelsPerPoint = CGFloat(try self.page().pixelsPerPoint)
    let painted = page.paintedBounds(pixelsPerPoint: pixelsPerPoint)
    guard let expected = place.visiblePicture, expected.width > tolerance else {
      let isNothing = painted.map { $0.width <= tolerance } ?? true
      return isNothing ? nil : "\(painted as Any) is painted, expected nothing"
    }
    guard let painted else { return "nothing is painted, expected \(expected)" }
    let rounding = tolerance + Self.channelRounding / pixelsPerPoint
    let inward = rounding + Self.coverageLostTwice / pixelsPerPoint
    let isInPlace =
      page.edgeSmoothing == .none
      ? Self.fillsPixels(painted, of: place, within: rounding, pixelsPerPoint: pixelsPerPoint)
      : expected.insetBy(dx: -rounding, dy: -rounding).contains(painted)
        && painted.insetBy(dx: -inward, dy: -inward).contains(expected)
    guard isInPlace else { return "\(painted) is painted, expected \(expected)" }
    let part = page.pixelsOfPart(
      of: place, pixelsPerPoint: pixelsPerPoint, tolerance: tolerance)
    // The edges alone do not tell which part of its picture a crop shows.
    guard scale != .crop || part.judged > 0 else { return "no pixel tells the part of the picture" }
    return part.wrong == 0 ? nil : "wrong part of the picture: \(part.wrong) px"
  }

  /// Whether `painted` is every pixel that the part of the picture in its box touches and no other.
  /// The picture may end `tolerance` away from its place; the box cuts it where it is.
  private static func fillsPixels(
    _ painted: CGRect, of place: ImagePlace, within tolerance: CGFloat, pixelsPerPoint: CGFloat
  ) -> Bool {
    func pixels(_ edge: CGFloat) -> CGFloat {
      // A sum of `float` lengths that should be whole counts as whole.
      let pixels = edge * pixelsPerPoint
      return abs(pixels - pixels.rounded()) < 0.001 ? pixels.rounded() : pixels
    }
    func startsAt(_ edge: CGFloat, picture: CGFloat, box: CGFloat) -> Bool {
      let first = max(pixels(picture - tolerance), pixels(box)).rounded(.down)
      let last = max(pixels(picture + tolerance), pixels(box)).rounded(.down)
      return first...last ~= pixels(edge)
    }
    func endsAt(_ edge: CGFloat, picture: CGFloat, box: CGFloat) -> Bool {
      let first = min(pixels(picture - tolerance), pixels(box)).rounded(.up)
      let last = min(pixels(picture + tolerance), pixels(box)).rounded(.up)
      return first...last ~= pixels(edge)
    }
    let (picture, box) = (place.picture, place.box)
    let edges = [painted.minX, painted.minY, painted.maxX, painted.maxY].map { $0 * pixelsPerPoint }
    return edges.allSatisfy { abs($0 - $0.rounded()) <= channelRounding }
      && startsAt(painted.minX, picture: picture.minX, box: box.minX)
      && startsAt(painted.minY, picture: picture.minY, box: box.minY)
      && endsAt(painted.maxX, picture: picture.maxX, box: box.maxX)
      && endsAt(painted.maxY, picture: picture.maxY, box: box.maxY)
  }

  /// The part of a pixel that a few of a channel's 255 steps stand for.
  private static let channelRounding: CGFloat = 1 / 64
  /// Where the picture and its clip end in the same pixel, a share `s` of it is painted as `s * s`:
  /// at most a quarter less.
  private static let coverageLostTwice: CGFloat = 0.25

  static let all: [FractionalImage] = {
    // In steps: one sum of all of these takes some compilers too long to type-check.
    let frames: [[[ImageModifier]]] = paddedImages + shares + sharesOfShares + paddedParents
    var images = Self.images(of: .landscape, in: frames)
    images += Self.images(of: .line, in: linesOfOnePoint, scales: [.fillBounds])
    images += Self.images(of: .line, in: intrinsicWidths(less: 0.1, 0.2), scales: [.fillBounds])
    images += Self.images(of: .tall, in: intrinsicWidths(less: 0.2, 0.4))
    return images
  }()

  static let photos: [FractionalImage] = {
    let padded: [[[ImageModifier]]] = [[square(80) + [.padding(0.8, 0.2)]]]
    return images(of: .landscape, in: padded + shares)
  }()

  /// A line is stretched only: scaled in proportion, 1/64 of its width is more than a point of its
  /// height.
  private static func images(
    of bitmap: BitmapSize, in frames: [[[ImageModifier]]],
    scales: [ImageScale] = [.fillBounds, .fit, .crop]
  ) -> [FractionalImage] {
    frames.flatMap { frames in
      scales.map { scale in
        FractionalImage(frames: frames, bitmap: bitmap, scale: scale)
      }
    }
  }

  private static let paddedImages: [[[ImageModifier]]] = [
    [square(2) + [.padding(0.8, 0.2)]],
    [square(2) + [.padding(0.2, 0.8)]],
    [square(3) + [.padding(0.8, 1.2)]],
    [square(80) + [.padding(0.8, 0.2)]],
    [square(80) + [.padding(0.2, 0.8)]],
    // In `float`, 3 less 0.4 and then 1.6 is a little below 1.
    [square(3) + [.padding(0.2, 0.2), .padding(0.8, 0.8)]],
    // Nothing is left.
    [square(1) + [.padding(0.2, 0.8)]],
    [square(80) + [.padding(0.1, 0.2), .padding(0.3, 0.4)]],
    // What is left is a fraction just below and just above a whole point.
    [square(3) + [.padding(0.8, 1.2005)]],
    [square(3) + [.padding(0.8, 1.1995)]],
    [square(1.9995117)],
    [square(2.0004883)],
  ]

  private static let shares: [[[ImageModifier]]] = [
    [share(0.7)],
    [share(0.7) + [.padding(0.2, 0.8)]],
    [share(0.35)],
    [share(0.35) + [.padding(0.2, 0.8)]],
  ]

  /// In `float` a share of a share comes to a whole point, which `Double` stays just below.
  private static let sharesOfShares: [[[ImageModifier]]] = [
    [square(100), share(0.7), share(0.9)],
    [square(100), share(0.7), share(0.9).reversed()],
    [square(100), share(0.9), share(0.7)],
    [square(100), share(0.9), share(0.7).reversed()],
    [square(100), share(0.9), share(0.9)],
    [square(100), share(0.9), share(0.9).reversed()],
    [square(100), share(0.7), share(0.9) + [.padding(0.2, 0.8)]],
    [square(100), share(0.7), share(0.9), share(1)],
  ]

  private static let paddedParents: [[[ImageModifier]]] = [
    [square(80) + [.padding(0.2, 0.8)], share(1)]
  ]

  /// One point is left of three, by the paddings of the box around the image or by its own.
  private static let linesOfOnePoint: [[[ImageModifier]]] = {
    let padded: [ImageModifier] = [
      .width(3), .height(80), .sidePadding(left: 0.8, right: 1.2),
    ]
    let filling: [ImageModifier] = [.widthShare(1), .height(80)]
    return [[padded, filling], [filling, padded]]
  }()

  /// The share of a square, or of the 120 points that the document leaves, where a picture of its
  /// own size starts by AndroidX: from the corner of the document.
  static let unscaledStarts: [(frames: [[ImageModifier]], bitmap: BitmapSize, start: CGPoint)] = [
    ([share(0.7)], .landscape, CGPoint(x: 32, y: 42)),
    ([share(0.9) + [.padding(0, 72)]], .square, CGPoint(x: 22, y: 22)),
    ([share(0.9) + [.padding(0, 96)]], .small, CGPoint(x: 22, y: 22)),
    (
      [square(90), share(0.7) + [.padding(0.2, 0), .padding(0.8, 0)]], .landscape,
      CGPoint(x: 22, y: 32)
    ),
    ([square(100), share(0.7), share(0.9)], .odd, CGPoint(x: 36, y: 36)),
    ([square(100), share(0.9), share(0.7)], .odd, CGPoint(x: 36, y: 36)),
    ([square(100), share(0.9), share(0.9)], .odd, CGPoint(x: 45, y: 45)),
  ]

  /// The bitmap's own width with two paddings at its right.
  private static func intrinsicWidths(less first: Float, _ second: Float) -> [[[ImageModifier]]] {
    [ImageModifier.leastWidth, .greatestWidth].map { width in
      [
        [
          width, .sidePadding(left: 0, right: first), .sidePadding(left: 0, right: second),
          .height(80),
        ]
      ]
    }
  }

  private static func square(_ side: Float) -> [ImageModifier] { [.width(side), .height(side)] }

  private static func share(_ share: Float) -> [ImageModifier] {
    [.widthShare(share), .heightShare(share)]
  }
}

// MARK: - The document

extension ImagePlacementDocument {
  /// The first of the boxes around the image; each has an id for itself and one for its content.
  private static let firstFrameID = 20

  static func data(
    _ image: FractionalImage, stored orientation: StoredOrientation = .upright
  ) throws -> Data {
    let boxes = image.frames.dropLast()
    let imageModifiers = image.frames.last ?? []
    let photo = try PlacementBitmap.png(image.bitmap, stored: orientation)
    return try document([orientation.storedSize(of: image.bitmap)], pngs: [photo]) { wire in
      for (index, modifiers) in boxes.enumerated() {
        box(firstFrameID + 2 * index, in: wire) { write(modifiers, in: wire) }
      }
      self.image(0, image.scale, in: wire) { write(imageModifiers, in: wire) }
      wire.end(2 * boxes.count)
    }
  }

  /// Opens a box, which two `end`s close.
  private static func box(_ boxID: Int, in wire: NativeTestWire, modifiers: () -> Void) {
    wire.u8(NativeSwiftWireOpcode.layoutBox).declare(boxID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    modifiers()
    wire.u8(NativeSwiftWireOpcode.layoutContent).declare(boxID + NativeTestWire.contentIDOffset)
  }

  private static func write(_ modifiers: [ImageModifier], in wire: NativeTestWire) {
    typealias Op = NativeSwiftWireOpcode
    typealias Dimension = NativeSwiftDimensionType
    for modifier in modifiers {
      switch modifier {
      case .width(let points): wire.u8(Op.modifierWidth).int(Dimension.exact).float(points)
      case .height(let points): wire.u8(Op.modifierHeight).int(Dimension.exact).float(points)
      case .widthShare(let share): wire.u8(Op.modifierWidth).int(Dimension.fill).float(share)
      case .heightShare(let share): wire.u8(Op.modifierHeight).int(Dimension.fill).float(share)
      case .leastWidth: wire.u8(Op.modifierWidth).int(Dimension.intrinsicMin).float(0)
      case .greatestWidth: wire.u8(Op.modifierWidth).int(Dimension.intrinsicMax).float(0)
      case .padding(let before, let after):
        wire.u8(Op.modifierPadding).float(before).float(before).float(after).float(after)
      case .sidePadding(let left, let right):
        wire.u8(Op.modifierPadding).float(left).float(0).float(right).float(0)
      }
    }
  }
}
