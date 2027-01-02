import CoreGraphics
import Foundation
import ImageIO
import Testing

/// A colour of the test bitmap, or the white page where no picture is.
enum PlacementColour: UInt8 {
  /// One bit a channel: red 4, green 2, blue 1.
  case topLeft = 4
  case topRight = 2
  case bottomLeft = 1
  case bottomRight = 6
  case centre = 5
  case page = 7

  var channels: [UInt8] { [4, 2, 1].map { rawValue & $0 == 0 ? 0 : 255 } }
}

/// How the pixels of a photo are stored; the raw value is the EXIF orientation, which says how to
/// turn them back.
enum StoredOrientation: UInt32, CaseIterable {
  case upright = 1
  case mirrored = 2
  case upsideDown = 3
  case upsideDownMirrored = 4
  case turnedLeftMirrored = 5
  case turnedLeft = 6
  case turnedRightMirrored = 7
  case turnedRight = 8

  func storedSize(of size: BitmapSize) -> BitmapSize {
    switch self {
    case .upright, .mirrored, .upsideDown, .upsideDownMirrored: size
    case .turnedLeft, .turnedLeftMirrored, .turnedRight, .turnedRightMirrored:
      BitmapSize(width: size.height, height: size.width)
    }
  }

  /// Where the stored point (`x`, `y`), both 0...1 from the top left, is seen.
  func seen(x: CGFloat, y: CGFloat) -> (x: CGFloat, y: CGFloat) {
    switch self {
    case .upright: (x, y)
    case .mirrored: (1 - x, y)
    case .upsideDown: (1 - x, 1 - y)
    case .upsideDownMirrored: (x, 1 - y)
    case .turnedLeftMirrored: (y, x)
    case .turnedLeft: (1 - y, x)
    case .turnedRightMirrored: (1 - y, 1 - x)
    case .turnedRight: (y, 1 - x)
    }
  }
}

/// A bitmap with a colour in each quarter and a fifth in the middle, half as wide and high, so
/// that a stretch, a cut and a shift each show.
enum PlacementBitmap {
  static let colourSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  /// The colour at (`x`, `y`), both 0...1 from the top left; the page outside it.
  static func colour(x: CGFloat, y: CGFloat) -> PlacementColour {
    let whole: Range<CGFloat> = 0..<1
    let quarter: CGFloat = 0.25
    let middle = quarter..<(1 - quarter)
    guard whole.contains(x), whole.contains(y) else { return .page }
    if middle.contains(x), middle.contains(y) { return .centre }
    return switch (x < 0.5, y < 0.5) {
    case (true, true): .topLeft
    case (false, true): .topRight
    case (true, false): .bottomLeft
    case (false, false): .bottomRight
    }
  }

  /// The bitmap's quarters along an axis, each one colour in any quarter of the other axis.
  static let quarters = 0..<4

  /// The colour where the quarter `column` of the width meets the quarter `row` of the height.
  static func colour(column: Int, row: Int) -> PlacementColour {
    let count = CGFloat(quarters.count)
    return colour(x: (CGFloat(column) + 0.5) / count, y: (CGFloat(row) + 0.5) / count)
  }

  /// The bitmap's first pixel in each quarter of an axis of `length` pixels: a pixel has the colour
  /// of its centre.
  static func quarterStarts(length: Int) -> [Int] {
    quarters.map { quarter in
      let start = CGFloat(quarter * length) / CGFloat(quarters.count)
      return max(0, Int((start - 0.5).rounded(.up)))
    }
  }

  static func image(
    _ seenSize: BitmapSize, stored orientation: StoredOrientation = .upright
  ) throws -> CGImage {
    let size = orientation.storedSize(of: seenSize)
    var bytes: [UInt8] = []
    for y in 0..<size.height {
      for x in 0..<size.width {
        let seen = orientation.seen(
          x: (CGFloat(x) + 0.5) / CGFloat(size.width), y: (CGFloat(y) + 0.5) / CGFloat(size.height))
        let pixel = colour(x: seen.x, y: seen.y)
        bytes += pixel.channels + [.max]
      }
    }
    let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
    return try #require(
      CGImage(
        width: size.width, height: size.height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: size.width * 4, space: colourSpace,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
  }

  /// The bitmap as a PNG file, which names a resolution only when `pixelsPerInch` is given.
  static func png(
    _ size: BitmapSize, stored orientation: StoredOrientation = .upright, pixelsPerInch: Int? = nil
  ) throws -> Data {
    let png = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil))
    var properties: [CFString: Any] = [kCGImagePropertyOrientation: orientation.rawValue]
    properties[kCGImagePropertyDPIWidth] = pixelsPerInch
    properties[kCGImagePropertyDPIHeight] = pixelsPerInch
    CGImageDestinationAddImage(
      destination, try image(size, stored: orientation), properties as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return png as Data
  }
}

// MARK: - The comparison

/// How a drawing smooths the edge of a picture that ends within a pixel.
enum EdgeSmoothing {
  /// The pixel shows the share of it that is covered.
  case once
  /// `CALayer.render(in:)` on iOS smooths the edge of a layer and that of its contents, which only
  /// meet where the contents are not cut: there the pixel shows the square of the share.
  case twiceWhereUncut
  /// `NSView.cacheDisplay(in:to:)` smooths no edge of a view: the whole pixel is painted.
  case none
}

/// What a player painted, on a white page.
struct PlacementPixels: Equatable {
  let width: Int
  let height: Int
  private let bytes: [UInt8]
  var edgeSmoothing = EdgeSmoothing.once

  init(_ image: CGImage, edgeSmoothing: EdgeSmoothing) throws {
    try self.init(image)
    self.edgeSmoothing = edgeSmoothing
  }

  init(_ image: CGImage) throws {
    try self.init(width: image.width, height: image.height) { context in
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
  }

  /// The page after `draw` painted on it, in Quartz's coordinates (y up).
  init(width: Int, height: Int, draw: (CGContext) -> Void) throws {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: PlacementBitmap.colourSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    draw(context)
    let painted = try #require(context.data)
    self.width = width
    self.height = height
    bytes = Array(UnsafeRawBufferPointer(start: painted, count: width * height * 4))
  }

  /// Whether `parts`, one below another, show the same.
  func consists(of parts: [PlacementPixels]) -> Bool { bytes == parts.flatMap(\.bytes) }

  /// Whether nothing is painted at this pixel.
  func isPage(x: Int, y: Int) -> Bool {
    let offset = (y * width + x) * 4
    return bytes[offset..<offset + 3].elementsEqual(PlacementColour.page.channels)
  }

  /// The edges of what is painted on the page, in points; nil when nothing is. An edge within a pixel
  /// is where the part of the pixel that is painted ends.
  func paintedBounds(pixelsPerPoint: CGFloat) -> CGRect? {
    var columns = [UInt8](repeating: 0, count: width)
    var rows = [UInt8](repeating: 0, count: height)
    bytes.withUnsafeBufferPointer { bytes in
      for y in 0..<height {
        if isRowLikeTheLast(y) {
          rows[y] = rows[y - 1]
          continue
        }
        for x in 0..<width {
          let offset = (y * width + x) * 4
          // Every colour of the bitmap lacks a channel, so the least one is the page's share.
          let painted = 255 - min(bytes[offset], bytes[offset + 1], bytes[offset + 2])
          columns[x] = max(columns[x], painted)
          rows[y] = max(rows[y], painted)
        }
      }
    }
    guard let across = Self.paintedRange(columns), let down = Self.paintedRange(rows) else {
      return nil
    }
    return CGRect(
      x: across.lowerBound / pixelsPerPoint, y: down.lowerBound / pixelsPerPoint,
      width: (across.upperBound - across.lowerBound) / pixelsPerPoint,
      height: (down.upperBound - down.lowerBound) / pixelsPerPoint)
  }

  /// Whether row `y` has the bytes of the row above it. A page is mostly such rows, and comparing two
  /// takes an unoptimized build a fraction of what judging their pixels does.
  private func isRowLikeTheLast(_ y: Int) -> Bool {
    guard y > 0 else { return false }
    let rowLength = width * 4
    return bytes.withUnsafeBytes { bytes in
      guard let start = bytes.baseAddress else { return true }
      return memcmp(start + y * rowLength, start + (y - 1) * rowLength, rowLength) == 0
    }
  }

  /// The painted part of a line of pixels, each painted to its share of 255.
  private static func paintedRange(_ shares: [UInt8]) -> Range<CGFloat>? {
    guard let first = shares.firstIndex(where: { $0 > 0 }),
      let last = shares.lastIndex(where: { $0 > 0 })
    else { return nil }
    let start = CGFloat(first + 1) - CGFloat(shares[first]) / 255
    // A picture within one pixel is taken to start with it.
    guard first < last else {
      return CGFloat(first)..<CGFloat(first) + CGFloat(shares[first]) / 255
    }
    return start..<CGFloat(last) + CGFloat(shares[last]) / 255
  }

  /// How many pixels were judged, and how many of them show another part of the picture than `place`
  /// puts there. Judged are those whose colours are farther apart than smoothing and `tolerance`, in
  /// points, can mix them.
  func pixelsOfPart(
    of place: ImagePlace, pixelsPerPoint: CGFloat, tolerance: CGFloat
  ) -> (judged: Int, wrong: Int) {
    let columns = Self.quarterCentres(
      count: width, bitmapLength: place.bitmap.width, pixelsPerPoint: pixelsPerPoint,
      picture: (place.picture.minX, place.picture.maxX), box: (place.box.minX, place.box.maxX),
      tolerance: tolerance)
    let rows = Self.quarterCentres(
      count: height, bitmapLength: place.bitmap.height, pixelsPerPoint: pixelsPerPoint,
      picture: (place.picture.minY, place.picture.maxY), box: (place.box.minY, place.box.maxY),
      tolerance: tolerance)
    var wrongCount = 0
    for (y, row) in rows {
      for (x, column) in columns {
        let expected = PlacementBitmap.colour(x: column, y: row).channels
        let offset = (y * width + x) * 4
        let isWrong = zip(expected, bytes[offset...]).contains { expected, painted in
          abs(Int(expected) - Int(painted)) > Self.partTolerance
        }
        if isWrong { wrongCount += 1 }
      }
    }
    return (rows.count * columns.count, wrongCount)
  }

  /// At most: a few pixels of a quarter tell it.
  private static let largestPartStep = 4
  private static let looksInAQuarter: CGFloat = 8
  /// Less than half of the step between two colours of the bitmap.
  private static let partTolerance = 100

  /// The pixels of a line that show one quarter of the picture only, each with the centre of that
  /// quarter, 0...1.
  private static func quarterCentres(
    count: Int, bitmapLength: Int, pixelsPerPoint: CGFloat, picture: (start: CGFloat, end: CGFloat),
    box: (start: CGFloat, end: CGFloat), tolerance: CGFloat
  ) -> [(pixel: Int, centre: CGFloat)] {
    let length = picture.end - picture.start
    // Smoothing reaches a pixel of the bitmap or of the page to each side.
    let margin = tolerance + max(length / CGFloat(bitmapLength), 1 / pixelsPerPoint)
    let quarterCount = CGFloat(PlacementBitmap.quarters.count)
    let quarterPixels = length / quarterCount * pixelsPerPoint
    let step = min(max(Int(quarterPixels / looksInAQuarter), 1), largestPartStep)
    return stride(from: 0, to: count, by: step).compactMap { pixel in
      let point = (CGFloat(pixel) + 0.5) / pixelsPerPoint
      let quarter = ((point - picture.start) / length * quarterCount).rounded(.down)
      let start = picture.start + quarter / quarterCount * length
      let end = start + length / quarterCount
      let isInside =
        point - margin >= max(start, picture.start, box.start)
        && point + margin <= min(end, picture.end, box.end)
      return isInside ? (pixel, (quarter + 0.5) / quarterCount) : nil
    }
  }

  /// How the pixels, one a point, differ from `places`; nil when every picture is in its
  /// place.
  func difference(from places: [ImagePlace], alpha: Float = 1) -> String? {
    let expectations: [Expectation] = places.map { place in
      (
        place: place,
        picture: ExpectedPicture(
          place, width: width, height: height, alpha: alpha,
          edgeSmoothing: edgeSmoothing)
      )
    }
    var counts: [String: Int] = [:]
    var rowCounts: [String: Int] = [:]
    for y in 0..<height {
      // The same pixels, judged by the same expectations, differ in the same way.
      let isJudgedAlready =
        isRowLikeTheLast(y)
        && expectations.allSatisfy { place, picture in
          picture.expectsRowLikeTheLast(y)
            && Self.hasRow(y, in: place.box) == Self.hasRow(y - 1, in: place.box)
        }
      if !isJudgedAlready { rowCounts = differences(inRow: y, from: expectations) }
      counts.merge(rowCounts, uniquingKeysWith: +)
    }
    guard !counts.isEmpty else { return nil }
    return counts.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value) px" }
      .joined(separator: ", ")
  }

  private typealias Expectation = (place: ImagePlace, picture: ExpectedPicture)

  /// Whether the centres of the pixels of row `y` are between the top and the bottom of `box`.
  private static func hasRow(_ y: Int, in box: CGRect) -> Bool {
    let centre = CGFloat(y) + 0.5
    return centre >= box.minY && centre < box.maxY
  }

  /// How many pixels of row `y` differ from `expectations`, by the kind of difference.
  private func differences(inRow y: Int, from expectations: [Expectation]) -> [String: Int] {
    var counts: [String: Int] = [:]
    for x in 0..<width {
      let centre = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
      let expected = expectations.first { $0.place.box.contains(centre) }?.picture
      let offset = (y * width + x) * 4
      let painted = ExpectedPicture.Channels(
        Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2]))
      let kind =
        switch expected?.pixel(x: x, y: y) {
        case nil: ExpectedPicture.isPage(painted) ? nil : "outside the box"
        case .notJudged: String?.none
        case .page: ExpectedPicture.isPage(painted) ? nil : "in the box beside the picture"
        case .edge(let range): range.accepts(painted) ? nil : "edge of the picture"
        case .picture(let range):
          range.accepts(painted)
            ? nil : ExpectedPicture.isPage(painted) ? "not painted" : "wrong part of the picture"
        }
      if let kind { counts[kind, default: 0] += 1 }
    }
    return counts
  }
}
