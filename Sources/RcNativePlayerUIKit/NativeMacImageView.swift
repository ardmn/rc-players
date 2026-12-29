#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  ///
  /// Its layer holds the picture and cuts it; an `NSImageView` shows only whole pictures. A crop is
  /// painted instead: a small box then does not keep all of a large picture in memory.
  final class NativeMacImageView: NSView {
    private(set) var image: NSImage
    private var drawCommand: NativeSwiftImageDrawSnapshot
    /// The box of the last placement; nil once the picture or its command has changed.
    private var placedBox: CGRect?
    /// How large the whole picture is, of which this view shows a part.
    private var pictureSize = CGSize.zero

    init(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      self.image = image
      drawCommand = draw
      super.init(frame: .zero)
      wantsLayer = true
      layerContentsRedrawPolicy = .onSetNeedsDisplay
      layerContentsPlacement = .scaleAxesIndependently
      setAccessibilityRole(.image)
      show(alpha: alpha)
      describe(draw)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    private var isPainted: Bool { drawCommand.scaleType == NativeSwiftImageScaleType.crop }

    override var wantsUpdateLayer: Bool { !isPainted }

    /// The part of a layer's picture is counted from the top.
    nonisolated override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
      guard let context = NSGraphicsContext.current?.cgContext else { return }

      // A view may paint outside its bounds unless it cuts what it paints.
      bounds.clip()
      image.draw(
        in: wholePixels(in: context), from: .zero, operation: .sourceOver, fraction: 1,
        respectFlipped: true, hints: nil)
    }

    /// Where a crop is painted: whole pixels of `context` from the corner, and as many long. Quartz
    /// takes longer for a picture that ends between two pixels.
    private func wholePixels(in context: CGContext) -> CGRect {
      let corner = context.convertToDeviceSpace(bounds.origin)
      let start = context.convertToUserSpace(
        CGPoint(x: corner.x.rounded(), y: corner.y.rounded()))
      // One scale for both sides keeps the shape of the room where the two of `context` differ.
      let pixelsPerPoint = Self.length(context.convertToDeviceSpace(Self.pointAlongX))
      let place = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size),
        destination: CGRect(
          x: 0, y: 0, width: bounds.width * pixelsPerPoint,
          height: bounds.height * pixelsPerPoint),
        scaleType: drawCommand.scaleType, scaleFactor: 1,
        roomRounding: Self.roomRounding * pixelsPerPoint)
      return CGRect(
        x: start.x + place.minX / pixelsPerPoint, y: start.y + place.minY / pixelsPerPoint,
        width: place.width / pixelsPerPoint, height: place.height / pixelsPerPoint)
    }

    override func updateLayer() {
      // Drawing the window into a bitmap would convert an `NSImage` anew each time.
      layer?.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// AppKit calls it for another screen scale and when the view comes into a window.
    override func viewDidChangeBackingProperties() {
      super.viewDidChangeBackingProperties()
      chooseFilter()
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      let wasPainted = isPainted
      let isAnotherImage = self.image !== image
      self.image = image
      drawCommand = draw
      if isAnotherImage || isPainted != wasPainted { needsDisplay = true }
      placedBox = nil
      describe(draw)
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != placedBox else { return }

      placedBox = box
      // A crop fills its box, and finds its place there when it is painted.
      let whole = isPainted ? box : placeOfWholePicture(in: box)
      let shown = whole.intersection(box)
      isHidden = shown.isEmpty
      guard !isHidden else { return }

      if isPainted, frame.size != shown.size { needsDisplay = true }
      frame = shown
      pictureSize = whole.size
      let layerPart = NativeImageGeometry.part(of: whole, in: shown)
      if layer?.contentsRect != layerPart { layer?.contentsRect = layerPart }
      chooseFilter()
    }

    private func placeOfWholePicture(in box: CGRect) -> CGRect {
      let scaled = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size), destination: room(of: box),
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: false)
      return scaled.size == image.size
        ? CGRect(origin: Self.origin(ofUnscaled: image.size, in: box), size: image.size) : scaled
    }

    /// As an `NSImageView`: without `.trilinear` a layer skips pixels of a picture that it makes more
    /// than twice smaller, and with it a picture that is reduced less is blurred.
    private func chooseFilter() {
      let width = Self.length(convertToBacking(CGSize(width: pictureSize.width, height: 0)))
      let height = Self.length(convertToBacking(CGSize(width: 0, height: pictureSize.height)))
      // The last digits of a turned length are off; `Float` rounds them away.
      let reduction = Float(max(image.size.width / width, image.size.height / height))
      let skipsPixels = !isPainted && reduction > Self.reductionThatSkipsPixels
      layer?.minificationFilter = skipsPixels ? .trilinear : .linear
    }

    /// Turned by a parent it keeps its length, and neither of its sides is the scale.
    private static let pointAlongX = CGSize(width: 1, height: 0)

    private static func length(_ line: CGSize) -> CGFloat { hypot(line.width, line.height) }

    /// Linear smoothing mixes two pixels of the picture along each axis.
    private static let reductionThatSkipsPixels: Float = 2

    /// The box to scale the picture to. As wide or as high as the picture but for rounding, it is taken
    /// to be exactly so: the scale would carry the difference to the other side, many times larger.
    private func room(of box: CGRect) -> CGRect {
      func length(_ length: CGFloat, near own: CGFloat) -> CGFloat {
        abs(length - own) <= Self.roomRounding ? own : length
      }
      return CGRect(
        x: box.minX, y: box.minY, width: length(box.width, near: image.size.width),
        height: length(box.height, near: image.size.height))
    }

    /// The whole number of points from the corner of `box` that is nearest to its middle: half a
    /// point more would mix each two pixels of a picture that is not scaled.
    private static func origin(ofUnscaled size: CGSize, in box: CGRect) -> CGPoint {
      func offset(_ room: CGFloat, _ length: CGFloat) -> CGFloat {
        let middle = (room - length) / 2
        return copysign((abs(middle) - halfAPoint).rounded(.up), middle)
      }
      return CGPoint(
        x: box.minX + offset(box.width, size.width), y: box.minY + offset(box.height, size.height))
    }

    /// Between two points the one nearer to zero is taken, as the cast in ImageScaling.java:172
    /// does. Half of what a room is off reaches its middle.
    private static let halfAPoint: CGFloat = 0.5 + roomRounding / 2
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
