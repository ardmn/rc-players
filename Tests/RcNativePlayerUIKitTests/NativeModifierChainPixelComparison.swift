import CoreGraphics
import Foundation
import Testing

/// An image as premultiplied 8-bit sRGB RGBA pixels, top row first.
struct RGBAImage {
  static let bytesPerPixel = 4

  let width: Int
  let height: Int
  var bytes: [UInt8]

  init(width: Int, height: Int, bytes: [UInt8]) {
    precondition(bytes.count == width * height * Self.bytesPerPixel, "not \(width)×\(height) RGBA")

    self.width = width
    self.height = height
    self.bytes = bytes
  }

  init(_ image: CGImage) throws {
    let (width, height) = (image.width, image.height)
    let bytesPerRow = width * Self.bytesPerPixel
    var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try bytes.withUnsafeMutableBytes { buffer in
      let context = try #require(
        CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: bytesPerRow, space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    self.init(width: width, height: height, bytes: bytes)
  }

  /// The RGBA bytes of the pixel in column `x` of row `y`.
  func pixel(x: Int, y: Int) -> [UInt8] {
    let offset = byteOffset(x: x, y: y)
    return Array(bytes[offset..<offset + Self.bytesPerPixel])
  }

  mutating func setPixel(x: Int, y: Int, _ rgba: [UInt8]) {
    let offset = byteOffset(x: x, y: y)
    bytes.replaceSubrange(offset..<offset + Self.bytesPerPixel, with: rgba)
  }

  private func byteOffset(x: Int, y: Int) -> Int {
    precondition((0..<width).contains(x) && (0..<height).contains(y), "(\(x),\(y)) outside")

    return (y * width + x) * Self.bytesPerPixel
  }
}

/// Compares a platform frame with an AndroidX golden: a flat golden pixel by itself, a crisp one
/// exactly where the frame is crisp too, any other by the frame's nearby pixels. A wrong feature
/// one pixel in size is below what it reports.
enum ChainPixelComparison {
  /// Skia and Core Graphics antialias edges differently, so a golden pixel beside an edge matches
  /// a close frame pixel within this radius. A golden pixel with no edge within the same radius
  /// is flat: no edge blend can reach it, so it is compared by itself.
  static let neighbourhoodRadius = 1
  /// Per-channel slack for flat golden pixels and frame pixels beside an edge: Core Graphics
  /// leaves some coverage beside a rounded edge Skia paints solid (seed-079 on AppKit). Palette
  /// colours differ by 255 in a channel, so it never accepts a wrong crisp pixel.
  static let channelTolerance = 48

  /// A platform frame of another width than the golden, or too short to hold it from its row
  /// offset.
  struct FrameCannotHoldTheGolden: Error, CustomStringConvertible {
    let frame: (width: Int, height: Int)
    let golden: (width: Int, height: Int)
    let rowOffset: Int

    var description: String {
      "frame \(frame.width)×\(frame.height) cannot hold the golden's "
        + "\(golden.width)×\(golden.height) from row \(rowOffset)"
    }
  }

  /// A golden pixel the frame gets wrong: `x` is the column of both, `y` the frame's row.
  struct Mismatch {
    let x: Int
    let y: Int
    let expected: [UInt8]
    let actual: [UInt8]
  }

  /// The golden pixels `actual` gets wrong next to another wrong one, the golden's top row being
  /// `actual`'s row `rowOffset`; throws when `actual` cannot hold the golden there.
  static func mismatches(expected: RGBAImage, actual: RGBAImage, rowOffset: Int = 0) throws
    -> [Mismatch]
  {
    guard actual.width == expected.width, rowOffset >= 0,
      actual.height >= expected.height + rowOffset
    else {
      throw FrameCannotHoldTheGolden(
        frame: (actual.width, actual.height), golden: (expected.width, expected.height),
        rowOffset: rowOffset)
    }

    let differing = differingPixels(expected: expected, actual: actual, rowOffset: rowOffset)
    let positions = Set(differing.map { [$0.x, $0.y] })
    let adjacent = differing.filter { pixel in
      (-1...1).contains { dy in
        (-1...1).contains { dx in
          (dx, dy) != (0, 0) && positions.contains([pixel.x + dx, pixel.y + dy])
        }
      }
    }
    return adjacent
  }

  private static func differingPixels(expected: RGBAImage, actual: RGBAImage, rowOffset: Int)
    -> [Mismatch]
  {
    var differing: [Mismatch] = []
    let comparedRows = rowOffset..<(rowOffset + expected.height)
    for y in 0..<expected.height {
      for x in 0..<expected.width {
        let wanted = expected.pixel(x: x, y: y)
        let actualY = y + rowOffset
        let got = actual.pixel(x: x, y: actualY)
        let mismatch = Mismatch(x: x, y: actualY, expected: wanted, actual: got)
        let matches =
          isFlat(expected, x: x, y: y)
          ? isClose(wanted, got)
          : matchesEdgePixel(wanted, in: actual, x: x, y: actualY, rows: comparedRows)
        if !matches { differing.append(mismatch) }
      }
    }
    return differing
  }

  private static func isClose(_ wanted: [UInt8], _ got: [UInt8]) -> Bool {
    !zip(wanted, got).contains { abs(Int($0) - Int($1)) > channelTolerance }
  }

  /// Whether a pixel is a whole palette colour (opaque, each channel off or full) rather than an
  /// antialiased blend.
  private static func isCrisp(_ rgba: [UInt8]) -> Bool {
    rgba.allSatisfy { $0 == 0 || $0 == UInt8.max } && rgba[3] == UInt8.max
  }

  /// Whether the frame matches a golden edge pixel at `x`, `y`: exactly when both are crisp, else
  /// by a close pixel within `neighbourhoodRadius`. Only frame rows inside the golden's `rows`
  /// count: the frame paints other rows of the document there, which the golden does not show.
  private static func matchesEdgePixel(
    _ wanted: [UInt8], in image: RGBAImage, x: Int, y: Int, rows: Range<Int>
  ) -> Bool {
    let got = image.pixel(x: x, y: y)
    if isCrisp(wanted) && isCrisp(got) { return got == wanted }

    let radius = neighbourhoodRadius
    return (max(rows.lowerBound, y - radius)...min(rows.upperBound - 1, y + radius)).contains {
      neighbourY in
      (max(0, x - radius)...min(image.width - 1, x + radius)).contains { neighbourX in
        isClose(wanted, image.pixel(x: neighbourX, y: neighbourY))
      }
    }
  }

  /// Whether every in-bounds neighbour of `x`, `y` in `image` has its exact colour.
  private static func isFlat(_ image: RGBAImage, x: Int, y: Int) -> Bool {
    let center = image.pixel(x: x, y: y)
    let radius = neighbourhoodRadius
    for neighbourY in max(0, y - radius)...min(image.height - 1, y + radius) {
      for neighbourX in max(0, x - radius)...min(image.width - 1, x + radius)
      where image.pixel(x: neighbourX, y: neighbourY) != center {
        return false
      }
    }
    return true
  }
}

extension ModifierChainDocument.Color {
  /// The colour as opaque 8-bit RGBA.
  var rgba: [UInt8] { channels.map { UInt8($0 * Float(UInt8.max)) } + [UInt8.max] }
}
