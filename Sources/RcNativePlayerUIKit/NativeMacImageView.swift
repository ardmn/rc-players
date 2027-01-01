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
    /// Whether the picture covers a pixel of the screen, were no parent zoomed.
    private var isOnScreen = false
    /// Pixels a point of the last window on a screen, whatever the zoom; nil before the first.
    private var windowDensity: CGFloat?
    /// Whether the crop in the layer was painted under a zoom of a parent.
    private var isPaintedZoomed = false
    /// Whether `placeInBox` is in the pixels of a window of `windowDensity`.
    private var isPlacedForWindow = false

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
      // Nothing can be seen before the first layout, which shows the picture.
      layerContentsRedrawPolicy = .onSetNeedsDisplay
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
      // A drawing of a part of the page asks every view. Rounding moves an edge by less than a pixel.
      let asked = dirtyRect.insetBy(dx: -1 / across, dy: -1 / down)
      guard !dirtyRect.isEmpty, asked.intersects(room) else { return }

      // A bitmap has pixels of its own. A layer records the drawing for the pixels of its window.
      let hasPixels = context.width > 0
      let isLayer = !hasPixels && NSGraphicsContext.current?.isDrawingToScreen == true
      // A drawing takes the picture from its bitmap, not from the layers of its window.
      if isLayer, window is NativeMacDrawingWindow { return }
      if isLayer { isPaintedZoomed = isZoom(across, down) }
      let place =
        if hasPixels {
          placeInDrawing(pixelsPerPoint: across)
        } else if isLayer {
          placeOnScreen(pixelsPerPoint: across)
        } else {
          placeOnPage
        }
      guard !place.isEmpty else { return }

      var (picture, cut) = (place.offsetBy(dx: room.minX, dy: room.minY), room)
      if hasPixels || isLayer, let grid = PixelGrid(toPixels, viewOrigin: frame.origin) {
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
      guard dirtyRect.intersects(picture.intersection(cut)), let bitmap else { return }

      if !cut.contains(picture) { cut.clip() }
      // Quartz draws a bitmap with its first row at the largest y.
      context.translateBy(x: picture.minX, y: picture.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(bitmap, in: CGRect(origin: .zero, size: picture.size))
    }

    /// In whole points: a page of a PDF has no pixels, so none that a thinner picture could be less
    /// than.
    private var placeOnPage: CGRect {
      let place = placeOfWholePicture(unitsPerPoint: 1)
      return place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1, inWholeUnits: false) : place
    }

    /// A thin picture that has not one of a small drawing's pixels is in whole points.
    private func placeInDrawing(pixelsPerPoint: CGFloat) -> CGRect {
      let place = placeOfWholePicture(unitsPerPoint: pixelsPerPoint)
      return pixelsPerPoint < 1 && place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    /// The last digits of a scale can be lost; `Float` rounds them away.
    private func isZoom(_ across: CGFloat, _ down: CGFloat) -> Bool {
      let density = Float(windowDensity ?? 1)
      return Float(across) != density || Float(down) != density
    }

    /// The layer of a drawing's window stays empty: a drawing paints by `draw(_:)`, and finding the
    /// bitmap costs.
    override func updateLayer() {
      layer?.contents = isOnScreen && !(window is NativeMacDrawingWindow) ? bitmap : nil
    }

    /// The window of a drawing is never on a screen, and its pixels are not those of the drawing.
    private var windowOnScreen: NSWindow? {
      let window = window
      return window is NativeMacDrawingWindow ? nil : window
    }

    override func viewDidUnhide() {
      super.viewDidUnhide()
      if !isPainted { fillLayer() }
    }

    /// The layer's bitmap is set here and not on demand: a drawing into a bitmap would answer the
    /// demand with a painted copy, and leave it in the layer. Only a layer that is hidden or stands in
    /// no tree waits to be asked: it may never be seen, and finding its bitmap costs.
    private func fillLayer() {
      let isInTree = window != nil || layer?.superlayer != nil
      let canBeSeen = isInTree && !isHiddenOrHasHiddenAncestor
      layerContentsRedrawPolicy = canBeSeen ? .never : .onSetNeedsDisplay
      if canBeSeen { updateLayer() } else { needsDisplay = true }
    }

    /// Found only when it is shown: a document can hold many hidden pictures.
    private var bitmap: CGImage? {
      if foundBitmap == nil {
        foundBitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
      }
      return foundBitmap
    }

    private func showPicture() {
      guard isPainted else { return fillLayer() }

      layerContentsRedrawPolicy = .onSetNeedsDisplay
      needsDisplay = true
    }

    /// AppKit calls it for another screen scale and when the view comes into a window.
    override func viewDidChangeBackingProperties() {
      super.viewDidChangeBackingProperties()
      let screenWindow = windowOnScreen
      let density = screenWindow?.backingScaleFactor ?? windowDensity
      let isAnotherDensity = density != windowDensity
      windowDensity = density
      // The first layout does the rest.
      guard !box.isEmpty else { return }

      // Painting at each step of a zoom costs: the painting of one lasts until the full size.
      if isPainted, isAnotherDensity || (isPaintedZoomed && !isZoom(pixelsAlongX, pixelsAlongY)) {
        needsDisplay = true
      }
      if isAnotherDensity || !isPlacedForWindow || screenWindow == nil {
        putInPlace()
      } else {
        chooseFilter(for: placeInBox.size)
      }
      if !isPainted, screenWindow == nil || !isFilled { fillLayer() }
    }

    /// Whether the layer has all it needs in a window on a screen, as when its view comes back.
    private var isFilled: Bool {
      isOnScreen && layerContentsRedrawPolicy == .never && layer?.contents != nil
    }

    /// AppKit tells only this to a view that leaves its window. Its layers can still be drawn.
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard window == nil, !isPainted, !isOnScreen, !box.isEmpty else { return }

      putInPlace()
      if isOnScreen { fillLayer() }
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      let isAnotherSize =
        drawCommand.scaleFactor != draw.scaleFactor
        && draw.scaleType == NativeSwiftImageScaleType.fixed
      let isPaintedOtherwise = self.image !== image || drawCommand.scaleType != draw.scaleType
      if self.image !== image { self.image = image }
      drawCommand = draw
      describe(draw)
      let wasOnScreen = isOnScreen
      if isPaintedOtherwise || isAnotherSize { putInPlace() }
      // Its new place tells whether the bitmap is needed.
      if isPaintedOtherwise || isOnScreen != wasOnScreen { showPicture() }
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != self.box else { return }

      let isOnlyMoved = box.size == self.box.size
      let (wasEmpty, wasOnScreen) = (self.box.isEmpty, isOnScreen)
      self.box = box
      if isOnlyMoved {
        frame = shownPart(of: placeInBox.offsetBy(dx: box.minX, dy: box.minY)) ?? box
        // AppKit does not tell of another parent, whose zoom can differ.
        if !isPainted { chooseFilter(for: placeInBox.size) }
      } else {
        putInPlace()
        if isPainted {
          needsDisplay = true
        } else if wasEmpty || isOnScreen != wasOnScreen {
          fillLayer()
        }
      }
    }

    /// A zoom of a parent changes no place: AppKit does not tell of each. The caller fills the layer.
    private func putInPlace() {
      // A crop fills its box, and finds its place there when it is painted.
      let placeInWindow = isPainted ? CGRect(origin: .zero, size: box.size) : placeInLastWindow
      isPlacedForWindow = placeInWindow != nil
      placeInBox = placeInWindow ?? placeWithoutWindow
      let whole = placeInBox.offsetBy(dx: box.minX, dy: box.minY)
      let shown = shownPart(of: whole)
      isOnScreen = shown != nil
      // What is less than a pixel here may be more in a drawing: the view stays.
      frame = shown ?? box
      let part = Self.part(of: whole, in: shown)
      if layer?.contentsRect != part { layer?.contentsRect = part }
      chooseFilter(for: whole.size)
    }

    /// A new layer of a view that keeps its place has to show the same. A bitmap that was never
    /// needed is not looked for: `fillLayer()` does, once the picture can be seen.
    override func makeBackingLayer() -> CALayer {
      let layer = super.makeBackingLayer()
      guard isOnScreen, !isPainted else { return layer }

      let whole = placeInBox.offsetBy(dx: box.minX, dy: box.minY)
      layer.contentsRect = Self.part(of: whole, in: shownPart(of: whole))
      layer.minificationFilter = filter(for: whole.size)
      layer.contents = foundBitmap
      return layer
    }

    /// The part of its bitmap that a layer shows.
    private static func part(of whole: CGRect, in shown: CGRect?) -> CGRect {
      shown.map { NativeImageGeometry.part(of: whole, in: $0) } ?? wholePart
    }

    /// The place in the pixels of the window, or of the one that the view has left, as long as the
    /// picture covers one of them.
    private var placeInLastWindow: CGRect? {
      let window = window
      guard let windowDensity, !(window is NativeMacDrawingWindow) else { return nil }

      let place = placeOfWholePicture(unitsPerPoint: windowDensity)
      return window != nil || !place.isEmpty ? place : nil
    }

    /// What the box leaves of the picture at `place`; nil for a picture without a pixel of the screen.
    private func shownPart(of place: CGRect) -> CGRect? {
      let shown = place.intersection(box)
      return shown.isEmpty ? nil : shown
    }

    /// As an `NSImageView`: without `.trilinear` a layer skips pixels of a picture that it makes more
    /// than twice smaller, and with it a picture that is reduced less is blurred.
    private func filter(for size: CGSize) -> CALayerContentsFilter {
      guard !isPainted, size.width > 0, size.height > 0 else { return .linear }

      let (own, width, height) = (image.size, size.width * pixelsAlongX, size.height * pixelsAlongY)
      // The last digits of a turned length are off; `Float` rounds them away.
      let reduction = Float(max(own.width / width, own.height / height))
      return reduction > Self.reductionThatSkipsPixels ? .trilinear : .linear
    }

    private func chooseFilter(for size: CGSize) {
      let filter = filter(for: size)
      if layer?.minificationFilter != filter { layer?.minificationFilter = filter }
    }

    /// Pixels a point of the view has on the screen, with the zoom of its parents.
    private var pixelsAlongX: CGFloat { Self.length(convertToBacking(Self.pointAlongX)) }
    private var pixelsAlongY: CGFloat { Self.length(convertToBacking(Self.pointAlongY)) }

    private func placeOnScreen(pixelsPerPoint: CGFloat) -> CGRect {
      pixelsPerPoint > 0 ? placeOfWholePicture(unitsPerPoint: pixelsPerPoint) : .zero
    }

    /// Nobody knows the pixels that the layers will be drawn into, so a scaled picture is not rounded.
    /// One of its own size stays sharp in whole points.
    private var placeWithoutWindow: CGRect {
      let place = placeOfWholePicture(unitsPerPoint: 1, inWholeUnits: false)
      return place.size == image.size ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    /// Where `ImageScaling` puts the picture from the corner of its box, in whole pixels of a screen
    /// or a drawing, or in whole points.
    private func placeOfWholePicture(
      unitsPerPoint: CGFloat, inWholeUnits: Bool = true
    ) -> CGRect {
      let ownSize = image.size
      let room = CGSize(width: box.width * unitsPerPoint, height: box.height * unitsPerPoint)
      var place = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: ownSize),
        destination: CGRect(origin: .zero, size: room),
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: inWholeUnits, roomRounding: Self.roomRounding * unitsPerPoint,
        ownScale: unitsPerPoint)
      if inWholeUnits, !place.isEmpty {
        // Cut to whole units it would end before its box, and leave a line of the background before
        // the picture beside it.
        let fills = sidesOfBox(filledBy: ownSize)
        if fills.across, place.width < room.width {
          (place.origin.x, place.size.width) = (0, room.width)
        }
        if fills.down, place.height < room.height {
          (place.origin.y, place.size.height) = (0, room.height)
        }
      }
      return CGRect(
        x: place.minX / unitsPerPoint, y: place.minY / unitsPerPoint,
        width: place.width / unitsPerPoint, height: place.height / unitsPerPoint)
    }

    /// The sides of the box that the scale type makes the picture as long as, whatever the density.
    /// A crop is cut by its box instead.
    private func sidesOfBox(filledBy picture: CGSize) -> (across: Bool, down: Bool) {
      let (width, height) = (picture.width, picture.height)
      let (pictureAcross, boxAcross) = (width * box.height, box.width * height)
      let longer = max(pictureAcross, boxAcross)
      let areAlike = min(pictureAcross, boxAcross) >= longer * (1 - Self.roundingOfProportion)
      let isAsWide = areAlike || pictureAcross > boxAcross
      let isAsHigh = areAlike || pictureAcross < boxAcross
      switch drawCommand.scaleType {
      case NativeSwiftImageScaleType.fillBounds: return (true, true)
      case NativeSwiftImageScaleType.fitWidth: return (true, isAsHigh)
      case NativeSwiftImageScaleType.fitHeight: return (isAsWide, true)
      case NativeSwiftImageScaleType.fit: return (isAsWide, isAsHigh)
      case NativeSwiftImageScaleType.inside:
        let hasOwnSize = width < box.width && height < box.height
        return hasOwnSize ? (false, false) : (isAsWide, isAsHigh)
      default: return (false, false)
      }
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

    /// What a few lengths kept as `Float` leave between a picture and a box of its proportion.
    private static let roundingOfProportion = CGFloat(8 * Float.ulpOfOne)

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
