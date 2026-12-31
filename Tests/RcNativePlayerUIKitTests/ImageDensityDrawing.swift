#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  extension ImagePlacementDocument {
    /// The whole document, in points.
    static let pageFrame = CGRect(x: 0, y: 0, width: side, height: side)
  }

  /// What shows a page at any number of pixels a point.
  enum DensityOutput: CaseIterable {
    /// Its layers, as a window on a screen of that density composes them.
    case window
    case bitmap

    @MainActor func pixels(of page: NSView, density: CGFloat) throws -> PlacementPixels {
      switch self {
      case .window:
        try DensityWindow.showing(page, density: density) {
          try ImageDrawingOutput.layer.pixels(of: $0)
        }
      case .bitmap:
        try PlacementWindow.showing(page) {
          try DensityDrawing(of: page, density: density).pixels
        }
      }
    }
  }

  /// A window of any number of pixels a point, which is never on a screen.
  @MainActor enum DensityWindow {
    /// Runs `body` with the view that shows `page` with a point for each pixel of the screen.
    static func showing<Result>(
      _ page: NSView, density: CGFloat, _ body: (NSView) throws -> Result
    ) rethrows -> Result {
      page.frame = ImagePlacementDocument.pageFrame
      let screen = NSView(
        frame: page.frame.applying(CGAffineTransform(scaleX: density, y: density)))
      screen.wantsLayer = true
      screen.addSubview(page)
      let window = OffscreenWindow(contentSize: screen.frame.size, pixelsPerPoint: density)
      window.contentView = screen
      defer {
        window.contentView = nil
        window.close()
        CATransaction.flush()
      }
      screen.layer?.sublayerTransform = CATransform3DMakeScale(density, density, 1)
      return try body(screen)
    }
  }

  /// A view drawn into a bitmap of any number of pixels a point.
  @MainActor struct DensityDrawing {
    let pixels: PlacementPixels
    private let bitmap: NSBitmapImageRep

    init(of drawnView: NSView?, density: CGFloat) throws {
      try self.init(of: drawnView, pixelsPerPoint: CGSize(width: density, height: density))
    }

    /// Whole pixels leave a view of a fractional size not quite `pixelsPerPoint` along each side.
    init(of drawnView: NSView?, pixelsPerPoint: CGSize) throws {
      let view = try #require(drawnView)
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * pixelsPerPoint.width),
          pixelsHigh: Int(view.bounds.height * pixelsPerPoint.height), bitsPerSample: 8,
          samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0))
      bitmap.size = view.bounds.size
      view.cacheDisplay(in: view.bounds, to: bitmap)

      pixels = try PlacementPixels(#require(bitmap.cgImage), edgeSmoothing: .none)
      self.bitmap = bitmap
    }

    /// The pixels that an edge of the picture crosses.
    func partlyPaintedPixelCount() -> Int {
      (0..<bitmap.pixelsHigh).reduce(0) { count, y in
        count
          + (0..<bitmap.pixelsWide).count { x in
            let alpha = bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0
            return alpha > 0 && alpha < 1
          }
      }
    }

    /// In pixels, each counted by its alpha.
    func paintedArea() -> CGFloat {
      (0..<bitmap.pixelsHigh).reduce(0) { area, y in
        (0..<bitmap.pixelsWide).reduce(area) { area, x in
          area + (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
        }
      }
    }
  }

  extension ImagePlace {
    /// In pixels: from `ImageScaling` in them, or in whole points where that leaves less than one.
    init(_ bitmap: BitmapSize, in box: CGRect, _ scale: ImageScale, density: CGFloat) {
      let toPixels = CGAffineTransform(scaleX: density, y: density)
      let boxInPixels = box.applying(toPixels)
      let ownSize = BitmapSize(
        width: Int(CGFloat(bitmap.width) * density), height: Int(CGFloat(bitmap.height) * density))
      let isSmallerThanBox =
        ownSize.width < Int(boxInPixels.width) && ownSize.height < Int(boxInPixels.height)
      let picture =
        switch scale {
        // Scaled to the box, by the proportion of the bitmap and not of its size in pixels.
        case .inside where !isSmallerThanBox:
          AndroidXImageScaling.picture(bitmap, in: boxInPixels.size, .fit)
        case .none, .inside, .fixedScale:
          ownSize.width == 0 || ownSize.height == 0
            ? .zero : AndroidXImageScaling.picture(ownSize, in: boxInPixels.size, .none)
        default: AndroidXImageScaling.picture(bitmap, in: boxInPixels.size, scale)
        }
      guard density >= 1 || !picture.isEmpty else {
        let inPoints = AndroidXImageScaling.picture(bitmap, in: box.size, scale)
          .offsetBy(dx: box.minX, dy: box.minY)
        self.init(bitmap: bitmap, box: boxInPixels, picture: inPoints.applying(toPixels))
        return
      }

      self.init(
        bitmap: bitmap, box: boxInPixels,
        picture: picture.offsetBy(dx: boxInPixels.minX, dy: boxInPixels.minY))
    }
  }
#endif
