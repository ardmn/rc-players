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
    private var measurementCache: [CGFloat: Measurement] = [:]
    /// The size of the whole text, or of its start alone: the whole is at least that high.
    private struct Measurement {
      let size: CGSize
      let isWhole: Bool
    }
    static let measurementCacheLimit = 16
    /// The TextKit stack the current text is measured with, built at the first measurement after
    /// the text changes and reused for every width until it changes again.
    private(set) var textLayout: NativeTextKitLayout?
    /// The document scale and font-size scale the font and attributed string were built at.
    private var configuredTextScales: (document: CGFloat, fontSize: CGFloat)?
    private var configuredInterfaceDirection: UIUserInterfaceLayoutDirection?
    private var configuredParagraph = false
    /// The text as built, which is measured: the label writes its own line break mode into
    /// `attributedText`, and TextKit gives a paragraph that ends in dots a single line.
    private var builtText: NSAttributedString?
    /// The start of a text much longer than its room, laid out in place of the whole text.
    private(set) var startLayout: NativeTextKitLayout?
    /// A placed label holds the layout of its whole text until the text or its letters change.
    private var isPlaced = false

    init(
      componentID: Int, commandIndex: Int, command: NativeDrawCommand,
      fontNames: [Int: String]
    ) {
      self.command = command
      self.fontNames = fontNames
      super.init(frame: .zero)
      text = command.text
      textColor = command.color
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
      if self.command.alpha != command.alpha {
        // Another alpha alone draws the text again and leaves it laid out.
        self.command.alpha = command.alpha
        setNeedsDisplay()
      }
      if self.command == command, self.fontNames[fontID] == fontNames[fontID] {
        self.fontNames = fontNames
        return
      }
      self.command = command
      self.fontNames = fontNames
      text = command.text
      textColor = command.color
      invalidateTextLayout()
      configureParagraph(layoutDirection: layoutDirection)
      configureFont()
      setNeedsLayout()
    }

    /// Each glyph at the alpha of the text's colour, as AndroidX's paint draws it.
    override func drawText(in rect: CGRect) {
      if command.alpha < 1 {
        UIGraphicsGetCurrentContext()?.setAlpha(command.alpha)
      }
      super.drawText(in: rect)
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
      guard let builtText, maximumWidth > 0 else { return .zero }
      if let cached = measurementCache[maximumWidth], cached.isWhole { return cached.size }
      let measured = textLayout(of: builtText).usedRect(width: maximumWidth)
      let size = CGSize(
        width: min(ceil(measured.width), maximumWidth),
        height: ceil(measured.height))
      remember(Measurement(size: size, isWhole: true), at: maximumWidth)
      return size
    }

    private func remember(_ measurement: Measurement, at width: CGFloat) {
      if measurementCache[width] == nil, measurementCache.count >= Self.measurementCacheLimit {
        measurementCache.removeAll(keepingCapacity: true)
      }
      measurementCache[width] = measurement
    }

    private func textLayout(of text: NSAttributedString) -> NativeTextKitLayout {
      if let textLayout { return textLayout }
      let layout = NativeTextKitLayout(
        text: text, maximumNumberOfLines: numberOfLines, lineBreakMode: lineBreakMode)
      textLayout = layout
      startLayout = nil
      return layout
    }

    /// The height of the text in `room`. Of a changed text of several lines with dots, much longer
    /// than the room, only the start is laid out, once at each width; a room that outgrows it gets
    /// the whole text.
    private func height(in room: CGSize) -> CGFloat {
      if measurementCache[room.width] == nil, let start = startLayout(fillingMoreThan: room) {
        let size = start.usedRect(width: room.width).size
        remember(Measurement(size: size, isWhole: false), at: room.width)
      }
      if let known = measurementCache[room.width], known.size.height >= room.height {
        return room.height
      }
      return min(preferredSize(maximumWidth: room.width).height, room.height)
    }

    /// The start of the text, likely to fill more than `room`; nil if the text is not long enough
    /// or begins with one letter of that many marks.
    private func startLayout(fillingMoreThan room: CGSize) -> NativeTextKitLayout? {
      guard isPlaced, numberOfLines != 1, isCutWithDots, textLayout == nil, let builtText,
        let letterCount = letterCount(fillingMoreThan: room)
      else { return nil }
      let end = (builtText.string as NSString)
        .rangeOfComposedCharacterSequence(at: letterCount).location
      guard end > 0 else { return nil }
      if let startLayout, startLayout.letterCount >= end { return startLayout }

      let layout = NativeTextKitLayout(
        text: builtText.attributedSubstring(from: NSRange(location: 0, length: end)),
        maximumNumberOfLines: numberOfLines, lineBreakMode: .byWordWrapping)
      startLayout = layout
      return layout
    }

    private var isCutWithDots: Bool {
      switch lineBreakMode {
      case .byTruncatingHead, .byTruncatingMiddle, .byTruncatingTail: true
      default: false
      }
    }

    /// How many letters are likely to fill `room` and two lines more; nil for a text that is not at
    /// least twice as long.
    private func letterCount(fillingMoreThan room: CGSize) -> Int? {
      guard let builtText, room.width > 0, font.lineHeight > 0 else { return nil }
      // As few lines as the limit allows don't fill the room, however long the text is.
      let limitHeight = CGFloat(numberOfLines) * font.lineHeight
      guard numberOfLines == 0 || limitHeight >= room.height else { return nil }

      let narrowLetterWidth = 0.3 * font.pointSize
      let lineCount = (room.height / font.lineHeight).rounded(.up) + 2
      let letterCount = lineCount * (room.width / narrowLetterWidth).rounded(.up)
      return 2 * letterCount < CGFloat(builtText.length) ? Int(letterCount) : nil
    }

    func layoutInComponent(
      bounds: CGRect, documentScale: CGFloat, layoutDensityScale: CGFloat,
      layoutDirection: NativeLayoutDirection
    ) {
      configureParagraph(layoutDirection: layoutDirection)
      apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
      frame = CGRect(
        origin: .zero, size: CGSize(width: bounds.width, height: height(in: bounds.size)))
      if textLayout != nil { isPlaced = true }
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
      builtText = NativeTextAttributes.string(
        for: command, font: font, scale: documentScale,
        layoutDirection: interfaceDirection)
      attributedText = builtText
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
      guard traitCollection.preferredContentSizeCategory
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
      measurementCache.removeAll(keepingCapacity: true)
      textLayout = nil
      startLayout = nil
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
    let manager: NSLayoutManager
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

    var letterCount: Int { storage.length }

    /// The rectangle the text uses laid out within `width` and an unbounded height.
    func usedRect(width: CGFloat) -> CGRect {
      container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
      manager.ensureLayout(for: container)
      return manager.usedRect(for: container)
    }
  }
#endif
