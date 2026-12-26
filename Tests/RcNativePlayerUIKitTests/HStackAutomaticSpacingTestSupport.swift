#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcCreation
  import SwiftUI
  import Testing

  import RcNativePlayerCore

  @testable import RcNativePlayerUIKit

  /// The solid colour of each painted leaf, as SwiftUI, RcCreation and pixel values.
  enum SpacingPalette {
    /// Channel levels far apart, so no rendering error turns one colour into another.
    private static let levels: [UInt32] = [0x20, 0x68, 0xB0, 0xF8]
    /// Every combination but the grays.
    static let colours: [UInt32] = levels.flatMap { red in
      levels.flatMap { green in
        levels.compactMap { blue in
          red == green && green == blue
            ? nil : red << 16 | green << 8 | blue  // lint-ok: R13 0xRRGGBB
        }
      }
    }
    static var count: Int { colours.count }

    static func rgb(_ index: Int) -> UInt32 { colours[index] }

    static func channels(_ index: Int) -> [Int] {
      [16, 8, 0].map { Int(rgb(index) >> $0 & 0xFF) }  // lint-ok: R13 the RGB bytes of a word
    }

    static func color(_ index: Int) -> Color {
      let parts = channels(index).map { Double($0) / 255 }
      return Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: 1)
    }

    @MainActor static func square(_ index: Int) -> some View {
      color(index).frame(
        width: CGFloat(SpacingMember.side), height: CGFloat(SpacingMember.side))
    }

    static func remoteBar(_ index: Int) -> some RemoteView {
      RemoteColor.hex(rgb(index)).frame(height: RemoteFloat(SpacingMember.side))
    }

    static func remoteSquare(_ index: Int) -> some RemoteView {
      RemoteColor.hex(rgb(index))
        .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
    }

    static func image(_ index: Int) -> CGImage {
      let side = Int(SpacingMember.side)
      let parts = channels(index).map { CGFloat($0) / 255 }
      let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
      guard
        let context = CGContext(
          data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let color = CGColor(colorSpace: space, components: parts + [1])
      else { preconditionFailure("No bitmap for a \(side) px square") }
      context.setFillColor(color)
      context.fill(CGRect(x: 0, y: 0, width: side, height: side))
      guard let image = context.makeImage() else { preconditionFailure("No image of the square") }
      return image
    }

    static func png(_ index: Int) -> [UInt8] {
      let bitmap = NSBitmapImageRep(cgImage: image(index))
      guard let png = bitmap.representation(using: .png, properties: [:]) else {
        preconditionFailure("No PNG of the square")
      }
      return [UInt8](png)
    }
  }

  /// A rendered row, read back as the horizontal extent of each palette colour.
  struct SpacingPixels {
    static let width = 1600
    static let height = 360
    /// Edges land within a pixel of SwiftUI's on each side; the gaps told apart differ by 2 or more.
    static let tolerance: CGFloat = 1.5
    /// How far a channel may be from its palette level, well under half the levels' distance.
    private static let channelTolerance = 12
    /// The shortest run of one colour: a single column is the blend of two neighbours.
    private static let shortestRun = 2

    private let extents: [Int: ClosedRange<Int>]

    init(_ image: CGImage) throws {
      let width = image.width
      let height = image.height
      var pixels = [UInt32](repeating: 0, count: width * height)
      let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      try pixels.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
      let palette = (0..<SpacingPalette.count).map(SpacingPalette.channels)
      var colourOfPixel: [UInt32: Int?] = [:]
      var extents: [Int: ClosedRange<Int>] = [:]
      // Most pixels repeat their neighbour, so a colour is looked up only where the pixel changes:
      // a lookup for each of them is too slow in a debug build.
      var previous: (pixel: UInt32, colour: Int?) = (0, nil)
      pixels.withUnsafeBufferPointer { buffer in
        for y in 0..<height {
          var run = (colour: Int?.none, start: 0)
          var x = 0
          while x <= width {
            var colour: Int?
            if x < width {
              let pixel = buffer[y * width + x]
              if pixel != previous.pixel {
                if let known = colourOfPixel[pixel] {
                  previous = (pixel, known)
                } else {
                  let found = Self.paletteIndex(of: pixel, in: palette)
                  colourOfPixel[pixel] = .some(found)
                  previous = (pixel, found)
                }
              }
              colour = previous.colour
            }
            if colour != run.colour {
              if let ended = run.colour, x - run.start >= Self.shortestRun {
                let known = extents[ended] ?? run.start...x
                extents[ended] = min(known.lowerBound, run.start)...max(known.upperBound, x)
              }
              run = (colour, x)
            }
            x += 1
          }
        }
      }
      self.extents = extents
    }

    /// The palette colour of an opaque RGBA pixel read as a little-endian word.
    private static func paletteIndex(of pixel: UInt32, in palette: [[Int]]) -> Int? {
      let channels = [0, 8, 16, 24].map { Int(pixel >> $0 & 0xFF) }  // lint-ok: R13 RGBA
      guard channels[3] == 0xFF else { return nil }  // lint-ok: R13 an opaque alpha byte
      return palette.firstIndex { expected in
        zip(expected, channels).allSatisfy { abs($0 - $1) <= channelTolerance }
      }
    }

    /// The painted left and right edges of the colours, `nil` when none of them is painted.
    func extent(of colours: [Int]) -> (minX: CGFloat, maxX: CGFloat)? {
      let painted = colours.compactMap { extents[$0] }
      guard let minX = painted.map(\.lowerBound).min(), let maxX = painted.map(\.upperBound).max()
      else { return nil }
      return (CGFloat(minX), CGFloat(maxX))
    }

    /// Where the painted gaps between `units` differ from `gaps`, one for each neighbouring pair;
    /// an unpainted unit's width and both its gaps lie between its painted neighbours.
    func mismatches(units: [SpacingUnit], gaps: [CGFloat], scale: CGFloat = 1) -> [String] {
      differences(units: units, gaps: gaps, scale: scale).map(\.message)
    }

    /// ``mismatches(units:gaps:scale:)``, each with the indices of the `gaps` it spans and how many
    /// pixels short of them it is painted, `nil` for an unpainted member.
    func differences(units: [SpacingUnit], gaps: [CGFloat], scale: CGFloat = 1) -> [(
      pairs: Range<Int>, shortfall: CGFloat?, message: String
    )] {
      var differences: [(pairs: Range<Int>, shortfall: CGFloat?, message: String)] = []
      var previous: (index: Int, maxX: CGFloat)?
      var expected: CGFloat = 0
      for (index, unit) in units.enumerated() {
        if index > 0 { expected += gaps[index - 1] * scale }
        expected += unit.inset * scale
        if let width = unit.unpaintedWidth {
          expected += width * scale
          continue
        }
        guard let painted = extent(of: unit.colours) else {
          differences.append((index..<index, nil, "member \(index) is not painted"))
          return differences
        }
        if let previous {
          let gap = painted.minX - previous.maxX
          if abs(gap - expected) > Self.tolerance * scale {
            differences.append(
              (
                previous.index..<index, expected - gap,
                "gap \(previous.index)-\(index) painted \(gap), expected \(expected)"
              ))
          }
        }
        previous = (index, painted.maxX)
        expected = unit.inset * scale
      }
      return differences
    }

    /// An automatic row of a square, a column of a square and `member`, and a square.
    @MainActor static func remoteColumnBetweenSquares(
      @RemoteViewBuilder member: () -> some RemoteView
    ) throws -> SpacingPixels {
      let content = member()
      return try remoteDocument {
        RemoteHStack {
          SpacingPalette.remoteSquare(0)
          RemoteVStack {
            SpacingPalette.remoteSquare(2)
            content
          }
          SpacingPalette.remoteSquare(1)
        }
      }
    }

    /// An automatic row of a square, `member` and a square.
    @MainActor static func remoteBetweenSquares(
      @RemoteViewBuilder member: () -> some RemoteStackContent
    ) throws -> SpacingPixels {
      let content = member()
      return try remoteDocument {
        RemoteHStack {
          SpacingPalette.remoteSquare(0)
          content
          SpacingPalette.remoteSquare(1)
        }
      }
    }

    /// SwiftUI's distances in the row of ``remoteBetweenSquares(member:)``.
    @available(macOS 13.0, *)
    @MainActor static func swiftUIDistancesBetweenSquares(@ViewBuilder member: () -> some View)
      throws -> [CGFloat]
    {
      let content = member()
      return try swiftUIDistances {
        SpacingPalette.square(0)
        content
        SpacingPalette.square(1)
      }
    }

    /// SwiftUI's distances in the row of ``remoteColumnBetweenSquares(member:)``.
    @available(macOS 13.0, *)
    @MainActor static func swiftUIDistancesAroundColumn(@ViewBuilder member: () -> some View) throws
      -> [CGFloat]
    {
      let content = member()
      return try swiftUIDistances {
        SpacingPalette.square(0)
        VStack {
          SpacingPalette.square(2)
          content
        }
        SpacingPalette.square(1)
      }
    }

    /// The document of `content`, painted by the AppKit player.
    @MainActor static func remoteDocument(
      scale: Int = 1, measureVersion: Int = NativeSwiftMeasureVersion.compositional,
      @RemoteViewBuilder content: () -> some RemoteView
    ) throws -> SpacingPixels {
      let document = RemoteDocument(
        width: Double(width), height: Double(height), displayScale: Double(scale),
        content: content)
      let png = try NativeAppKitWindowController.renderPNG(
        data: document.encodedData(), pixelWidth: width * scale, pixelHeight: height * scale,
        density: 1, defaultMeasureVersion: measureVersion)
      let bitmap = try #require(NSBitmapImageRep(data: png))
      return try SpacingPixels(#require(bitmap.cgImage))
    }

    /// `content` painted by SwiftUI's `ImageRenderer` at the document's size.
    @available(macOS 13.0, *)
    @MainActor static func swiftUI(@ViewBuilder content: () -> some View) throws -> SpacingPixels {
      let renderer = ImageRenderer(
        content: content().frame(
          width: CGFloat(width), height: CGFloat(height), alignment: .topLeading))
      return try SpacingPixels(#require(renderer.cgImage))
    }

    /// The distance SwiftUI's layout prefers between each neighbouring pair of `content`'s views.
    @available(macOS 13.0, *)
    @MainActor static func swiftUIDistances(@ViewBuilder content: () -> some View) throws
      -> [CGFloat]
    {
      let record = DistanceRecord()
      let renderer = ImageRenderer(
        content: DistanceProbe(record: record).callAsFunction { content() })
      _ = renderer.cgImage
      // No layout pass means no measurement, which must not read as "no neighbours".
      return try #require(record.distances)
    }
  }

  /// A stack that holds no view.
  enum EmptyStack: CaseIterable {
    case row, column, zStack

    @MainActor var swiftUI: AnyView {
      switch self {
      case .row: AnyView(HStack {})
      case .column: AnyView(VStack {})
      case .zStack: AnyView(ZStack {})
      }
    }

    var remote: AnyRemoteView {
      switch self {
      case .row: AnyRemoteView(RemoteHStack {})
      case .column: AnyRemoteView(RemoteVStack {})
      case .zStack: AnyRemoteView(RemoteZStack {})
      }
    }
  }

  private final class DistanceRecord {
    var distances: [CGFloat]?
  }

  @available(macOS 13.0, *)
  private struct DistanceProbe: Layout {
    let record: DistanceRecord

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      record.distances = zip(subviews, subviews.dropFirst()).map {
        $0.0.spacing.distance(to: $0.1.spacing, along: .horizontal)
      }
      // A non-empty size, so `ImageRenderer` has an image to make and runs the layout.
      return CGSize(width: 1, height: 1)
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {}
  }
#endif
