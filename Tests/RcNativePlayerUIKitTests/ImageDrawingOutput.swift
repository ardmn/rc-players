#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What a view that stands in `PlacementWindow` is drawn into.
  enum ImageDrawingOutput: CaseIterable, CustomTestStringConvertible {
    /// What the window shows, which has one pixel a point.
    case layer
    case bitmap
    /// Two pixels a point.
    case denseBitmap
    case pdf

    /// Those with one pixel a point.
    static let ofOneDensity: [ImageDrawingOutput] = [.layer, .bitmap, .pdf]

    var pixelsPerPoint: Int { self == .denseBitmap ? 2 : 1 }

    var testDescription: String {
      switch self {
      case .layer: "layer"
      case .bitmap: "bitmap"
      case .denseBitmap: "bitmap of 2 pixels a point"
      case .pdf: "PDF"
      }
    }

    /// The pixels of the whole of `view`.
    @MainActor func pixels(of view: NSView) throws -> PlacementPixels {
      switch self {
      case .bitmap, .denseBitmap:
        return try PlacementWindow.bitmap(
          of: view, shown: view.bounds, pixelsPerPoint: pixelsPerPoint)
      case .layer:
        view.layoutSubtreeIfNeeded()
        // A window that is never on a screen gives its views their layers only here.
        CATransaction.flush()
        let layer = try #require(view.layer)
        Self.display(layer)
        return try PlacementPixels(width: Int(view.bounds.width), height: Int(view.bounds.height)) {
          // The layer counts its rows from the top.
          $0.translateBy(x: 0, y: view.bounds.height)
          $0.scaleBy(x: 1, y: -1)
          layer.render(in: $0)
        }
      case .pdf:
        return try Self.pixels(ofPDF: view.dataWithPDF(inside: view.bounds))
      }
    }

    private static func display(_ layer: CALayer) {
      layer.displayIfNeeded()
      layer.sublayers?.forEach(display)
    }

    /// The first page of `file`, one pixel a point.
    private static func pixels(ofPDF file: Data) throws -> PlacementPixels {
      let document = try #require(
        CGDataProvider(data: file as CFData).flatMap { CGPDFDocument($0) })
      let page = try #require(document.page(at: 1))
      let size = page.getBoxRect(.mediaBox).size
      // AppKit writes the colours of a PDF for another space. In this one they come out as the
      // bitmap has them, within 8 of 255.
      let space = try #require(CGColorSpace(name: CGColorSpace.genericRGBLinear))
      let context = try #require(
        CGContext(
          data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
          bytesPerRow: 0,
          space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.drawPDFPage(page)
      let image = try #require(context.makeImage()?.copy(colorSpace: PlacementBitmap.colourSpace))
      return try PlacementPixels(image)
    }
  }

  /// A page with one image view, whose box, picture, scale type and alpha a test changes.
  @MainActor final class ImageViewPage {
    struct Content {
      var box: CGRect
      var bitmap: BitmapSize
      var scale: ImageScale
      var alpha: Float = 1

      func place(pixelsPerPoint: Int) -> ImagePlace {
        ImagePlace(bitmap, in: box, scale, pixelsPerPoint: pixelsPerPoint)
      }
    }

    /// The player's own views count from the top left.
    private final class FlippedView: NSView {
      override var isFlipped: Bool { true }
    }

    let view: NSView = FlippedView()
    let imageView: NativeMacImageView

    init(_ content: Content) throws {
      imageView = NativeMacImageView(
        image: try Self.image(content.bitmap), draw: Self.command(content.scale),
        alpha: content.alpha)
      view.wantsLayer = true
      view.addSubview(imageView)
      imageView.place(in: content.box)
    }

    func show(_ content: Content) throws {
      imageView.update(
        image: try Self.image(content.bitmap), draw: Self.command(content.scale),
        alpha: content.alpha)
      imageView.place(in: content.box)
    }

    private static func image(_ bitmap: BitmapSize) throws -> NSImage {
      NSImage(
        cgImage: try PlacementBitmap.image(bitmap),
        size: NSSize(width: bitmap.width, height: bitmap.height))
    }

    private static func command(_ scale: ImageScale) -> NativeSwiftImageDrawSnapshot {
      NativeSwiftImageDrawSnapshot(
        imageID: 1, sourceLeft: 0, sourceTop: 0, sourceRight: 0, sourceBottom: 0,
        destinationLeft: 0, destinationTop: 0, destinationRight: 0, destinationBottom: 0,
        scaleType: scale.rawValue, scaleFactor: 1, contentDescription: nil,
        sourceIsWholeBitmap: true)
    }
  }
#endif
