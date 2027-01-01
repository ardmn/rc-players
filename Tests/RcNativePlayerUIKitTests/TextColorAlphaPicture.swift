#if canImport(UIKit)
  import Testing
  import UIKit

  /// An opaque picture at the scale of the screen.
  struct DrawnPicture: Equatable {
    /// Red, green and blue, in 0...255.
    typealias Pixel = SIMD3<Double>

    static let white = Pixel(repeating: Double(UInt8.max))
    static let yellow = Pixel(white.x, white.y, 0)

    private let frame: CGRect
    private let pixelsPerRow: Int
    /// Red, green, blue and alpha of each pixel, a byte each, from the lowest bits up.
    private let pixels: [UInt32]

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
      var drawnPixels = [UInt32](repeating: 0, count: image.width * image.height)
      try drawnPixels.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: UInt8.bitWidth, bytesPerRow: image.width * MemoryLayout<UInt32>.size,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      self.frame = frame
      pixelsPerRow = image.width
      pixels = drawnPixels
    }

    /// The pixels of each row that differs from the row above it. The others add nothing to what the
    /// checks below look for, and comparing whole rows is fast in an unoptimized build too.
    private var changedRows: [Range<Int>] {
      pixels.withUnsafeBufferPointer { pixels in
        guard let start = pixels.baseAddress else { return [] }
        let rowStarts = stride(from: 0, to: pixels.count, by: pixelsPerRow)
        return rowStarts.filter { row in
          row == 0
            || memcmp(
              start + row, start + row - pixelsPerRow, pixelsPerRow * MemoryLayout<UInt32>.size)
              != 0
        }.map { $0..<$0 + pixelsPerRow }
      }
    }

    /// Each colour of the picture once, in the order of its first pixel. A picture has few, so the
    /// checks below work on these and not on every pixel.
    private var colors: [Pixel] {
      var distinctPixels: [UInt32] = []
      var seenPixels: Set<UInt32> = []
      var previousPixel: UInt32?
      for row in changedRows {
        for pixel in pixels[row] where pixel != previousPixel {
          previousPixel = pixel
          if seenPixels.insert(pixel).inserted { distinctPixels.append(pixel) }
        }
      }
      return distinctPixels.map(Self.color)
    }

    /// Each pair of a colour here and the colour `other` has at the same place, once.
    private func colorPairs(with other: DrawnPicture) -> [(own: Pixel, other: Pixel)] {
      var pairs: Set<SIMD2<UInt32>> = []
      var (previousPixel, previousOther): (UInt32?, UInt32?) = (nil, nil)
      for row in Set(changedRows).union(other.changedRows) {
        for index in row
        where pixels[index] != previousPixel || other.pixels[index] != previousOther {
          (previousPixel, previousOther) = (pixels[index], other.pixels[index])
          pairs.insert(SIMD2(pixels[index], other.pixels[index]))
        }
      }
      return pairs.map { (Self.color(of: $0.x), Self.color(of: $0.y)) }
    }

    private static func color(of pixel: UInt32) -> Pixel {
      let channels = (0..<Pixel.scalarCount).map { index in
        Double(UInt8(truncatingIfNeeded: pixel >> (index * UInt8.bitWidth)))
      }
      return Pixel(channels)
    }

    /// How far black text darkens the full red behind it, in 0...255.
    var strongestInk: Int { Int(Self.white.x - (colors.map(\.x).min() ?? Self.white.x)) }
    var strongestBlue: Int { Int(colors.map(\.z).max() ?? 0) }

    /// The largest difference between two channels of one pixel: 0 in a grey picture.
    var strongestTint: Double { colors.map { $0.max() - $0.min() }.max() ?? 0 }

    /// The largest difference of a channel from `backdrop`: 0 when nothing is drawn on it.
    func strength(over backdrop: Pixel) -> Double {
      colors.map { Self.largestChannel(of: $0 - backdrop) }.max() ?? 0
    }

    /// The frame, in the view, of the pixels at least `strength` away from white.
    func frameOfInk(ofAtLeast strength: Double) -> CGRect {
      let paperPixels = Set(pixels).filter {
        Self.largestChannel(of: Self.color(of: $0) - Self.white) < strength
      }
      let inkedPixels = pixels.indices.filter { !paperPixels.contains(pixels[$0]) }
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
      let strongestColor = colors.max {
        Self.largestChannel(of: $0 - Self.white) < Self.largestChannel(of: $1 - Self.white)
      }
      return Self.largestChannel(of: (strongestColor ?? Self.white) - ink)
    }

    /// The largest difference of a channel from what `opaque`, drawn over `backdrop`, becomes at
    /// `alpha`.
    func error(asFadeOf opaque: DrawnPicture, to alpha: UInt8, over backdrop: Pixel) -> Double {
      let opacity = Double(alpha) / Double(UInt8.max)
      return colorPairs(with: opaque).map { drawn, opaqueColor in
        Self.largestChannel(of: drawn - (backdrop + (opaqueColor - backdrop) * opacity))
      }.max() ?? 0
    }

    private static func largestChannel(of difference: Pixel) -> Double {
      max(difference.max(), -difference.min())
    }
  }
#endif
