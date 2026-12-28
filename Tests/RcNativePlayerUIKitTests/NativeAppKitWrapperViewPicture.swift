#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// The places of the colors in a player's picture.
  struct WrapperPicture {
    private static let bytesPerPixel = 4
    /// How far a channel of a drawn color may be from the document's, for color matching.
    private static let channelTolerance = 26  // lint-ok: R13 a tenth of an 8-bit channel
    private let bytes: [UInt8]
    private let width: Int
    private let height: Int
    private let pixelsPerPoint: CGFloat

    init(_ image: CGImage, pointsWide: CGFloat) throws {
      width = image.width
      height = image.height
      pixelsPerPoint = CGFloat(image.width) / pointsWide
      let bitsPerChannel = 8
      let bytesPerRow = image.width * Self.bytesPerPixel
      var drawn = [UInt8](repeating: 0, count: bytesPerRow * image.height)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      try drawn.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: bitsPerChannel, bytesPerRow: bytesPerRow, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      bytes = drawn
    }

    /// The smallest rectangle around every pixel of `color`, in points, or nil without one.
    func bounds(of color: WrapperColor) -> CGRect? {
      let channels = color.channels.map { Int($0 * Float(UInt8.max)) }
      var (minX, minY, maxX, maxY) = (width, height, -1, -1)
      for y in 0..<height {
        for x in 0..<width {
          let pixel = (y * width + x) * Self.bytesPerPixel
          let isColor = channels.indices.allSatisfy {
            abs(Int(bytes[pixel + $0]) - channels[$0]) <= Self.channelTolerance
          }
          guard isColor else { continue }

          (minX, maxX) = (min(minX, x), max(maxX, x))
          (minY, maxY) = (min(minY, y), max(maxY, y))
        }
      }
      guard maxX >= 0 else { return nil }

      return CGRect(
        x: CGFloat(minX) / pixelsPerPoint, y: CGFloat(minY) / pixelsPerPoint,
        width: CGFloat(maxX - minX + 1) / pixelsPerPoint,
        height: CGFloat(maxY - minY + 1) / pixelsPerPoint)
    }
  }
#endif
