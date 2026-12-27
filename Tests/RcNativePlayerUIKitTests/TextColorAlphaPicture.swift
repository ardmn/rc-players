#if canImport(UIKit)
  import Testing
  import UIKit

  /// An opaque picture, one pixel per point.
  struct DrawnPicture: Equatable {
    /// Red, green and blue, in 0...255.
    typealias Pixel = SIMD3<Double>

    static let white = Pixel(repeating: Double(UInt8.max))
    static let yellow = Pixel(white.x, white.y, 0)
    private static let bytesPerPixel = 4

    private let pixels: [Pixel]

    /// The part of `view` inside `frame`, on white.
    @MainActor init(of view: UIView, in frame: CGRect) throws {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let rendered = UIGraphicsImageRenderer(bounds: frame, format: format).image { context in
        UIColor.white.setFill()
        context.fill(frame)
        view.layer.render(in: context.cgContext)
      }
      let image = try #require(rendered.cgImage)
      var bytes = [UInt8](repeating: 0, count: image.width * image.height * Self.bytesPerPixel)
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: UInt8.bitWidth, bytesPerRow: image.width * Self.bytesPerPixel,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      pixels = stride(from: 0, to: bytes.count, by: Self.bytesPerPixel).map { start in
        Pixel(Double(bytes[start]), Double(bytes[start + 1]), Double(bytes[start + 2]))
      }
    }

    /// How far black text darkens the full red behind it, in 0...255.
    var strongestInk: Int { Int(Self.white.x - (pixels.map(\.x).min() ?? Self.white.x)) }
    var strongestBlue: Int { Int(pixels.map(\.z).max() ?? 0) }

    /// The largest difference between two channels of one pixel: 0 in a grey picture.
    var strongestTint: Double { pixels.map { $0.max() - $0.min() }.max() ?? 0 }

    /// The largest difference of a channel from `backdrop`: 0 when nothing is drawn on it.
    func strength(over backdrop: Pixel) -> Double {
      pixels.map { Self.largestChannel(of: $0 - backdrop) }.max() ?? 0
    }

    /// The largest difference of a channel from what `opaque`, drawn over `backdrop`, becomes at
    /// `alpha`.
    func error(asFadeOf opaque: DrawnPicture, to alpha: UInt8, over backdrop: Pixel) -> Double {
      let opacity = Double(alpha) / Double(UInt8.max)
      return zip(pixels, opaque.pixels).map { drawn, opaquePixel in
        Self.largestChannel(of: drawn - (backdrop + (opaquePixel - backdrop) * opacity))
      }.max() ?? 0
    }

    private static func largestChannel(of difference: Pixel) -> Double {
      max(difference.max(), -difference.min())
    }
  }
#endif
