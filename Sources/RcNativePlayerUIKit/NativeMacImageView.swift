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
    /// The part of the picture that shows, as shares of its width and height.
    private var part = wholePicture
    private static let wholePicture = CGRect(x: 0, y: 0, width: 1, height: 1)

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

    override func draw(_ dirtyRect: NSRect) {
      let size = CGSize(width: bounds.width / part.width, height: bounds.height / part.height)
      let whole = CGRect(
        x: -part.minX * size.width, y: -part.minY * size.height, width: size.width,
        height: size.height)
      // A view may paint outside its bounds unless it cuts what it paints.
      bounds.clip()
      image.draw(
        in: whole, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: nil)
    }

    override func updateLayer() {
      // Drawing the window into a bitmap would convert an `NSImage` anew each time.
      layer?.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Another screen has pixels of another size to align the picture to.
    override func viewDidChangeBackingProperties() {
      super.viewDidChangeBackingProperties()
      placedBox = nil
      superview?.needsLayout = true
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      if self.image !== image || drawCommand.scaleType != draw.scaleType { needsDisplay = true }
      self.image = image
      drawCommand = draw
      placedBox = nil
      describe(draw)
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != placedBox else { return }

      placedBox = box
      let scaled = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size), destination: box,
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: false)
      let whole = scaled.size == image.size ? alignedToPixels(scaled) : scaled
      let shown = whole.intersection(box)
      isHidden = shown.isEmpty
      guard !isHidden else { return }

      let part = NativeImageGeometry.part(of: whole, in: shown)
      if isPainted, frame.size != shown.size || part != self.part { needsDisplay = true }
      frame = shown
      self.part = part
      // The part is cut the same at both ends, so it does not matter which way the layer counts.
      let layerPart = isPainted ? Self.wholePicture : part
      if layer?.contentsRect != layerPart { layer?.contentsRect = layerPart }
    }

    /// `picture` moved by less than a pixel to where each of its own is one of the screen's, not a
    /// mixture of two.
    private func alignedToPixels(_ picture: CGRect) -> CGRect {
      superview?.backingAlignedRect(picture, options: .alignAllEdgesNearest) ?? picture
    }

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
