#if canImport(UIKit)
  import UIKit

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  final class NativeImageView: UIImageView {
    /// The picture as it is seen. `image` holds its pixels as they are stored: UIKit would turn a
    /// photo back itself, but only to a size of whole points.
    private(set) var picture: UIImage
    private var drawCommand: NativeImageDraw
    /// The last placement; nil once something else it depends on has changed.
    private var placement: Placement?

    /// The part of the stored pixels that shows, 0...1: what the layer has.
    private var storedPart = CGRect(x: 0, y: 0, width: 1, height: 1)

    private struct Placement: Equatable {
      let box: CGRect
      let isScaled: Bool
    }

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
      placement = nil
      describe(draw, alpha: alpha)
    }

    /// Puts the picture in `box` by its scale type, cut at its edges; stretched over all of it when
    /// it is not `isScaled`.
    func place(in box: CGRect, isScaled: Bool) {
      let placement = Placement(box: box, isScaled: isScaled)
      guard placement != self.placement else { return }

      self.placement = placement
      let whole =
        isScaled
        ? NativeImageGeometry.destination(
          source: CGRect(origin: .zero, size: picture.size), destination: box,
          scaleType: drawCommand.scaleType, scaleFactor: drawCommand.scaleFactor,
          cutsToWholePixels: false) : box
      let shown = whole.intersection(box)
      guard !shown.isEmpty else {
        bounds = .zero
        return
      }

      let part = CGRect(
        x: (shown.minX - whole.minX) / whole.width, y: (shown.minY - whole.minY) / whole.height,
        width: shown.width / whole.width, height: shown.height / whole.height)
      show(part: part, in: shown)
    }

    /// Draws `part` of the picture over `place`. The part is cut the same at both ends, so a mirror
    /// or a half turn leaves it where it is.
    private func show(part: CGRect, in place: CGRect) {
      let isOnItsSide = picture.imageOrientation.isOnItsSide
      let size = isOnItsSide ? place.size.onItsSide : place.size
      if bounds.isEmpty {
        // An empty `UIImageView` drops its picture, and takes one only when its own size is set.
        bounds.size = size
      } else {
        // That costs much more than setting the layer's.
        layer.bounds.size = size
      }
      layer.position = CGPoint(x: place.midX, y: place.midY)
      let stored =
        isOnItsSide
        ? CGRect(x: part.minY, y: part.minX, width: part.height, height: part.width) : part
      guard stored != storedPart else { return }

      storedPart = stored
      layer.contentsRect = stored
    }

    /// Turns the stored pixels to the picture seen.
    private var turn: CGAffineTransform { picture.imageOrientation.seenFromStored }

    private func describe(_ draw: NativeImageDraw, alpha: CGFloat) {
      self.alpha = alpha
      isAccessibilityElement = draw.contentDescription != nil
      accessibilityLabel = draw.contentDescription
      accessibilityIdentifier = "rc-native-image-\(draw.imageID)"
    }
  }

  extension UIImage {
    /// The same pixels without their turn.
    fileprivate var asStored: UIImage {
      guard imageOrientation != .up, let cgImage else { return self }
      return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }
  }

  extension UIImage.Orientation {
    fileprivate var isOnItsSide: Bool {
      switch self {
      case .left, .leftMirrored, .right, .rightMirrored: true
      case .up, .upMirrored, .down, .downMirrored: false
      @unknown default: false
      }
    }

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
