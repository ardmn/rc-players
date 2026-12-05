#if canImport(UIKit)
  import CoreText
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif
  #if canImport(RcPlayerAppleFonts)
    import RcPlayerAppleFonts
  #endif
  import UIKit

  /// A Remote Compose text primitive promoted to a real UIKit text element. Geometry and font
  /// selection remain approximate until the native lane has a resolved layout/text profile.
  ///
  /// Configuring and measuring are separate steps. `apply(documentScale:layoutDensityScale:)`
  /// builds the font and attributed string the label draws; `preferredSize(maximumWidth:)` only
  /// reads them, so a measurement never changes what the label shows. The owner applies the scales
  /// before it measures, at the same points in layout where measuring used to configure the label
  /// itself.
  final class NativeTextLabel: UILabel {
    private var command: NativeDrawCommand
    private var fontNames: [Int: String]
    private var documentScale: CGFloat = 1
    /// The owner's dp-typed geometry scale, which a dp-typed font size resolves with.
    private var layoutDensityScale: CGFloat = 1
    private var layoutDirection: NativeLayoutDirection = .leftToRight
    var fontCompatibility: RemoteComposeAppleFontCompatibility = .standard {
      didSet {
        guard fontCompatibility != oldValue else { return }
        configuredTextScales = nil
        discardMeasurements()
      }
    }
    // Text labels are measured while determining their parent's natural size and again after row
    // and flow layouts assign their final width. Keep the TextKit result only for an identical
    // width and drop every entry whenever the attributed string or its line limits change, so the
    // width is the whole key. Bounded: a label measured at many widths starts over, not grows.
    private var measurementCache = NativeTextMeasurementCache()
    private var lineBreaks = NativeTextLineBreakCache()
    /// The TextKit stack the current text is measured with, built at the first measurement after
    /// the text changes and reused for every width until it changes again.
    private var textLayout: NativeTextKitLayout?
    /// The document scale and font-size scale the font and attributed string were built at.
    private var configuredTextScales: (document: CGFloat, fontSize: CGFloat)?
    private var configuredInterfaceDirection: UIUserInterfaceLayoutDirection?
    private var configuredParagraph = false

    init(
      componentID: Int, commandIndex: Int, command: NativeDrawCommand,
      fontNames: [Int: String]
    ) {
      self.command = command
      self.fontNames = fontNames
      super.init(frame: .zero)
      text = command.text
      textColor = command.color.withAlphaComponent(command.alpha)
      backgroundColor = .clear
      configureParagraph(layoutDirection: .leftToRight)
      adjustsFontForContentSizeCategory = true
      isAccessibilityElement = true
      accessibilityIdentifier = "rc-native-text-\(componentID)-\(commandIndex)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    func update(command: NativeDrawCommand, fontNames: [Int: String]) {
      let fontID = command.textStyle.fontFamilyID
      if self.command == command, self.fontNames[fontID] == fontNames[fontID] {
        self.fontNames = fontNames
        return
      }
      if !NativeRedrawEquality.same(self.command.text, command.text) {
        lineBreaks = NativeTextLineBreakCache()
      }
      self.command = command
      self.fontNames = fontNames
      text = command.text
      textColor = command.color.withAlphaComponent(command.alpha)
      invalidateTextLayout()
      configureParagraph(layoutDirection: layoutDirection)
      configureFont()
      setNeedsLayout()
    }

    /// Builds the label's font and attributed string at `documentScale`, with a dp-typed font
    /// size at `layoutDensityScale` instead, unless they were already built at those scales and
    /// the current layout direction. Call it before `preferredSize`.
    ///
    /// - Parameter layoutDensityScale: the scale the owning component resolves dp-typed geometry
    ///   with, so a DP document's literal font size keeps its proportion to the padding around it.
    func apply(documentScale: CGFloat, layoutDensityScale: CGFloat) {
      self.documentScale = documentScale
      self.layoutDensityScale = layoutDensityScale
      configureFont()
    }

    /// The size the label's configured text takes within `maximumWidth`, laid out by TextKit 1
    /// with no line-fragment padding, the label's line cap and its line-break mode.
    ///
    /// Reads the label and changes nothing a caller can observe: it does not configure the font
    /// or the attributed string (see `apply(documentScale:layoutDensityScale:)`), and only fills
    /// its own cache.
    func preferredSize(maximumWidth: CGFloat) -> CGSize {
      guard let attributedText, maximumWidth > 0 else { return .zero }
      if let cached = measurementCache[maximumWidth] { return cached }
      let layout =
        textLayout
        ?? NativeTextKitLayout(
          text: attributedText, maximumNumberOfLines: numberOfLines,
          lineBreakMode: lineBreakMode)
      textLayout = layout
      let measured = layout.usedRect(width: maximumWidth)
      let size = CGSize(
        width: min(ceil(measured.width), maximumWidth),
        height: ceil(measured.height))
      measurementCache.store(size, at: maximumWidth)
      return size
    }

    func layoutInComponent(
      bounds: CGRect, documentScale: CGFloat, layoutDensityScale: CGFloat,
      layoutDirection: NativeLayoutDirection
    ) {
      configureParagraph(layoutDirection: layoutDirection)
      apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
      let preferred = preferredSize(maximumWidth: bounds.width)
      frame = CGRect(
        origin: .zero,
        size: CGSize(width: bounds.width, height: min(preferred.height, bounds.height)))
    }

    /// Lays the text out in `contentBoxes`' laid-out content box and shows it in its shown one.
    ///
    /// - Parameter isCoreText: Whether the component is a `CoreText`, which clips differently.
    func layoutInComponent(
      _ contentBoxes: NativeSizeAnimatingText, isCoreText: Bool, documentScale: CGFloat,
      layoutDensityScale: CGFloat, layoutDirection: NativeLayoutDirection
    ) {
      configureParagraph(layoutDirection: layoutDirection)
      apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
      let style = command.textStyle
      let paintStyle = NativeSizeAnimatingTextStyle(
        alignment: style.alignment, overflow: style.overflow, maximumLines: style.maxLines,
        isCoreText: isCoreText, hasLineLayoutProperty: style.hasLineLayoutProperty)
      let laidOut = contentBoxes.laidOutContent
      let paint = contentBoxes.paint(
        style: paintStyle, ascent: font.ascender, pointsPerDocumentUnit: documentScale,
        hasLineBreaks: { lineBreaks.hasBreaks(in: command.text ?? "") },
        oneLineWidth: { preferredSize(maximumWidth: .greatestFiniteMagnitude).width })
      let preferred = preferredSize(maximumWidth: paint.measuringWidth)
      var labelX = laidOut.minX + paint.alignmentShift
      if layoutDirection == .rightToLeft, let runWidth = paint.oneRunWidth,
        style.alignment == .start || style.alignment == .end
      {
        // Offset the RTL paragraph's placement to AndroidX's physical edge. Keeping the label's
        // width preserves UILabel's shaping and line breaking, including overhanging glyphs.
        let shown = contentBoxes.shownContent
        labelX =
          style.alignment == .start
          ? shown.minX - (paint.lineWidth - runWidth) : shown.maxX - runWidth
      }
      frame = CGRect(
        x: labelX, y: laidOut.minY, width: paint.lineWidth,
        height: paint.labelHeight(measured: preferred.height, laidOut: laidOut.height))
      layer.mask(to: paint.clip.map { convert($0, from: superview) })
    }

    private func configureFont() {
      let interfaceDirection = effectiveUserInterfaceLayoutDirection
      let fontSizeScale = NativeDensityPolicy.textSizeScale(
        sizeIsDensityTyped: command.textSizeIsDensityTyped,
        layoutDensityScale: layoutDensityScale,
        documentScale: documentScale)
      guard
        configuredTextScales?.document != documentScale
          || configuredTextScales?.fontSize != fontSizeScale
          || configuredInterfaceDirection != interfaceDirection
      else { return }
      // Only the font size is dp-typed: line spacing keeps the document scale, as remote-core
      // scales nothing else of the text by the density.
      font = NativeTextAttributes.font(
        for: command, scale: fontSizeScale, fontNames: fontNames, scalesForDynamicType: true,
        fontCompatibility: fontCompatibility)
      attributedText = NativeTextAttributes.string(
        for: command, font: font, scale: documentScale,
        layoutDirection: interfaceDirection)
      configuredTextScales = (document: documentScale, fontSize: fontSizeScale)
      configuredInterfaceDirection = interfaceDirection
      discardMeasurements()
    }

    private func configureParagraph(layoutDirection: NativeLayoutDirection) {
      let changed = !configuredParagraph || self.layoutDirection != layoutDirection
      self.layoutDirection = layoutDirection
      let style = command.textStyle
      numberOfLines = NativeTextPolicy.numberOfLines(
        overflow: style.overflow, maximum: style.maxLines)
      switch NativeTextPolicy.lineBreak(overflow: style.overflow) {
      // Android's StaticLayout wraps every line of a multi-line clip; `.byClipping` would put the
      // whole rest of the text on the last line UILabel draws.
      case .clip: lineBreakMode = numberOfLines == 1 ? .byClipping : .byWordWrapping
      case .wordWrap: lineBreakMode = .byWordWrapping
      case .tail: lineBreakMode = .byTruncatingTail
      case .head: lineBreakMode = .byTruncatingHead
      case .middle: lineBreakMode = .byTruncatingMiddle
      }
      clipsToBounds = style.overflow != NativeSwiftTextOverflow.visible
      semanticContentAttribute =
        layoutDirection == .rightToLeft ? .forceRightToLeft : .forceLeftToRight
      configuredParagraph = true
      if changed { invalidateTextLayout() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
      super.traitCollectionDidChange(previousTraitCollection)
      guard
        traitCollection.preferredContentSizeCategory
          != previousTraitCollection?.preferredContentSizeCategory
      else { return }
      invalidateTextLayout()
      setNeedsLayout()
    }

    private func invalidateTextLayout() {
      configuredTextScales = nil
      configuredInterfaceDirection = nil
      discardMeasurements()
    }

    /// Forgets every measurement and the stack they came from, for a new string or line limits.
    private func discardMeasurements() {
      measurementCache.removeAll()
      textLayout = nil
    }
  }

  /// One TextKit 1 stack for one attributed string, laid out at whatever width is asked.
  ///
  /// Built exactly as the label used to build one per measurement — the storage from the string,
  /// a layout manager, and a container without line-fragment padding capped at the label's line
  /// count and line-break mode — and then reused across widths: setting the container's size
  /// invalidates its layout, so each width is laid out afresh. A new string gets a new stack
  /// rather than an edit of this one, so text-storage editing never enters the measurement.
  @MainActor final class NativeTextKitLayout {
    private let storage: NSTextStorage
    private let manager: NSLayoutManager
    private let container: NSTextContainer

    init(text: NSAttributedString, maximumNumberOfLines: Int, lineBreakMode: NSLineBreakMode) {
      storage = NSTextStorage(attributedString: text)
      manager = NSLayoutManager()
      container = NSTextContainer(size: .zero)
      container.lineFragmentPadding = 0
      container.maximumNumberOfLines = maximumNumberOfLines
      container.lineBreakMode = lineBreakMode
      manager.addTextContainer(container)
      storage.addLayoutManager(manager)
    }

    /// The rectangle the text uses laid out within `width` and an unbounded height.
    func usedRect(width: CGFloat) -> CGRect {
      container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
      manager.ensureLayout(for: container)
      return manager.usedRect(for: container)
    }
  }
#endif
