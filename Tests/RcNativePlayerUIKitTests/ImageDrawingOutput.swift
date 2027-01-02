#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import CoreImage
  import Metal
  import QuartzCore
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

    /// Those that need no Metal.
    static let files: [ImageDrawingOutput] = [.bitmap, .denseBitmap, .pdf]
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
        return try Self.composedPixels(of: layer)
      case .pdf:
        return try Self.pixels(ofPDF: view.dataWithPDF(inside: view.bounds))
      }
    }

    private static func display(_ layer: CALayer) {
      layer.displayIfNeeded()
      layer.sublayers?.forEach(display)
    }

    /// `layer` as Core Animation composes it with Metal for a screen. `render(in:)` composes it another
    /// way, and rounds the end of a cut bitmap up to one more row in some places.
    @MainActor private static func composedPixels(of layer: CALayer) throws -> PlacementPixels {
      let (width, height) = (Int(layer.bounds.width), Int(layer.bounds.height))
      let device = try #require(MTLCreateSystemDefaultDevice())
      let queue = try #require(device.makeCommandQueue())
      let description = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
      description.usage = [.renderTarget, .shaderRead]
      let texture = try #require(device.makeTexture(descriptor: description))

      let renderer = CARenderer(
        mtlTexture: texture,
        options: [
          kCARendererColorSpace: PlacementBitmap.colourSpace,
          kCARendererMetalCommandQueue: queue,
        ])
      compose(layer, with: renderer)
      // The renderer's own commands were given to the queue before this one.
      let last = try #require(queue.makeCommandBuffer())
      last.commit()
      last.waitUntilCompleted()

      let image = try #require(
        CIImage(mtlTexture: texture, options: [.colorSpace: PlacementBitmap.colourSpace]))
      let bitmap = try #require(
        CIContext(mtlDevice: device).createCGImage(
          image, from: image.extent, format: .RGBA8, colorSpace: PlacementBitmap.colourSpace))
      return try PlacementPixels(bitmap)
    }

    /// The renderer takes a layer that stands in no other: `layer` leaves its window's for a moment.
    @MainActor private static func compose(_ layer: CALayer, with renderer: CARenderer) {
      let parent = layer.superlayer
      let page = CALayer()
      page.frame = layer.bounds
      page.backgroundColor = .white
      page.addSublayer(layer)
      renderer.layer = page
      renderer.bounds = page.bounds
      CATransaction.flush()
      renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
      renderer.addUpdate(renderer.bounds)
      renderer.render()
      renderer.endFrame()
      parent?.addSublayer(layer)
      CATransaction.flush()
    }

    /// The layers of `view` as a host draws them itself, at one pixel a point. No layer changes its
    /// place for it, which could make AppKit fill it.
    @MainActor static func pixels(ofLayersWithoutWindow view: NSView) throws -> PlacementPixels {
      view.layoutSubtreeIfNeeded()
      let layer = try #require(view.layer)
      display(layer)
      let height = Int(view.bounds.height)
      return try PlacementPixels(width: Int(view.bounds.width), height: height) { context in
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        layer.render(in: context)
      }
    }

    /// The first page of `file`, as a printer with so many pixels a point has it.
    static func pixels(ofPDF file: Data, pixelsPerPoint: Int = 1) throws -> PlacementPixels {
      let document = try #require(
        CGDataProvider(data: file as CFData).flatMap { CGPDFDocument($0) })
      let page = try #require(document.page(at: 1))
      let size = page.getBoxRect(.mediaBox).size
      return try PlacementPixels(
        width: Int(size.width) * pixelsPerPoint, height: Int(size.height) * pixelsPerPoint
      ) {
        $0.scaleBy(x: CGFloat(pixelsPerPoint), y: CGFloat(pixelsPerPoint))
        $0.drawPDFPage(page)
      }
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
    private var bitmap: BitmapSize

    init(_ content: Content) throws {
      bitmap = content.bitmap
      imageView = NativeMacImageView(
        image: try Self.image(content.bitmap), draw: Self.command(content.scale),
        alpha: content.alpha)
      view.wantsLayer = true
      view.addSubview(imageView)
      imageView.place(in: content.box)
    }

    /// The view keeps its image until the bitmap changes: a new one would be drawn in any case.
    func show(_ content: Content) throws {
      let image =
        content.bitmap == bitmap ? imageView.image : try Self.image(content.bitmap)
      bitmap = content.bitmap
      imageView.update(image: image, draw: Self.command(content.scale), alpha: content.alpha)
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
