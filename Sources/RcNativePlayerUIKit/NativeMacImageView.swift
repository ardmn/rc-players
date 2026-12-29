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
    /// Where the whole picture is, in this view, which is the part of it that shows.
    private var picture = CGRect.zero

    init(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      self.image = image
      drawCommand = draw
      super.init(frame: .zero)
      wantsLayer = true
      layerContentsRedrawPolicy = .onSetNeedsDisplay
      layerContentsPlacement = .scaleAxesIndependently
      // A layer skips pixels of a picture that it makes much smaller, unless told otherwise.
      layer?.minificationFilter = .trilinear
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

    /// The part of a layer's picture is counted from the top, as `picture` is.
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
      // A view may paint outside its bounds unless it cuts what it paints.
      bounds.clip()
      image.draw(
        in: picture, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: nil)
    }

    override func updateLayer() {
      // Drawing the window into a bitmap would convert an `NSImage` anew each time.
      layer?.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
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
      let scaled = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size), destination: room(of: box),
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: false)
      let whole =
        scaled.size == image.size
        ? CGRect(origin: Self.origin(ofUnscaled: image.size, in: box), size: image.size) : scaled
      let shown = whole.intersection(box)
      isHidden = shown.isEmpty
      guard !isHidden else { return }

      let picture = whole.offsetBy(dx: -shown.minX, dy: -shown.minY)
      if isPainted, frame.size != shown.size || picture != self.picture { needsDisplay = true }
      frame = shown
      self.picture = picture
      let layerPart =
        isPainted
        ? CGRect(x: 0, y: 0, width: 1, height: 1) : NativeImageGeometry.part(of: whole, in: shown)
      if layer?.contentsRect != layerPart { layer?.contentsRect = layerPart }
    }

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
