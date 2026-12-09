import CoreGraphics
import Testing

/// Where a drawing puts ink on a transparent bitmap of one pixel per point.
enum DrawnInk {
  /// RGBA, 8 bits a component, alpha last.
  private static let bytesPerPixel = 4
  private static let bitsPerComponent = 8
  private static let alphaOffsetInPixel = 3

  /// The full-height box from the leftmost to the rightmost column `draw` inks on a transparent
  /// `size` bitmap, or nil when it inks none or `size` is empty.
  static func columns(size: CGSize, draw: (CGContext) -> Void) throws -> CGRect? {
    let width = Int(size.width.rounded(.up))
    let height = Int(size.height.rounded(.up))
    guard width > 0, height > 0 else { return nil }

    var bitmap = [UInt8](repeating: 0, count: width * height * bytesPerPixel)
    try bitmap.withUnsafeMutableBytes { bytes in
      let context = try #require(
        CGContext(
          data: bytes.baseAddress, width: width, height: height,
          bitsPerComponent: bitsPerComponent, bytesPerRow: width * bytesPerPixel,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      draw(context)
    }
    let inkedColumns = (0..<width).filter { column in
      (0..<height).contains { row in
        bitmap[(row * width + column) * bytesPerPixel + alphaOffsetInPixel] != 0
      }
    }
    guard let first = inkedColumns.first, let last = inkedColumns.last else { return nil }

    return CGRect(
      x: CGFloat(first), y: 0, width: CGFloat(last + 1 - first), height: CGFloat(height))
  }
}
