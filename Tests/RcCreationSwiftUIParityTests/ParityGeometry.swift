#if canImport(SwiftUI)
  import CoreGraphics
  import Foundation

  /// Where each ``ParityColor`` is painted in a capture, in points: captures at different scales
  /// compare directly.
  struct ParityGeometry: Equatable, CustomStringConvertible {
    /// One colour's painted area.
    struct Region: Equatable {
      /// The smallest rectangle holding every pixel of the colour.
      let bounds: CGRect
      /// The share of `bounds` painted in the colour, 0...1: 1 for an opaque axis-aligned fill.
      let coverage: Double
    }

    let regions: [ParityColor: Region]

    var description: String {
      ParityColor.allCases.compactMap { color in
        regions[color].map { "\(color.rawValue): \($0.bounds) (\($0.coverage))" }
      }.joined(separator: ", ")
    }

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// A pixel is a palette colour when it is this opaque (of 255) ...
    static let minimumAlpha = 230
    /// ... and each channel is within this distance (of 255) of the colour's.
    static let channelTolerance = 40

    /// - Parameters:
    ///   - image: The capture.
    ///   - pointWidth: The width the capture shows, in points.
    init(_ image: CGImage, pointWidth: CGFloat) {
      let pointsPerPixel = pointWidth / CGFloat(image.width)
      let width = image.width
      let height = image.height
      let bytesPerPixel = 4
      var pixels = [UInt8](repeating: 0, count: width * height * bytesPerPixel)
      pixels.withUnsafeMutableBytes { buffer in
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * bytesPerPixel, space: Self.sRGB,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
      var extents: [ParityColor: (minX: Int, minY: Int, maxX: Int, maxY: Int, count: Int)] = [:]
      for y in 0..<height {
        for x in 0..<width {
          let offset = (y * width + x) * bytesPerPixel
          let alpha = Int(pixels[offset + 3])
          guard alpha >= Self.minimumAlpha,
            let color = Self.paletteColor(
              red: Int(pixels[offset]) * 255 / alpha, green: Int(pixels[offset + 1]) * 255 / alpha,
              blue: Int(pixels[offset + 2]) * 255 / alpha)
          else { continue }
          let extent = extents[color] ?? (x, y, x, y, 0)
          extents[color] = (
            min(extent.minX, x), min(extent.minY, y), max(extent.maxX, x), max(extent.maxY, y),
            extent.count + 1
          )
        }
      }
      regions = extents.mapValues { extent in
        let bounds = CGRect(
          x: extent.minX, y: extent.minY, width: extent.maxX - extent.minX + 1,
          height: extent.maxY - extent.minY + 1)
        let coverage = Double(extent.count) / Double(bounds.width * bounds.height)
        return Region(
          bounds: bounds.applying(CGAffineTransform(scaleX: pointsPerPixel, y: pointsPerPixel)),
          coverage: coverage)
      }
    }

    private static func paletteColor(red: Int, green: Int, blue: Int) -> ParityColor? {
      ParityColor.allCases.first { color in
        let expected = color.components
        return abs(red - Int(expected.red * 255)) <= channelTolerance
          && abs(green - Int(expected.green * 255)) <= channelTolerance
          && abs(blue - Int(expected.blue * 255)) <= channelTolerance
      }
    }

    /// Why `self` differs from `reference` by more than `tolerance` points on any edge, or by
    /// more than `coverageTolerance` in any colour's coverage; `nil` when it matches.
    func mismatch(
      from reference: ParityGeometry, tolerance: CGFloat, coverageTolerance: Double
    ) -> String? {
      var problems: [String] = []
      for color in ParityColor.allCases {
        switch (reference.regions[color], regions[color]) {
        case (nil, nil): continue
        case (let expected?, nil):
          problems.append("\(color.rawValue) missing, expected \(expected.bounds)")
        case (nil, let actual?): problems.append("\(color.rawValue) unexpected at \(actual.bounds)")
        case (let expected?, let actual?):
          let edges = [
            (expected.bounds.minX, actual.bounds.minX), (expected.bounds.minY, actual.bounds.minY),
            (expected.bounds.maxX, actual.bounds.maxX), (expected.bounds.maxY, actual.bounds.maxY),
          ]
          if edges.contains(where: { expected, actual in abs(expected - actual) > tolerance }) {
            problems.append("\(color.rawValue) at \(actual.bounds), expected \(expected.bounds)")
          }
          if expected.coverage - actual.coverage > coverageTolerance {
            problems.append(
              "\(color.rawValue) covers \(actual.coverage), expected \(expected.coverage)")
          }
        }
      }
      return problems.isEmpty ? nil : problems.joined(separator: "; ")
    }
  }
#endif
