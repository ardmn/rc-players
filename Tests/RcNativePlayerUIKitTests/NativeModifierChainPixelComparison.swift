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

/// Compares a platform frame with an AndroidX golden both ways, so neither may add, lose or
/// duplicate a feature; a single differing pixel with no differing neighbour is not reported.
enum ChainPixelComparison {
  /// Skia and Core Graphics antialias edges differently, so a pixel matches a close pixel of the
  /// other image within this radius.
  static let neighbourhoodRadius = 1
  /// Per-channel slack at a golden pixel inside a flat area: the most a cell with no known
  /// difference needs (seed-043 on UIKit).
  static let flatTolerance = 4
  /// Per-channel slack at a golden pixel beside an edge, where Skia and Core Graphics blend
  /// differently: the most a cell with no known difference needs (seed-065 on AppKit and UIKit).
  static let edgeTolerance = 39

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

  /// A position where the golden and the frame disagree: `x` is the column of both, `y` the
  /// frame's row.
  struct Mismatch {
    let x: Int
    let y: Int
    let expected: [UInt8]
    let actual: [UInt8]
  }

  /// An image and the rows of it the comparison reads: all of the golden, and the frame's rows
  /// that hold it. The frame paints other rows of the document around them.
  private struct ComparedRows {
    let image: RGBAImage
    let rows: Range<Int>
  }

  /// The positions where `actual` and `expected` disagree next to another such position, the
  /// golden's top row being `actual`'s row `rowOffset`; throws when `actual` cannot hold the
  /// golden there.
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

    let differing = differingPixels(
      golden: ComparedRows(image: expected, rows: 0..<expected.height),
      frame: ComparedRows(image: actual, rows: rowOffset..<(rowOffset + expected.height)))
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

  private static func differingPixels(golden: ComparedRows, frame: ComparedRows) -> [Mismatch] {
    var differing: [Mismatch] = []
    for (goldenY, frameY) in zip(golden.rows, frame.rows) {
      for x in 0..<golden.image.width {
        let tolerance = isFlat(golden, x: x, y: goldenY) ? flatTolerance : edgeTolerance
        let matchesBothWays =
          hasMatch(x: x, y: goldenY, of: golden, in: frame, y: frameY, tolerance: tolerance)
          && hasMatch(x: x, y: frameY, of: frame, in: golden, y: goldenY, tolerance: tolerance)
        if !matchesBothWays {
          differing.append(
            Mismatch(
              x: x, y: frameY, expected: golden.image.pixel(x: x, y: goldenY),
              actual: frame.image.pixel(x: x, y: frameY)))
        }
      }
    }
    return differing
  }

  /// Whether `source`'s pixel at `x`, `y` has a match in `target` at `x`, `targetY`: a crisp pixel
  /// over a crisp one the same colour, any other a pixel within `tolerance` per channel and
  /// `neighbourhoodRadius` inside `target`'s rows: its own place, or a neighbour not held in place.
  private static func hasMatch(
    x: Int, y: Int, of source: ComparedRows, in target: ComparedRows, y targetY: Int,
    tolerance: Int
  ) -> Bool {
    let wanted = source.image.pixel(x: x, y: y)
    let got = target.image.pixel(x: x, y: targetY)
    if isCrisp(wanted) && isCrisp(got) { return got == wanted }

    return neighbourhood(of: target, x: x, y: targetY).contains { neighbourX, neighbourY in
      let isInPlace = (neighbourX, neighbourY) == (x, targetY)
      return isClose(wanted, target.image.pixel(x: neighbourX, y: neighbourY), tolerance: tolerance)
        && (isInPlace || !isHeldInPlace(x: neighbourX, y: neighbourY, of: target, by: source))
    }
  }

  /// Whether `image`'s pixel at `x`, `y` already matches `other`'s pixel at its place within
  /// `flatTolerance`; such a pixel stands for that pixel alone, so it cannot also match a
  /// neighbour (a line copied beside itself would match the original twice).
  private static func isHeldInPlace(
    x: Int, y: Int, of image: ComparedRows, by other: ComparedRows
  ) -> Bool {
    let otherY = y - image.rows.lowerBound + other.rows.lowerBound
    return isClose(
      image.image.pixel(x: x, y: y), other.image.pixel(x: x, y: otherY), tolerance: flatTolerance)
  }

  /// The positions within `neighbourhoodRadius` of `x`, `y` inside `image`'s compared rows.
  private static func neighbourhood(of image: ComparedRows, x: Int, y: Int) -> [(Int, Int)] {
    let radius = neighbourhoodRadius
    let rows = max(image.rows.lowerBound, y - radius)...min(image.rows.upperBound - 1, y + radius)
    let columns = max(0, x - radius)...min(image.image.width - 1, x + radius)
    return rows.flatMap { neighbourY in columns.map { ($0, neighbourY) } }
  }

  private static func isClose(_ wanted: [UInt8], _ got: [UInt8], tolerance: Int) -> Bool {
    !zip(wanted, got).contains { abs(Int($0) - Int($1)) > tolerance }
  }

  /// Whether every neighbour of `x`, `y` inside `image`'s compared rows has its exact colour.
  private static func isFlat(_ image: ComparedRows, x: Int, y: Int) -> Bool {
    let center = image.image.pixel(x: x, y: y)
    return neighbourhood(of: image, x: x, y: y).allSatisfy { neighbourX, neighbourY in
      image.image.pixel(x: neighbourX, y: neighbourY) == center
    }
  }

  /// Whether a pixel is a whole palette colour (opaque, each channel off or full) rather than an
  /// antialiased blend.
  private static func isCrisp(_ rgba: [UInt8]) -> Bool {
    rgba.allSatisfy { $0 == 0 || $0 == UInt8.max } && rgba[3] == UInt8.max
  }

  /// The mismatch count out of `pixelCount`, their bounds, the most frequent expected → actual
  /// colour pairs and the first few pixels.
  static func summary(_ mismatches: [Mismatch], of pixelCount: Int) -> String {
    let shownPixels = 6
    let shownPairs = 4
    let hex: ([UInt8]) -> String = ChainGoldenManifest.hex
    let mismatchColumns = mismatches.map(\.x)
    let mismatchRows = mismatches.map(\.y)
    let bounds =
      "x \(mismatchColumns.min() ?? 0)...\(mismatchColumns.max() ?? 0), "
      + "y \(mismatchRows.min() ?? 0)...\(mismatchRows.max() ?? 0)"
    var pairCounts: [String: Int] = [:]
    for mismatch in mismatches {
      pairCounts["\(hex(mismatch.expected)) → \(hex(mismatch.actual))", default: 0] += 1
    }
    // lint-ok: R15 one sort of a failing cell's colour pairs
    let pairs = pairCounts.sorted(by: mostFrequentFirst).prefix(shownPairs)
      .map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
    let first = mismatches.prefix(shownPixels)
      .map { "(\($0.x),\($0.y)) expected \(hex($0.expected)) actual \(hex($0.actual))" }
      .joined(separator: "; ")
    return "\(mismatches.count) of \(pixelCount) pixels differ in \(bounds); "
      + "pairs: \(pairs); first: \(first)"
  }

  /// Orders colour pairs by count, most frequent first, and equal counts by pair, so a report
  /// repeats.
  private static func mostFrequentFirst(
    _ pair: (key: String, value: Int), _ other: (key: String, value: Int)
  ) -> Bool {
    pair.value == other.value ? pair.key < other.key : pair.value > other.value
  }
}

extension ModifierChainDocument.Color {
  /// The colour as opaque 8-bit RGBA.
  var rgba: [UInt8] { channels.map { UInt8($0 * Float(UInt8.max)) } + [UInt8.max] }
}
