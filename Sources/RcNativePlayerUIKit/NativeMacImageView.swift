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
    /// Whether the picture covers a pixel of the screen.
    private var isOnScreen = false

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
      let pixelsPerPoint = Self.length(alongX)
      // A page of a PDF has no pixels, whatever its scale.
      let hasPixels = context.width > 0
      let place = placeOfWholePicture(pixelsPerPoint: hasPixels ? pixelsPerPoint : 1)
      var (start, cut) = (room.origin, room)
      // The cut of a crop is its edge, which is smooth where it is turned.
      let isTurned = min(abs(alongX.width), abs(alongX.height)) > Self.leastTurn * pixelsPerPoint
      let pixels = Self.nearestPixels(to: context.convertToDeviceSpace(room))
      if hasPixels, !isTurned, !pixels.isEmpty {
        // Quartz takes longer for a picture that ends between two pixels.
        let corner = context.convertToDeviceSpace(start)
        start = context.convertToUserSpace(CGPoint(x: corner.x.rounded(), y: corner.y.rounded()))
        cut = context.convertToUserSpace(pixels.insetBy(dx: Self.sliver, dy: Self.sliver))
      }
      context.setShouldAntialias(isPainted && isTurned)
      cut.clip()
      context.setShouldAntialias(true)
      // Quartz draws a bitmap with its first row at the largest y.
      context.translateBy(x: start.x + place.minX, y: start.y + place.maxY)
      context.scaleBy(x: 1, y: -1)
      context.draw(bitmap, in: CGRect(origin: .zero, size: place.size))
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
      putInPlace()
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      if self.image !== image { self.image = image }
      drawCommand = draw
      describe(draw)
      showPicture()
      putInPlace()
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != self.box else { return }

      if isPainted, box.size != self.box.size { needsDisplay = true }
      self.box = box
      putInPlace()
    }

    private func putInPlace() {
      let pixelsPerPoint = Self.length(convertToBacking(Self.pointAlongX))
      // A crop fills its box, and finds its place there when it is painted.
      let whole =
        isPainted
        ? box
        : placeOfWholePicture(pixelsPerPoint: pixelsPerPoint).offsetBy(dx: box.minX, dy: box.minY)
      let shown = whole.intersection(box)
      let wasOnScreen = isOnScreen
      isOnScreen = !shown.isEmpty
      // What is less than a pixel here may be more in a drawing: the view stays.
      frame = isOnScreen ? shown : box
      if isOnScreen != wasOnScreen, !isPainted { updateLayer() }
      let part = isOnScreen ? NativeImageGeometry.part(of: whole, in: shown) : Self.wholePart
      if layer?.contentsRect != part { layer?.contentsRect = part }
      chooseFilter(for: whole.size)
    }

    /// As an `NSImageView`: without `.trilinear` a layer skips pixels of a picture that it makes more
    /// than twice smaller, and with it a picture that is reduced less is blurred.
    private func chooseFilter(for size: CGSize) {
      let width = Self.length(convertToBacking(CGSize(width: size.width, height: 0)))
      let height = Self.length(convertToBacking(CGSize(width: 0, height: size.height)))
      // The last digits of a turned length are off; `Float` rounds them away.
      let reduction = Float(max(image.size.width / width, image.size.height / height))
      let skipsPixels = !isPainted && reduction > Self.reductionThatSkipsPixels
      layer?.minificationFilter = skipsPixels ? .trilinear : .linear
    }

    /// Where `ImageScaling` puts the picture from the corner of its box, in whole pixels of a screen
    /// or a drawing. A thin picture that has not one of a small drawing's pixels is in whole points.
    private func placeOfWholePicture(pixelsPerPoint: CGFloat) -> CGRect {
      let place = pixelsPerPoint > 0 ? placeOfWholePicture(unitsPerPoint: pixelsPerPoint) : .zero
      return pixelsPerPoint < 1 && place.isEmpty ? placeOfWholePicture(unitsPerPoint: 1) : place
    }

    private func placeOfWholePicture(unitsPerPoint: CGFloat) -> CGRect {
      let place = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size),
        destination: CGRect(
          x: 0, y: 0, width: box.width * unitsPerPoint, height: box.height * unitsPerPoint),
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        roomRounding: Self.roomRounding * unitsPerPoint, ownScale: unitsPerPoint)
      return CGRect(
        x: place.minX / unitsPerPoint, y: place.minY / unitsPerPoint,
        width: place.width / unitsPerPoint, height: place.height / unitsPerPoint)
    }

    private static let wholePart = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Turned by a parent it keeps its length, and neither of its sides is the scale.
    private static let pointAlongX = CGSize(width: 1, height: 0)

    /// The sine of quarter turns, which are a last digit away from whole numbers, is below it.
    private static let leastTurn: CGFloat = 1e-6

    /// Of a pixel. A cut that is not smooth paints each pixel it touches, so the last digits of its
    /// edge must not reach the next one.
    private static let sliver: CGFloat = 0.001

    private static func nearestPixels(to rect: CGRect) -> CGRect {
      let (minX, minY) = (rect.minX.rounded(), rect.minY.rounded())
      return CGRect(
        x: minX, y: minY, width: rect.maxX.rounded() - minX, height: rect.maxY.rounded() - minY)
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
