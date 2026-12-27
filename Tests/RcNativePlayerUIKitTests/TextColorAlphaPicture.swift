#if canImport(UIKit)
  import Testing
  import UIKit

  /// An opaque picture at the scale of the screen.
  struct DrawnPicture: Equatable {
    /// Red, green and blue, in 0...255.
    typealias Pixel = SIMD3<Double>

    static let white = Pixel(repeating: Double(UInt8.max))
    static let yellow = Pixel(white.x, white.y, 0)
    private static let bytesPerPixel = 4

    private let frame: CGRect
    private let pixelsPerRow: Int
    private let pixels: [Pixel]

    /// The part of `view` inside `frame`, on white.
    @MainActor init(of view: UIView, in frame: CGRect) throws {
      let format = UIGraphicsImageRendererFormat()
      // A layer's own picture has this scale, and drawing it smaller overshoots at the edges.
      format.scale = view.traitCollection.displayScale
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
      self.frame = frame
      pixelsPerRow = image.width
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

    /// The frame, in the view, of the pixels at least `strength` away from white.
    func frameOfInk(ofAtLeast strength: Double) -> CGRect {
      let inkedPixels = pixels.indices.filter {
        Self.largestChannel(of: pixels[$0] - Self.white) >= strength
      }
      let columns = inkedPixels.map { $0 % pixelsPerRow }
      guard
        let left = columns.min(), let right = columns.max(),
        let first = inkedPixels.first, let last = inkedPixels.last
      else { return .null }

      let (top, bottom) = (first / pixelsPerRow, last / pixelsPerRow)
      let pixelSide = frame.width / CGFloat(pixelsPerRow)
      return CGRect(
        x: frame.minX + CGFloat(left) * pixelSide, y: frame.minY + CGFloat(top) * pixelSide,
        width: CGFloat(right - left + 1) * pixelSide,
        height: CGFloat(bottom - top + 1) * pixelSide)
    }

    /// How far the pixel that differs most from white is from `color` drawn on white.
    func error(asInkOf color: WireColor) -> Double {
      let channels = color.channels.map { Double($0) }
      let opaqueInk = Pixel(channels[0], channels[1], channels[2]) * Self.white.x
      let ink = Self.white + (opaqueInk - Self.white) * channels[3]
      let strongestPixel = pixels.max {
        Self.largestChannel(of: $0 - Self.white) < Self.largestChannel(of: $1 - Self.white)
      }
      return Self.largestChannel(of: (strongestPixel ?? Self.white) - ink)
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
