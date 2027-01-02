#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A page with one image view, which gets its commands from a test.
  @MainActor final class ImageCommandPage {
    /// The player's own views count from the top left.
    private final class FlippedView: NSView {
      override var isFlipped: Bool { true }
    }

    let view: NSView = FlippedView(frame: ImagePlacementDocument.pageFrame)
    let imageView: NativeMacImageView
    private let paintCounter: PaintCounter
    private(set) var box: CGRect
    /// How often the image view was asked to paint.
    var paintCount: Int { paintCounter.count }

    init(_ image: NSImage, _ scale: ImageScale = .crop, in box: CGRect) {
      self.box = box
      imageView = NativeMacImageView(image: image, draw: .command(scale), alpha: 1)
      paintCounter = PaintCounter(of: imageView)
      view.wantsLayer = true
      view.addSubview(imageView)
      imageView.place(in: box)
    }

    /// What a frame of a document does: a new command, and the box of the layout.
    func show(
      _ image: NSImage? = nil, _ command: NativeSwiftImageDrawSnapshot = .command(.crop),
      alpha: Float = 1, in newBox: CGRect? = nil
    ) {
      box = newBox ?? box
      imageView.update(image: image ?? imageView.image, draw: command, alpha: alpha)
      imageView.place(in: box)
    }

    /// Paints what waits for it, as a window on a screen does once a frame.
    func display() {
      let root = view.window?.contentView ?? view
      root.layoutSubtreeIfNeeded()
      // A window that is never on a screen gives its views their layers only here.
      CATransaction.flush()
      root.layer.map(Self.display)
    }

    private static func display(_ layer: CALayer) {
      layer.displayIfNeeded()
      layer.sublayers?.forEach(display)
    }
  }

  /// Counts how often one image view is asked to paint. The class of the view is final, so the view
  /// gets a subclass at run time, as key-value observing does; no other view is touched.
  @MainActor private final class PaintCounter {
    private(set) var count = 0

    private static let key = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
    private static let countingClass: AnyClass? = {
      let paint = #selector(NSView.draw(_:))
      guard let ownPaint = class_getInstanceMethod(NativeMacImageView.self, paint),
        let subclass = objc_allocateClassPair(NativeMacImageView.self, "CountedMacImageView", 0)
      else { return nil }

      typealias Paint = @convention(c) (NSView, Selector, NSRect) -> Void
      let paintUncounted = unsafeBitCast(method_getImplementation(ownPaint), to: Paint.self)
      let countAndPaint: @convention(block) (NSView, NSRect) -> Void = { view, area in
        MainActor.assumeIsolated {
          (objc_getAssociatedObject(view, key) as? PaintCounter)?.count += 1
        }
        paintUncounted(view, paint, area)
      }
      class_addMethod(
        subclass, paint, imp_implementationWithBlock(countAndPaint),
        method_getTypeEncoding(ownPaint))
      objc_registerClassPair(subclass)
      return subclass
    }()

    init(of view: NativeMacImageView) {
      guard let countingClass = Self.countingClass else {
        Issue.record("no class that counts")
        return
      }

      objc_setAssociatedObject(view, Self.key, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      object_setClass(view, countingClass)
    }
  }

  extension NativeSwiftImageDrawSnapshot {
    static func command(
      _ scale: ImageScale, source: CGRect = .zero, destination: CGRect = .zero,
      scaleFactor: Float = 1
    ) -> NativeSwiftImageDrawSnapshot {
      NativeSwiftImageDrawSnapshot(
        imageID: 1, sourceLeft: Float(source.minX), sourceTop: Float(source.minY),
        sourceRight: Float(source.maxX), sourceBottom: Float(source.maxY),
        destinationLeft: Float(destination.minX), destinationTop: Float(destination.minY),
        destinationRight: Float(destination.maxX), destinationBottom: Float(destination.maxY),
        scaleType: scale.rawValue, scaleFactor: scaleFactor, contentDescription: nil,
        sourceIsWholeBitmap: true)
    }
  }

  extension NSImage {
    /// A colour in each quarter and one in the middle.
    static func ofFiveColours(_ size: BitmapSize) throws -> NSImage {
      NSImage(
        cgImage: try PlacementBitmap.image(size),
        size: NSSize(width: size.width, height: size.height))
    }

    /// White as the page, with a red rectangle in the middle: what is painted tells where the
    /// middle of the picture is.
    static func withARedMiddle(_ size: BitmapSize) throws -> NSImage {
      let whole = CGRect(x: 0, y: 0, width: size.width, height: size.height)
      let context = try #require(
        CGContext(
          data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
          space: PlacementBitmap.colourSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
      context.fill(whole)
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(whole.insetBy(dx: whole.width / 4, dy: whole.height / 4))
      return NSImage(cgImage: try #require(context.makeImage()), size: whole.size)
    }
  }

  extension CGRect {
    /// The farthest that an edge of `self` is from the same edge of `other`.
    func farthestEdge(from other: CGRect) -> CGFloat {
      [
        abs(minX - other.minX), abs(minY - other.minY), abs(maxX - other.maxX),
        abs(maxY - other.maxY),
      ].reduce(0, max)
    }

    func scaled(by factor: CGFloat) -> CGRect {
      applying(CGAffineTransform(scaleX: factor, y: factor))
    }
  }

  extension PlacementPixels {
    /// The coverage of a pixel is rounded to a step of 255, and so are its blend with the page and
    /// the copy of the drawing into a bitmap.
    static let colourRounding: CGFloat = 4.0 / 255
  }
#endif
