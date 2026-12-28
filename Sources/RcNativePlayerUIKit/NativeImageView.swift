#if canImport(UIKit)
  import UIKit

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  final class NativeImageView: UIImageView {
    /// The picture as it is seen. `image` holds its pixels as they are stored: UIKit would turn a
    /// photo back itself, but only to a size of whole points.
    private(set) var picture: UIImage
    private var drawCommand: NativeImageDraw
    /// The box the picture was last scaled in; nil once something else it depends on has changed.
    private var placedContent: CGRect?

    init(image: UIImage, draw: NativeImageDraw, alpha: CGFloat) {
      picture = image
      drawCommand = draw
      super.init(image: image.asStored)
      transform = turn
      describe(draw, alpha: alpha)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: UIImage, draw: NativeImageDraw, alpha: CGFloat) {
      guard picture !== image || drawCommand != draw || self.alpha != alpha else { return }

      if picture !== image {
        picture = image
        self.image = image.asStored
        transform = turn
      }
      drawCommand = draw
      placedContent = nil
      describe(draw, alpha: alpha)
    }

    /// Draws the whole picture over `bounds`, whatever its scale type: how a document of measure
    /// version 4 or earlier shows it.
    func stretch(over bounds: CGRect) {
      placedContent = nil
      show(part: CGRect(x: 0, y: 0, width: 1, height: 1), in: bounds)
    }

    /// Scales the picture in `content`, the component's box inside its padding, and cuts it there,
    /// as AndroidX's `ImageLayout` does (ImageLayout.java:170-214).
    func place(in content: CGRect) {
      guard content != placedContent else { return }

      placedContent = content
      let whole = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: picture.size), destination: content,
        scaleType: drawCommand.scaleType, scaleFactor: drawCommand.scaleFactor,
        cutsToWholePixels: false)
      let shown = whole.intersection(content)
      guard !shown.isEmpty else {
        bounds = .zero
        return
      }

      let part = CGRect(
        x: (shown.minX - whole.minX) / whole.width, y: (shown.minY - whole.minY) / whole.height,
        width: shown.width / whole.width, height: shown.height / whole.height)
      show(part: part, in: shown)
    }

    /// Draws `part` of the picture, 0...1 as it is seen, over `place`. The part is cut the same at
    /// both ends, so a mirror or a half turn leaves it where it is.
    private func show(part: CGRect, in place: CGRect) {
      let isOnItsSide = transform.a == 0
      bounds = CGRect(origin: .zero, size: isOnItsSide ? place.size.onItsSide : place.size)
      center = CGPoint(x: place.midX, y: place.midY)
      layer.contentsRect =
        isOnItsSide
        ? CGRect(x: part.minY, y: part.minX, width: part.height, height: part.width) : part
    }

    /// Turns the stored pixels to the picture seen; none where UIKit still has to do it.
    private var turn: CGAffineTransform {
      image === picture ? .identity : picture.imageOrientation.seenFromStored
    }

    private func describe(_ draw: NativeImageDraw, alpha: CGFloat) {
      self.alpha = alpha
      isAccessibilityElement = draw.contentDescription != nil
      accessibilityLabel = draw.contentDescription
      accessibilityIdentifier = "rc-native-image-\(draw.imageID)"
    }
  }

  extension UIImage {
    /// The same pixels without their turn; the picture itself when it has none or no bitmap.
    fileprivate var asStored: UIImage {
      guard imageOrientation != .up, let cgImage else { return self }
      return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }
  }

  extension UIImage.Orientation {
    fileprivate var seenFromStored: CGAffineTransform {
      switch self {
      case .up: .identity
      case .upMirrored: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
      case .down: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
      case .downMirrored: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
      case .left: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
      case .leftMirrored: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
      case .right: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
      case .rightMirrored: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 0, ty: 0)
      @unknown default: .identity
      }
    }
  }

  extension CGSize {
    fileprivate var onItsSide: CGSize { CGSize(width: height, height: width) }
  }
#endif
