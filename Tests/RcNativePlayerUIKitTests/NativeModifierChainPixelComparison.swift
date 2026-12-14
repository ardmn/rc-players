import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// An image as premultiplied 8-bit sRGB RGBA pixels, top row first.
struct RGBAImage: Equatable {
  let width: Int
  let height: Int
  var bytes: [UInt8]

  init(width: Int, height: Int, bytes: [UInt8]) {
    self.width = width
    self.height = height
    self.bytes = bytes
  }

  init(_ image: CGImage) throws {
    let (width, height) = (image.width, image.height)
    let bytesPerRow = width * 4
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

  init(png: Data) throws {
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    try self.init(try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
  }

  func pixel(x: Int, y: Int) -> [UInt8] {
    let offset = (y * width + x) * 4
    return Array(bytes[offset..<offset + 4])
  }

  mutating func setPixel(x: Int, y: Int, _ rgba: [UInt8]) {
    let offset = (y * width + x) * 4
    bytes.replaceSubrange(offset..<offset + 4, with: rgba)
  }
}

/// Compares a platform frame with an AndroidX golden where the golden is flat or a whole palette
/// colour: exactly where the frame is crisp too, else by the frame's nearby pixels.
enum ChainPixelComparison {
  /// Skia and Core Graphics antialias edges differently, so a pixel is compared only when its
  /// whole 3×3 neighbourhood in the golden is one colour; a pixel that far from any edge is fully
  /// covered on both sides.
  static let neighbourhoodRadius = 1
  /// Per-channel slack for a flat golden pixel and for a blended frame pixel beside an edge: Core
  /// Graphics leaves a little coverage beside a rounded edge Skia paints solid (seed-079). Palette
  /// colours differ by 255 in some channel, so it never accepts a wrong crisp pixel.
  static let channelTolerance = 48

  /// A platform frame too narrow or too short to hold the golden from its row offset.
  struct FrameCannotHoldTheGolden: Error, CustomStringConvertible {
    let frame: (width: Int, height: Int)
    let golden: (width: Int, height: Int)
    let rowOffset: Int

    var description: String {
      "frame \(frame.width)×\(frame.height) cannot hold the golden's "
        + "\(golden.width)×\(golden.height) from row \(rowOffset)"
    }
  }

  struct Mismatch: Equatable {
    let x: Int
    let y: Int
    let expected: [UInt8]
    let actual: [UInt8]
  }

  /// Golden pixels the frame, `rowOffset` rows down, gets wrong beside another wrong one (a flat
  /// pixel that differs, or an edge pixel the frame gets wrong), and the compared count.
  /// `actual` must be as wide as `expected` and hold the golden's rows from `rowOffset`.
  static func mismatches(expected: RGBAImage, actual: RGBAImage, rowOffset: Int = 0) throws
    -> (mismatches: [Mismatch], compared: Int)
  {
    guard actual.width == expected.width, actual.height >= expected.height + rowOffset else {
      throw FrameCannotHoldTheGolden(
        frame: (actual.width, actual.height), golden: (expected.width, expected.height),
        rowOffset: rowOffset)
    }

    let (differing, compared) = differingPixels(
      expected: expected, actual: actual, rowOffset: rowOffset)
    let positions = Set(differing.map { [$0.x, $0.y] })
    let adjacent = differing.filter { pixel in
      (-1...1).contains { dy in
        (-1...1).contains { dx in
          (dx, dy) != (0, 0) && positions.contains([pixel.x + dx, pixel.y + dy])
        }
      }
    }
    return (adjacent, compared)
  }

  private static func differingPixels(expected: RGBAImage, actual: RGBAImage, rowOffset: Int)
    -> (differing: [Mismatch], compared: Int)
  {
    var differing: [Mismatch] = []
    var compared = 0
    for y in 0..<expected.height {
      for x in 0..<expected.width {
        let wanted = expected.pixel(x: x, y: y)
        let actualY = y + rowOffset
        let got = actual.pixel(x: x, y: actualY)
        let mismatch = Mismatch(x: x, y: actualY, expected: wanted, actual: got)
        if isFlat(expected, x: x, y: y) {
          compared += 1
          if !isClose(wanted, got) { differing.append(mismatch) }
        } else if isCrisp(wanted) {
          compared += 1
          if !matchesEdgePixel(wanted, in: actual, x: x, y: actualY) { differing.append(mismatch) }
        }
      }
    }
    return (differing, compared)
  }

  private static func isClose(_ wanted: [UInt8], _ got: [UInt8]) -> Bool {
    !zip(wanted, got).contains { abs(Int($0) - Int($1)) > channelTolerance }
  }

  /// Whether a pixel is a whole palette colour (opaque, each channel off or full) rather than an
  /// antialiased blend: a 1-2 px border has no flat pixel, but its pixels are this.
  static func isCrisp(_ rgba: [UInt8]) -> Bool {
    rgba.allSatisfy { $0 == 0 || $0 == UInt8.max } && rgba[3] == UInt8.max
  }

  /// Whether the frame's pixel at `x`, `y` matches a crisp golden pixel: exactly when it is crisp
  /// too, so a border's width and place count; when it is a blend, by a close pixel within
  /// `neighbourhoodRadius`, as the platform may antialias an edge the golden paints whole.
  private static func matchesEdgePixel(_ wanted: [UInt8], in image: RGBAImage, x: Int, y: Int)
    -> Bool
  {
    let got = image.pixel(x: x, y: y)
    guard !isCrisp(got) else { return got == wanted }

    let radius = neighbourhoodRadius
    return (max(0, y - radius)...min(image.height - 1, y + radius)).contains { neighbourY in
      (max(0, x - radius)...min(image.width - 1, x + radius)).contains { neighbourX in
        isClose(wanted, image.pixel(x: neighbourX, y: neighbourY))
      }
    }
  }

  /// Whether every in-bounds neighbour of `x`, `y` in `image` has its exact colour.
  static func isFlat(_ image: RGBAImage, x: Int, y: Int) -> Bool {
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

  /// The mismatch count, their bounds, the most frequent expected → actual colour pairs and the
  /// first few pixels.
  static func summary(_ mismatches: [Mismatch], compared: Int) -> String {
    let shownPixels = 6
    let shownPairs = 4
    let xs = mismatches.map(\.x)
    let ys = mismatches.map(\.y)
    let bounds =
      "x \(xs.min() ?? 0)...\(xs.max() ?? 0), y \(ys.min() ?? 0)...\(ys.max() ?? 0)"
    var pairCounts: [String: Int] = [:]
    for mismatch in mismatches {
      pairCounts["\(hex(mismatch.expected)) → \(hex(mismatch.actual))", default: 0] += 1
    }
    let pairs = pairCounts.sorted { $0.value > $1.value }.prefix(shownPairs)
      .map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
    let first = mismatches.prefix(shownPixels)
      .map { "(\($0.x),\($0.y)) expected \(hex($0.expected)) actual \(hex($0.actual))" }
      .joined(separator: "; ")
    return "\(mismatches.count) of \(compared) compared pixels differ in \(bounds); "
      + "pairs: \(pairs); first: \(first)"
  }

  /// `bytes` as lowercase hexadecimal, two digits per byte.
  static func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }
}

extension RGBAImage {
  /// The pixels a colour without red covers on a white page, an edge pixel counting by its share.
  var redlessCoverageOnWhite: Double {
    let full = Double(UInt8.max)
    return stride(from: 0, to: bytes.count, by: 4).reduce(0) { sum, red in
      sum + (full - Double(bytes[red])) / full
    }
  }
}

/// A document painted at one pixel per point by the platform's own player.
@MainActor enum ModifierChainPixels {
  #if canImport(UIKit)
    /// `document` laid out in a `width`×`height` point frame, right to left when `rightToLeft`,
    /// painted at one pixel per point.
    static func frame(
      _ document: Data, width: Int, height: Int, rightToLeft: Bool = false
    ) throws -> CGImage {
      let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()
      let images = snapshot.images.map {
        NativeImageResource(
          id: $0.id, width: $0.width, height: $0.height, type: $0.type, encoding: $0.encoding,
          data: $0.data)
      }
      let resources = try NativeResourceStore(
        resources: images, fonts: [], limits: .default,
        cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
      let view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: resources.images, fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      if rightToLeft { view.layoutDirection = .rightToLeft }
      view.frame = CGRect(x: 0, y: 0, width: width, height: height)
      view.layoutIfNeeded()
      // A view outside a window draws at the screen's scale; shrinking that drawing to one pixel
      // per point smears every edge by a fraction of a pixel, which the screen never does.
      drawAtOnePixelPerPoint(view)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        view.layer.render(in: context.cgContext)
      }
      return try #require(image.cgImage)
    }

    private static func drawAtOnePixelPerPoint(_ view: UIView) {
      view.contentScaleFactor = 1
      view.subviews.forEach(drawAtOnePixelPerPoint)
    }
  #elseif canImport(AppKit)
    /// `document` painted at one pixel per point in a `width`×`height` frame.
    static func frame(_ document: Data, width: Int, height: Int) throws -> CGImage {
      let png = try NativeAppKitWindowController.renderPNG(
        data: document, pixelWidth: width, pixelHeight: height, density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
  #endif
}
