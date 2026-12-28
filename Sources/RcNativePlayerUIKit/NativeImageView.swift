#if canImport(UIKit)
  import UIKit

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  final class NativeImageView: UIImageView {
    private var drawCommand: NativeImageDraw

    init(image: UIImage, draw: NativeImageDraw, alpha: CGFloat) {
      drawCommand = draw
      super.init(image: image)
      describe(draw, alpha: alpha)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: UIImage, draw: NativeImageDraw, alpha: CGFloat) {
      guard self.image !== image || drawCommand != draw || self.alpha != alpha else { return }

      self.image = image
      drawCommand = draw
      describe(draw, alpha: alpha)
    }

    /// Draws the whole picture over `bounds`, whatever its scale type: how a document of measure
    /// version 4 or earlier shows it.
    func stretch(over bounds: CGRect) {
      show(part: CGRect(x: 0, y: 0, width: 1, height: 1), in: bounds)
    }

    /// Scales the picture in `content`, the component's box inside its padding, and cuts it there,
    /// as AndroidX's `ImageLayout` does (ImageLayout.java:170-214).
    func place(in content: CGRect) {
      guard let image else { return }

      let whole = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size), destination: content,
        scaleType: drawCommand.scaleType, scaleFactor: drawCommand.scaleFactor,
        cutsToWholePixels: false)
      let shown = whole.intersection(content)
      // Padding larger than the component leaves a negative size, which `CGRect` would turn over.
      guard content.size.width > 0, content.size.height > 0, !shown.isEmpty else {
        frame = .zero
        return
      }

      let seenPart = CGRect(
        x: (shown.minX - whole.minX) / whole.width, y: (shown.minY - whole.minY) / whole.height,
        width: shown.width / whole.width, height: shown.height / whole.height)
      show(part: seenPart.applying(image.imageOrientation.storedFromSeen), in: shown)
    }

    /// Draws `part` of the stored picture, 0...1, over `frame`. Most layouts change neither, and
    /// setting a layer's property costs more than reading it.
    private func show(part: CGRect, in frame: CGRect) {
      if self.frame != frame { self.frame = frame }
      if layer.contentsRect != part { layer.contentsRect = part }
    }

    private func describe(_ draw: NativeImageDraw, alpha: CGFloat) {
      self.alpha = alpha
      isAccessibilityElement = draw.contentDescription != nil
      accessibilityLabel = draw.contentDescription
      accessibilityIdentifier = "rc-native-image-\(draw.imageID)"
    }
  }

  extension UIImage.Orientation {
    /// Takes a point of the picture as it is seen to its place in the stored pixels, both 0...1
    /// from the top left: a layer's `contentsRect` is a part of the stored pixels.
    fileprivate var storedFromSeen: CGAffineTransform {
      switch self {
      case .up: .identity
      case .upMirrored: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1, ty: 0)
      case .down: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1, ty: 1)
      case .downMirrored: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 1)
      case .left: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0)
      case .leftMirrored: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
      case .right: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1)
      case .rightMirrored: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 1, ty: 1)
      @unknown default: .identity
      }
    }
  }
#endif
