#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  ///
  /// In a window its layer cuts the bitmap; a bitmap drawing, a PDF and a print paint it. A crop is
  /// always painted: a small box then does not keep all of a large picture in memory.
  final class NativeMacImageView: NSView {
    private(set) var image: NSImage { didSet { foundBitmap = nil } }
    /// The bitmap of `image` once it was shown: finding it anew takes longer than drawing it.
    private var foundBitmap: CGImage?
    private var drawCommand: NativeSwiftImageDrawSnapshot
    /// The room of the picture, in the parent.
    private var box = CGRect.zero
    /// The whole picture on the screen, from the corner of `box`: a box that moves takes it along.
    private var placeInBox = CGRect.zero
    /// Whether the picture covers a pixel of the screen.
    private var isOnScreen = false
    /// Pixels a point of the window, whatever the zoom: a crop is painted for them.
    private var windowDensity: CGFloat = 1

    init(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      self.image = image
      drawCommand = draw
      super.init(frame: .zero)
      wantsLayer = true
      // A drawing of another density than the window's can reach past the frame. AppKit's default
      // depends on the SDK the binary is linked with.
      clipsToBounds = false
      setAccessibilityRole(.image)
      show(alpha: alpha)
      describe(draw)
      showPicture()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    private var isPainted: Bool { drawCommand.scaleType == NativeSwiftImageScaleType.crop }

    /// AppKit asks with a context when it draws into a bitmap, and is to paint there.
    override var wantsUpdateLayer: Bool { !isPainted && NSGraphicsContext.current == nil }

    /// The part of a layer's picture is counted from the top.
    nonisolated override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
      guard let context = NSGraphicsContext.current?.cgContext else { return }

      let room = box.offsetBy(dx: -frame.minX, dy: -frame.minY)
      let toPixels = context.userSpaceToDeviceSpaceTransform
      let across = hypot(toPixels.a, toPixels.b)
      let down = hypot(toPixels.c, toPixels.d)
      // A bitmap has pixels of its own. A layer records the drawing for its window's pixels.
      let hasPixels = context.width > 0
      let place =
        hasPixels ? placeOfWholePicture(pixelsPerPoint: across) : placeWithoutPixels
      guard !place.isEmpty, let bitmap else { return }

      // A layer is drawn again at another zoom without this method: its corner is rounded at none.
      let isUnzoomedLayer =
        NSGraphicsContext.current?.isDrawingToScreen == true
        && across == windowDensity && down == windowDensity
      var (picture, cut) = (place.offsetBy(dx: room.minX, dy: room.minY), room)
      if hasPixels || isUnzoomedLayer, let grid = PixelGrid(toPixels, viewOrigin: frame.origin) {
        let pixels = grid.nearest(to: room)
        if !pixels.isEmpty {
          let ownPixels = grid.nearest(to: picture)
          if hasPixels, place.width >= 1 / across, place.height >= 1 / down, !ownPixels.isEmpty {
            // By the rule of `cut`, so that they end together. Between two pixels Quartz takes longer.
            picture = context.convertToUserSpace(ownPixels.rect)
          } else {
            let start = context.convertToUserSpace(pixels.start)
            picture = place.offsetBy(dx: start.x, dy: start.y)
          }
          if hasPixels { cut = context.convertToUserSpace(pixels.rect) }
        }
      }
      if !cut.contains(picture) { cut.clip() }
      // Quartz draws a bitmap with its first row at the largest y.
      context.translateBy(x: picture.minX, y: picture.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(bitmap, in: CGRect(origin: .zero, size: picture.size))
    }

    /// The place in a drawing that has no pixels itself: on a layer's in those of its window, on a
    /// page of a PDF in whole points. A page has no pixel that a thinner picture could be less than.
    private var placeWithoutPixels: CGRect {
      if NSGraphicsContext.current?.isDrawingToScreen == true {
        return placeOfWholePicture(pixelsPerPoint: windowDensity)
      }
      let place = placeOfWholePicture(unitsPerPoint: 1)
      return place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1, inWholeUnits: false) : place
    }

    override func updateLayer() { layer?.contents = isOnScreen && canBeSeen ? bitmap : nil }

    /// A layer that nobody can see stays empty: finding its bitmap costs. A drawing paints by
    /// `draw(_:)`, which AppKit does not call under an alpha of 0.
    private var canBeSeen: Bool {
      guard !(window is NativeMacDrawingWindow), !isHiddenOrHasHiddenAncestor else { return false }

      // Out of its window a view keeps its layers, which a host can still draw.
      return window != nil || layer?.superlayer != nil
    }

    override func viewDidUnhide() {
      super.viewDidUnhide()
      if !isPainted { updateLayer() }
    }

    /// Found only when it is shown: a document can hold many hidden pictures.
    private var bitmap: CGImage? {
      if foundBitmap == nil {
        foundBitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
      }
      return foundBitmap
    }

    /// The layer's bitmap is set here and not on demand: a drawing into a bitmap would answer the
    /// demand with a painted copy, and leave it in the layer.
    private func showPicture() {
      layerContentsRedrawPolicy = isPainted ? .onSetNeedsDisplay : .never
      if isPainted { needsDisplay = true } else { updateLayer() }
    }

    /// AppKit calls it for another screen scale and when the view comes into a window.
    override func viewDidChangeBackingProperties() {
      super.viewDidChangeBackingProperties()
      let density = window?.backingScaleFactor ?? 1
      if isPainted, density != windowDensity { needsDisplay = true }
      windowDensity = density
      putInPlace()
      if !isPainted { updateLayer() }
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      let isAnotherSize = drawCommand.scaleFactor != draw.scaleFactor
      let isPaintedOtherwise = self.image !== image || drawCommand.scaleType != draw.scaleType
      if self.image !== image { self.image = image }
      drawCommand = draw
      describe(draw)
      if isPaintedOtherwise || isAnotherSize { putInPlace() }
      // Its new place tells whether the bitmap is needed.
      if isPaintedOtherwise { showPicture() }
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != self.box else { return }

      let isOnlyMoved = box.size == self.box.size
      self.box = box
      if isOnlyMoved {
        frame = shownPart(of: placeInBox.offsetBy(dx: box.minX, dy: box.minY)) ?? box
      } else {
        if isPainted { needsDisplay = true }
        putInPlace()
      }
    }

    private func putInPlace() {
      let pixelsPerPoint = Self.length(convertToBacking(Self.pointAlongX))
      // A crop fills its box, and finds its place there when it is painted.
      placeInBox =
        isPainted
        ? CGRect(origin: .zero, size: box.size)
        : placeOfWholePicture(pixelsPerPoint: pixelsPerPoint)
      let whole = placeInBox.offsetBy(dx: box.minX, dy: box.minY)
      let shown = shownPart(of: whole)
      let wasOnScreen = isOnScreen
      isOnScreen = shown != nil
      // What is less than a pixel here may be more in a drawing: the view stays.
      frame = shown ?? box
      if isOnScreen != wasOnScreen, !isPainted { updateLayer() }
      let part = shown.map { NativeImageGeometry.part(of: whole, in: $0) } ?? Self.wholePart
      if layer?.contentsRect != part { layer?.contentsRect = part }
      chooseFilter(for: whole.size, pixelsAlongX: pixelsPerPoint)
    }

    /// What the box leaves of the picture at `place`; nil for a picture without a pixel of the screen.
    private func shownPart(of place: CGRect) -> CGRect? {
      let shown = place.intersection(box)
      return shown.isEmpty ? nil : shown
    }

    /// As an `NSImageView`: without `.trilinear` a layer skips pixels of a picture that it makes more
    /// than twice smaller, and with it a picture that is reduced less is blurred.
    private func chooseFilter(for size: CGSize, pixelsAlongX: CGFloat) {
      let width = size.width * pixelsAlongX
      let height = size.height * Self.length(convertToBacking(Self.pointAlongY))
      // The last digits of a turned length are off; `Float` rounds them away.
      let reduction = Float(max(image.size.width / width, image.size.height / height))
      let skipsPixels = !isPainted && reduction > Self.reductionThatSkipsPixels
      let filter: CALayerContentsFilter = skipsPixels ? .trilinear : .linear
      if layer?.minificationFilter != filter { layer?.minificationFilter = filter }
    }

    /// Where `ImageScaling` puts the picture from the corner of its box, in whole pixels of a screen
    /// or a drawing. A thin picture that has not one of a small drawing's pixels is in whole points.
    private func placeOfWholePicture(pixelsPerPoint: CGFloat) -> CGRect {
      let place = pixelsPerPoint > 0 ? placeOfWholePicture(unitsPerPoint: pixelsPerPoint) : .zero
      return pixelsPerPoint < 1 && place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    private func placeOfWholePicture(
      unitsPerPoint: CGFloat, inWholeUnits: Bool = true
    ) -> CGRect {
      let place = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size),
        destination: CGRect(
          x: 0, y: 0, width: box.width * unitsPerPoint, height: box.height * unitsPerPoint),
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: inWholeUnits, roomRounding: Self.roomRounding * unitsPerPoint,
        ownScale: unitsPerPoint)
      return CGRect(
        x: place.minX / unitsPerPoint, y: place.minY / unitsPerPoint,
        width: place.width / unitsPerPoint, height: place.height / unitsPerPoint)
    }

    private static let wholePart = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Turned by a parent it keeps its length, and neither of its sides is the scale.
    private static let pointAlongX = CGSize(width: 1, height: 0)
    private static let pointAlongY = CGSize(width: 0, height: 1)

    /// The pixels of a drawing whose sides run along those of the view.
    private struct PixelGrid {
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

    private static func length(_ line: CGSize) -> CGFloat { hypot(line.width, line.height) }

    /// Linear smoothing mixes two pixels of the picture along each axis.
    private static let reductionThatSkipsPixels: Float = 2

    /// AndroidX rounds a room to `Float` at each share and padding: below 2048 points by 1/16384 at
    /// most. This is for eight of them.
    private static let roomRounding: CGFloat = 8 / 16_384

    private func show(alpha: Float) {
      let opacity = CGFloat(min(max(alpha, 0), 1))
      if alphaValue != opacity { alphaValue = opacity }
    }

    private func describe(_ draw: NativeSwiftImageDrawSnapshot) {
      setAccessibilityElement(draw.contentDescription != nil)
      setAccessibilityLabel(draw.contentDescription)
      setAccessibilityIdentifier("rc-native-image-\(draw.imageID)")
    }
  }
#endif
