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

    private var placement: NativeMacImagePlacement {
      NativeMacImagePlacement(
        ownSize: image.size, box: box.size, scaleType: drawCommand.scaleType,
        scaleFactor: CGFloat(drawCommand.scaleFactor))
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
          placement.placeInDrawing(pixelsPerPoint: across)
        } else if isLayer {
          placement.placeOnScreen(pixelsPerPoint: across)
        } else {
          placement.placeOnPage
        }
      guard !place.isEmpty else { return }

      var (picture, cut) = (place.offsetBy(dx: room.minX, dy: room.minY), room)
      if hasPixels || isLayer, let grid = NativeMacPixelGrid(toPixels, viewOrigin: frame.origin) {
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
      placeInBox = placeInWindow ?? placement.placeWithoutWindow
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

      let place = placement.placeOfWholePicture(unitsPerPoint: windowDensity)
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

    private static let wholePart = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Turned by a parent it keeps its length, and neither of its sides is the scale.
    private static let pointAlongX = CGSize(width: 1, height: 0)
    private static let pointAlongY = CGSize(width: 0, height: 1)

    private static func length(_ line: CGSize) -> CGFloat { hypot(line.width, line.height) }

    /// Linear smoothing mixes two pixels of the picture along each axis.
    private static let reductionThatSkipsPixels: Float = 2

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
