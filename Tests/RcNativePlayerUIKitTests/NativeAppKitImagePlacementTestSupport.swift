#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// A picture that counts how often it is drawn.
  @MainActor final class CountedPicture {
    private(set) var drawCount = 0
    private(set) lazy var image: NSImage = {
      let image = NSImage(size: size, flipped: false) { [unowned self] rect in
        MainActor.assumeIsolated { drawCount += 1 }
        NSColor.red.setFill()
        rect.fill()
        return true
      }
      image.cacheMode = .never
      return image
    }()
    private let size: NSSize

    init(_ bitmap: BitmapSize) { size = NSSize(width: bitmap.width, height: bitmap.height) }
  }

  /// Deferred and never shown, so WindowServer has none.
  final class OffscreenWindow: NSWindow {
    private let pixelsPerPoint: CGFloat

    init(contentSize: CGSize = .zero, pixelsPerPoint: CGFloat = 1) {
      self.pixelsPerPoint = pixelsPerPoint
      super.init(
        contentRect: CGRect(origin: .zero, size: contentSize), styleMask: .borderless,
        backing: .buffered, defer: true)
      isReleasedWhenClosed = false
    }

    override var backingScaleFactor: CGFloat { pixelsPerPoint }
  }

  /// The one window every scene is drawn in.
  @MainActor enum PlacementWindow {
    private static let window = OffscreenWindow()

    /// What `player` paints at `width`×`height`, one pixel a point.
    static func pixels(
      of player: NSView, width: Int = ImagePlacementDocument.side,
      height: Int = ImagePlacementDocument.side
    ) throws -> PlacementPixels {
      let size = CGSize(width: width, height: height)
      return try pixels(of: player, sized: size, shown: CGRect(origin: .zero, size: size))
    }

    /// The part of the document `page` shows. A document has its own size in a view of any size, so
    /// it is the bitmap that has more pixels a point.
    /// Only a picture that is painted, a crop, has smoothed edges.
    static func pixels(
      of player: NSView, on page: PageScale, edgeSmoothing: EdgeSmoothing
    ) throws -> PlacementPixels {
      let document = CGFloat(ImagePlacementDocument.side)
      let shown = CGFloat(page.side)
      return try pixels(
        of: player, sized: CGSize(width: document, height: document),
        shown: CGRect(
          x: 0, y: player.isFlipped ? 0 : document - shown, width: shown, height: shown),
        pixelsPerPoint: page.pixelsPerPoint, edgeSmoothing: edgeSmoothing)
    }

    private static func pixels(
      of player: NSView, sized size: CGSize, shown: CGRect, pixelsPerPoint: Int = 1,
      edgeSmoothing: EdgeSmoothing = .none
    ) throws -> PlacementPixels {
      window.setContentSize(size)
      window.contentView = player
      defer { window.contentView = nil }
      player.frame = CGRect(origin: .zero, size: size)
      player.layoutSubtreeIfNeeded()
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(shown.width) * pixelsPerPoint,
          pixelsHigh: Int(shown.height) * pixelsPerPoint,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      bitmap.size = shown.size
      player.cacheDisplay(in: shown, to: bitmap)
      return try PlacementPixels(#require(bitmap.cgImage), edgeSmoothing: edgeSmoothing)
    }
  }
#endif
