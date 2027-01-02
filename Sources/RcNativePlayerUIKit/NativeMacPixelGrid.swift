#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics

  /// The pixels of a drawing whose sides run along those of the view.
  struct NativeMacPixelGrid {
    /// Counted from the parent's corner, as the views beside this one count.
    private let toPixels: CGAffineTransform
    private let viewOrigin: CGPoint

    /// Nil where a side of the view runs across the pixels.
    init?(_ toPixels: CGAffineTransform, viewOrigin: CGPoint) {
      var (a, b, c, d) = (toPixels.a, toPixels.b, toPixels.c, toPixels.d)
      var (tx, ty) = (toPixels.tx, toPixels.ty)
      // What is left of a slant moves each picture by its own share.
      if abs(b) < Self.lostTurn * abs(a), abs(c) < Self.lostTurn * abs(d) {
        (tx, ty) = (tx - c / d * ty, ty - b / a * tx)
        (b, c) = (0, 0)
      } else if abs(a) < Self.lostTurn * abs(b), abs(d) < Self.lostTurn * abs(c) {
        (tx, ty) = (tx - a / b * ty, ty - d / c * tx)
        (a, d) = (0, 0)
      } else {
        return nil
      }
      // A full turn of the page also leaves digits in a scale and in the parent's place, which
      // were whole.
      (a, b) = (Self.whole(a, within: Self.lostTurn), Self.whole(b, within: Self.lostTurn))
      (c, d) = (Self.whole(c, within: Self.lostTurn), Self.whole(d, within: Self.lostTurn))
      self.toPixels = CGAffineTransform(
        a: a, b: b, c: c, d: d,
        tx: Self.whole(tx - a * viewOrigin.x - c * viewOrigin.y, within: Self.lostDigits),
        ty: Self.whole(ty - b * viewOrigin.x - d * viewOrigin.y, within: Self.lostDigits))
      self.viewOrigin = viewOrigin
    }

    /// The whole number that `number` is but for its last digits, or `number`.
    private static func whole(_ number: CGFloat, within lostDigits: CGFloat) -> CGFloat {
      let whole = number.rounded()
      return abs(number - whole) < lostDigits ? whole : number
    }

    /// Two opposite corners in whole pixels, the first of them where the view's rectangle starts.
    struct Pixels {
      let start: CGPoint
      let end: CGPoint

      var isEmpty: Bool { start.x == end.x || start.y == end.y }
      var rect: CGRect {
        CGRect(
          x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
          height: abs(end.y - start.y))
      }
    }

    /// The pixels nearest to the corners of `rect`.
    func nearest(to rect: CGRect) -> Pixels {
      Pixels(
        start: nearestCorner(to: rect.origin),
        end: nearestCorner(to: CGPoint(x: rect.maxX, y: rect.maxY)))
    }

    private func nearestCorner(to point: CGPoint) -> CGPoint {
      let corner = CGPoint(x: viewOrigin.x + point.x, y: viewOrigin.y + point.y)
        .applying(toPixels)
      return CGPoint(x: Self.nearestEdge(to: corner.x), y: Self.nearestEdge(to: corner.y))
    }

    /// Half a pixel goes to the greater edge on both sides of 0, also where its last digits are
    /// lost: pictures that share an edge, or are whole pixels long, keep that.
    private static func nearestEdge(to position: CGFloat) -> CGFloat {
      (position + 0.5 + lostDigits).rounded(.down)
    }

    /// More than a conversion loses in the pixels of a screen, and less than the way from half a
    /// pixel to the `Float` before it, 1 / 2^25, which goes back. No power of two: a place made
    /// of `Float`s could stand exactly there, and its last digit would choose the pixel.
    private static let lostDigits: CGFloat = 1e-9

    /// The sine of a quarter turn is off by less. A page that is turned by more is drawn as a
    /// slanted one.
    private static let lostTurn: CGFloat = 1e-14
  }
#endif
