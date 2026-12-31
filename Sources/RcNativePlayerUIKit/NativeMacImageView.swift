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
    private(set) var image: NSImage { didSet { bitmap = Self.bitmap(of: image) } }
    /// The bitmap of `image`: finding it anew takes longer than drawing it.
    private var bitmap: CGImage?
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
      bitmap = Self.bitmap(of: image)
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
      guard let context = NSGraphicsContext.current?.cgContext, let bitmap else { return }

      let room = box.offsetBy(dx: -frame.minX, dy: -frame.minY)
      let alongX = context.convertToDeviceSpace(Self.pointAlongX)
      let alongY = context.convertToDeviceSpace(Self.pointAlongY)
      let (across, down) = (Self.length(alongX), Self.length(alongY))
      // A bitmap has pixels of its own. A layer records the drawing for its window's pixels.
      let hasPixels = context.width > 0
      let place =
        hasPixels ? placeOfWholePicture(pixelsPerPoint: across) : placeWithoutPixels
      // A layer is drawn again at another zoom without this method: its corner is rounded at none.
      let isUnzoomedLayer =
        NSGraphicsContext.current?.isDrawingToScreen == true
        && across == windowDensity && down == windowDensity
      var (picture, cut) = (place.offsetBy(dx: room.minX, dy: room.minY), room)
      if hasPixels || isUnzoomedLayer, Self.isLevel(alongX), Self.isLevel(alongY) {
        let grid = PixelGrid(context: context, across: across, down: down, alongX: alongX)
        let pixels = grid.nearest(to: room)
        if !pixels.isEmpty {
          // Quartz takes longer for a picture that ends between two pixels.
          if hasPixels, across != down, place.width >= 1 / across, place.height >= 1 / down {
            // `place` counts in the pixels along x: its rows can end anywhere.
            picture = context.convertToUserSpace(grid.nearest(to: picture).rect)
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

    override func updateLayer() { layer?.contents = isOnScreen ? bitmap : nil }

    private static func bitmap(of image: NSImage) -> CGImage? {
      image.cgImage(forProposedRect: nil, context: nil, hints: nil)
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
      if isPaintedOtherwise { showPicture() }
      if isPaintedOtherwise || isAnotherSize { putInPlace() }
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

    /// The sine of quarter turns, which are a last digit away from whole numbers, is below it.
    nonisolated private static let leastTurn: CGFloat = 1e-6

    /// Whether `line` runs along a side of the pixels.
    private static func isLevel(_ line: CGSize) -> Bool {
      min(abs(line.width), abs(line.height)) <= leastTurn * length(line)
    }

    /// The pixels of a drawing whose sides run along those of the view.
    private struct PixelGrid {
      let context: CGContext
      /// Pixels a point of the view along its x and its y.
      let across: CGFloat
      let down: CGFloat
      /// A point along the view's x, in pixels: a quarter turn puts it on the drawing's y.
      let alongX: CGSize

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

      /// The pixels nearest to the corners of `rect`. A side with a whole number of pixels keeps it
      /// wherever it stands: two corners at half a pixel lose their last digits apart.
      func nearest(to rect: CGRect) -> Pixels {
        let start = context.convertToDeviceSpace(rect.origin)
        let end = context.convertToDeviceSpace(CGPoint(x: rect.maxX, y: rect.maxY))
        let (width, height) = (rect.width * across, rect.height * down)
        let isAside = abs(alongX.width) < abs(alongX.height)
        let x = Self.nearest(from: start.x, to: end.x, length: isAside ? height : width)
        let y = Self.nearest(from: start.y, to: end.y, length: isAside ? width : height)
        return Pixels(start: CGPoint(x: x.start, y: y.start), end: CGPoint(x: x.end, y: y.end))
      }

      private static func nearest(
        from start: CGFloat, to end: CGFloat, length: CGFloat
      ) -> (start: CGFloat, end: CGFloat) {
        let (first, whole) = (nearestEdge(to: start), length.rounded())
        let isWhole = abs(length - whole) <= length * slantedLength
        return (first, isWhole ? first + (end < start ? -whole : whole) : nearestEdge(to: end))
      }

      /// Half a pixel goes the same way on both sides of 0, where `rounded()` turns.
      private static func nearestEdge(to position: CGFloat) -> CGFloat {
        (position + 0.5).rounded(.down)
      }

      /// At most this share is added to a length by a slant that still counts as level. A length
      /// that is off by more is no whole one: the picture beside it starts at its real end.
      private static let slantedLength = leastTurn * leastTurn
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
