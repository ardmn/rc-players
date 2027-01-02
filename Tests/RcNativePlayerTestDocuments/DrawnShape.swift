import CoreGraphics
import Foundation

/// A rectangle with round corners of one radius; a radius of 0 is a plain rectangle.
public struct RoundedShape: Sendable {
  public let frame: CGRect
  public let radius: CGFloat

  public init(_ frame: CGRect, radius: CGFloat = 0) {
    self.frame = frame
    self.radius = radius
  }

  /// How far `point` is outside the edge; negative inside.
  public func distance(to point: CGPoint) -> CGFloat {
    let acrossFromCorner = abs(point.x - frame.midX) - (frame.width / 2 - radius)
    let downFromCorner = abs(point.y - frame.midY) - (frame.height / 2 - radius)
    let beyondCorner = hypot(max(acrossFromCorner, 0), max(downFromCorner, 0))
    return beyondCorner + min(max(acrossFromCorner, downFromCorner), 0) - radius
  }

  /// The four places `radius` cuts off, in the order top left, top right, bottom left, bottom right.
  public var cornerSquares: [CGRect] {
    [frame.minY, frame.maxY - radius].flatMap { top in
      [frame.minX, frame.maxX - radius].map { left in
        CGRect(x: left, y: top, width: radius, height: radius)
      }
    }
  }

  public func scaled(by scale: CGFloat) -> RoundedShape {
    RoundedShape(
      frame.applying(CGAffineTransform(scaleX: scale, y: scale)), radius: radius * scale)
  }
}

/// The pixels of a picture, from its top left corner.
public struct DrawnPixels: Sendable {
  public struct Pixel: Sendable {
    public let red: Int
    public let green: Int
    public let blue: Int
    public let alpha: Int

    public init(red: Int, green: Int, blue: Int, alpha: Int) {
      (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }

    /// The channels over a white page.
    var overWhite: [Int] { [red, green, blue].map { $0 + Int(UInt8.max) - alpha } }

    /// The largest difference between a channel here and there.
    public func difference(from other: Pixel) -> Int {
      zip(overWhite, other.overWhite).map { abs($0 - $1) }.max() ?? 0
    }
  }

  public struct NoBitmap: Error {}

  /// A pixel's centre is at least this far from an edge to be judged: smoothing reaches one pixel.
  public static let smoothedWidth: CGFloat = 1

  public let width: Int
  public let height: Int
  private let bytes: [UInt8]
  private static let bytesPerPixel = 4

  public init(_ image: CGImage) throws {
    let bitsPerChannel = 8
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: bitsPerChannel,
        bytesPerRow: image.width * Self.bytesPerPixel, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw NoBitmap() }

    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let drawn = context.data else { throw NoBitmap() }

    width = image.width
    height = image.height
    bytes = Array(
      UnsafeRawBufferPointer(start: drawn, count: width * height * Self.bytesPerPixel))
  }

  public subscript(x: Int, y: Int) -> Pixel {
    let first = (y * width + x) * Self.bytesPerPixel
    return Pixel(
      red: Int(bytes[first]), green: Int(bytes[first + 1]), blue: Int(bytes[first + 2]),
      alpha: Int(bytes[first + 3]))
  }

  /// The pixels whose centres are in `area` and satisfy `condition`, which gets each with its centre.
  public func points(
    in area: CGRect, where condition: (Pixel, CGPoint) -> Bool
  ) -> [CGPoint] {
    let shown = area.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    guard !shown.isEmpty else { return [] }

    // Pixel `n` has its centre at `n + 0.5`.
    func index(from edge: CGFloat) -> Int { Int((edge - 0.5).rounded(.up)) }
    let columns = index(from: shown.minX)..<index(from: shown.maxX)
    let rows = index(from: shown.minY)..<index(from: shown.maxY)
    return rows.flatMap { y in
      columns.compactMap { x in
        let centre = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
        return condition(self[x, y], centre) ? centre : nil
      }
    }
  }
}
