#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// The picture of an image component: the part of it that shows, where its scale type puts it.
  ///
  /// Its layer holds the picture and cuts it. An `NSImageView` shows only whole pictures.
  final class NativeMacImageView: NSView {
    private(set) var image: NSImage
    private var drawCommand: NativeSwiftImageDrawSnapshot
    /// The box of the last placement; nil once the picture or its command has changed.
    private var placedBox: CGRect?
    /// The part of the picture that shows, as shares of its width and height.
    private var part = CGRect(x: 0, y: 0, width: 1, height: 1)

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

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
      // Drawing the window into a bitmap would convert an `NSImage` anew each time.
      layer?.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
      layer?.contentsRect = part
    }

    /// Shows another picture or command; the component's next layout puts it in its place.
    func update(image: NSImage, draw: NativeSwiftImageDrawSnapshot, alpha: Float) {
      show(alpha: alpha)
      guard self.image !== image || drawCommand != draw else { return }

      if self.image !== image {
        self.image = image
        needsDisplay = true
      }
      drawCommand = draw
      placedBox = nil
      describe(draw)
    }

    /// Puts the picture in `box` by its scale type, cut at its edges.
    func place(in box: CGRect) {
      guard box != placedBox else { return }

      placedBox = box
      let whole = NativeImageGeometry.destination(
        source: CGRect(origin: .zero, size: image.size), destination: box,
        scaleType: drawCommand.scaleType, scaleFactor: CGFloat(drawCommand.scaleFactor),
        cutsToWholePixels: false)
      let shown = whole.intersection(box)
      isHidden = shown.isEmpty
      guard !isHidden else { return }

      frame = shown
      // The part is cut the same at both ends, so it does not matter which way the layer counts.
      let part = CGRect(
        x: (shown.minX - whole.minX) / whole.width, y: (shown.minY - whole.minY) / whole.height,
        width: shown.width / whole.width, height: shown.height / whole.height)
      guard part != self.part else { return }

      self.part = part
      needsDisplay = true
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
