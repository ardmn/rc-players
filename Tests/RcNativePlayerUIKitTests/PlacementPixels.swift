import CoreGraphics
import Foundation
import ImageIO
import Testing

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

/// How the pixels of a photo are stored; the raw value is the EXIF orientation, which says how to
/// turn them back.
enum StoredOrientation: UInt32, CaseIterable {
  case upright = 1
  case mirrored = 2
  case upsideDown = 3
  case upsideDownMirrored = 4
  case turnedLeftMirrored = 5
  case turnedLeft = 6
  case turnedRightMirrored = 7
  case turnedRight = 8

  func storedSize(of size: BitmapSize) -> BitmapSize {
    switch self {
    case .upright, .mirrored, .upsideDown, .upsideDownMirrored: size
    case .turnedLeft, .turnedLeftMirrored, .turnedRight, .turnedRightMirrored:
      BitmapSize(width: size.height, height: size.width)
    }
  }

  /// Where the stored point (`x`, `y`), both 0...1 from the top left, is seen.
  func seen(x: CGFloat, y: CGFloat) -> (x: CGFloat, y: CGFloat) {
    switch self {
    case .upright: (x, y)
    case .mirrored: (1 - x, y)
    case .upsideDown: (1 - x, 1 - y)
    case .upsideDownMirrored: (x, 1 - y)
    case .turnedLeftMirrored: (y, x)
    case .turnedLeft: (1 - y, x)
    case .turnedRightMirrored: (1 - y, 1 - x)
    case .turnedRight: (y, 1 - x)
    }
  }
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

  static func image(
    _ seenSize: BitmapSize, stored orientation: StoredOrientation = .upright
  ) throws -> CGImage {
    let size = orientation.storedSize(of: seenSize)
    var bytes: [UInt8] = []
    for y in 0..<size.height {
      for x in 0..<size.width {
        let seen = orientation.seen(
          x: (CGFloat(x) + 0.5) / CGFloat(size.width), y: (CGFloat(y) + 0.5) / CGFloat(size.height))
        let pixel = colour(x: seen.x, y: seen.y)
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

  static func png(
    _ size: BitmapSize, stored orientation: StoredOrientation = .upright
  ) throws -> Data {
    let png = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil))
    let properties = [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary
    CGImageDestinationAddImage(destination, try image(size, stored: orientation), properties)
    try #require(CGImageDestinationFinalize(destination))
    return png as Data
  }
}

// MARK: - The comparison

/// What a player painted, on a white page, one point a pixel.
struct PlacementPixels: Equatable {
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
  func colour(x: Int, y: Int, alpha: CGFloat = 1) -> PlacementColour? {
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

  /// The smallest rectangle of pixels that holds everything painted on the page; nil when nothing
  /// is.
  var paintedBounds: CGRect? {
    let painted = (0..<width * height).filter { pixel in
      bytes[pixel * 4..<pixel * 4 + 3].contains { $0 != .max }
    }
    let columns = painted.map { $0 % width }
    let rows = painted.map { $0 / width }
    guard let left = columns.min(), let right = columns.max(), let top = rows.min(),
      let bottom = rows.max()
    else { return nil }
    return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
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
