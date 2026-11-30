#if canImport(UIKit)
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif
  #if canImport(RcPlayerAppleFonts)
    import RcPlayerAppleFonts
  #endif
  import UIKit

  /// A Remote Compose text primitive as a UIKit label. `apply(documentScale:layoutDensityScale:)`
  /// builds what it draws, and `preferredSize` only reads that, so measuring never changes it.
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
    /// The measurement per box, dropped whenever the string or its line limits change; a label
    /// measured in many boxes starts over rather than grows.
    private var measurementCache: [MeasuredBox: TextMeasurement] = [:]
    private static let measurementCacheLimit = 16
    /// The TextKit stack the current text's shown prefix is measured with, and that prefix's
    /// UTF-16 length, reused for every box that shows the same prefix until the text changes.
    private var textLayout: (prefixLength: Int, layout: NativeTextKitLayout)?
    /// The whole attributed string; the label's `attributedText` may hold only its visible prefix.
    private(set) var wholeText: NSAttributedString?
    /// The UTF-16 length of `wholeText` the label shows, nil until a layout chose it.
    private var shownLength: Int?
    /// The length a text must pass before a box may cut it (`NativeVisibleTextPrefix`).
    var longTextLength = NativeVisibleTextPrefix.longTextLength {
      didSet { discardMeasurements() }
    }
    /// A long text's runs at the last width it showed every line at (`NativeTextRuns`).
    private var textRuns: NativeTextRuns?
    /// Draws `textRuns` while the label shows every line of a long text.
    private(set) var runsLayer: NativeTextRunsLayer?
    /// Called when a long text's size, estimated at first, becomes exact, so the owner lays out
    /// again.
    var onTextSizeSettled: (() -> Void)?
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
      showUnlaidText()
      textColor = command.color.withAlphaComponent(command.alpha)
      backgroundColor = .clear
      configureParagraph(layoutDirection: .leftToRight)
      adjustsFontForContentSizeCategory = true
      isAccessibilityElement = true
      accessibilityIdentifier = "rc-native-text-\(componentID)-\(commandIndex)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError(NativeViewDecoding.unsupportedMessage)
    }

    func update(command: NativeDrawCommand, fontNames: [Int: String]) {
      let fontID = command.textStyle.fontFamilyID
      if self.command == command, self.fontNames[fontID] == fontNames[fontID] {
        self.fontNames = fontNames
        return
      }
      self.command = command
      self.fontNames = fontNames
      showUnlaidText()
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

    /// The size the label's configured text takes in a `maximumWidth` x `maximumHeight` box, laid
    /// out by TextKit 1 only up to the prefix the box shows (`NativeVisibleTextPrefix`).
    ///
    /// Changes nothing the label draws (see `apply(documentScale:layoutDensityScale:)`); fills its
    /// cache, and for a long text whose every line shows starts laying out its runs.
    func preferredSize(maximumWidth: CGFloat, maximumHeight: CGFloat = .infinity) -> CGSize {
      measurement(in: MeasuredBox(width: maximumWidth, height: maximumHeight))?.size ?? .zero
    }

    /// The label's text measured in `box`, nil for no text or no width.
    private func measurement(in box: MeasuredBox) -> TextMeasurement? {
      guard let wholeText, box.width > 0 else { return nil }
      if let cached = measurementCache[box] { return cached }
      let result: TextMeasurement
      if let runs = runsShowingEveryLine(in: box) {
        result = TextMeasurement(
          // As wide as the box, as Kotlin's runs are: a narrower width would break lines anew.
          size: CGSize(width: box.width, height: ceil(runs.height)),
          prefixLength: wholeText.length, showsRuns: true)
      } else {
        let prefixLength = visibleLength(in: box)
        let measured = prefixLayout(length: prefixLength).usedRect(width: box.width)
        result = TextMeasurement(
          size: CGSize(
            width: min(ceil(measured.width), box.width), height: ceil(measured.height)),
          prefixLength: prefixLength, showsRuns: false)
      }
      if measurementCache.count >= Self.measurementCacheLimit {
        measurementCache.removeAll(keepingCapacity: true)
      }
      measurementCache[box] = result
      return result
    }

    /// The size a box gives the text, and the UTF-16 length of the text laid out for it.
    private struct TextMeasurement {
      var size: CGSize
      var prefixLength: Int
      /// Whether the box shows every line of a long text, drawn by `textRuns`.
      var showsRuns: Bool
    }

    /// The runs of a long text that `box` shows every line of, nil for a text the box may cut or
    /// that is short. A box of finite height shows every line when it holds the runs' height,
    /// as the box a scroll places the text in after measuring it unbounded does.
    private func runsShowingEveryLine(in box: MeasuredBox) -> NativeTextRuns? {
      guard let wholeText, wholeText.length > longTextLength, numberOfLines == 0,
        box.width.isFinite
      else { return nil }
      let runsAtWidth = textRuns?.width == box.width ? textRuns : nil
      let clipsHeight = command.textStyle.overflow != NativeSwiftTextOverflow.visible
      let holdsTheRuns = runsAtWidth.map { box.height >= ceil($0.height) } ?? false
      guard !clipsHeight || !box.height.isFinite || holdsTheRuns else { return nil }
      if let runsAtWidth { return runsAtWidth }

      textRuns?.cancel()
      // Measurements that showed the old runs would place them at the wrong width.
      measurementCache.removeAll(keepingCapacity: true)
      let runs = NativeTextRuns(text: wholeText, width: box.width)
      runs.onRunsAdded = { [weak self, weak runs] band in
        guard let self, let runs, self.textRuns === runs else { return }
        self.runsLayer?.show(runs.runs, width: runs.width, changedBand: band)
      }
      runs.onComplete = { [weak self, weak runs] in
        guard let self, let runs, self.textRuns === runs else { return }
        self.measurementCache.removeAll(keepingCapacity: true)
        self.onTextSizeSettled?()
      }
      textRuns = runs
      return runs
    }

    /// Draws every line of the long text through `runsLayer`, over the label's own empty text.
    private func showRuns() {
      guard let textRuns else { return }
      if shownLength != 0 {
        shownLength = 0
        let labelLineBreak = lineBreakMode
        attributedText = nil
        lineBreakMode = labelLineBreak
        accessibilityLabel = command.text
      }
      let runsLayer = self.runsLayer ?? NativeTextRunsLayer()
      if self.runsLayer == nil {
        self.runsLayer = runsLayer
        layer.addSublayer(runsLayer)
      }
      runsLayer.contentsScale = max(traitCollection.displayScale, 1)
      runsLayer.frame = bounds
      runsLayer.show(textRuns.runs, width: textRuns.width)
    }

    private func hideRuns() {
      runsLayer?.removeFromSuperlayer()
      runsLayer = nil
    }

    /// A label's measuring box, the key of its measurements.
    private struct MeasuredBox: Hashable {
      var width: CGFloat
      var height: CGFloat
    }

    /// The UTF-16 length of the whole text that a label in `box` shows.
    private func visibleLength(in box: MeasuredBox) -> Int {
      guard let wholeText else { return 0 }
      let clipsHeight = command.textStyle.overflow != NativeSwiftTextOverflow.visible
      return NativeVisibleTextPrefix.length(
        of: wholeText, width: box.width, height: clipsHeight ? box.height : .infinity,
        maximumLines: numberOfLines, lineBreakMode: lineBreakMode,
        longTextLength: longTextLength)
    }

    /// The TextKit stack for the whole text's first `length` UTF-16 units.
    private func prefixLayout(length: Int) -> NativeTextKitLayout {
      if let textLayout, textLayout.prefixLength == length { return textLayout.layout }
      let layout = NativeTextKitLayout(
        text: prefix(length: length), maximumNumberOfLines: numberOfLines,
        lineBreakMode: lineBreakMode)
      textLayout = (prefixLength: length, layout: layout)
      return layout
    }

    private func prefix(length: Int) -> NSAttributedString {
      guard let wholeText, length < wholeText.length else { return wholeText ?? .init() }
      return wholeText.attributedSubstring(from: NSRange(location: 0, length: length))
    }

    /// Shows the head of the command's text that any box could need, until `apply` builds the
    /// attributed text: setting a megabyte on the label is itself slow.
    private func showUnlaidText() {
      let whole = (command.text ?? "") as NSString
      let head = NativeVisibleTextPrefix.headLength(of: whole, units: longTextLength)
      text = head < whole.length ? whole.substring(to: head) : command.text
      accessibilityLabel = head < whole.length ? command.text : nil
    }

    /// Draws the first `length` UTF-16 units of the whole text, which VoiceOver still reads whole.
    private func show(length: Int) {
      guard length != shownLength, let wholeText else { return }
      shownLength = length
      attributedText = prefix(length: length)
      accessibilityLabel = length < wholeText.length ? command.text : nil
    }

    func layoutInComponent(
      bounds: CGRect, documentScale: CGFloat, layoutDensityScale: CGFloat,
      layoutDirection: NativeLayoutDirection
    ) {
      configureParagraph(layoutDirection: layoutDirection)
      apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
      let measured = measurement(in: MeasuredBox(width: bounds.width, height: bounds.height))
      if measured?.showsRuns != true { hideRuns() }
      if let measured, !measured.showsRuns, let wholeText {
        // A new attributed text takes its paragraph's line-break mode; the label draws with its own.
        let labelLineBreak = lineBreakMode
        show(
          length: NativeVisibleTextPrefix.drawnLength(
            of: wholeText.string as NSString, laidOutLength: measured.prefixLength))
        lineBreakMode = labelLineBreak
      }
      frame = CGRect(
        origin: .zero,
        size: CGSize(
          width: bounds.width, height: min(measured?.size.height ?? 0, bounds.height)))
      if measured?.showsRuns == true { showRuns() }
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
      let whole = NativeTextAttributes.string(
        for: command, font: font, scale: documentScale,
        layoutDirection: interfaceDirection)
      wholeText = whole
      shownLength = nil
      show(
        length: NativeVisibleTextPrefix.headLength(
          of: whole.string as NSString, units: longTextLength))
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
      // UILabel draws a clipped last line with the whole rest of the text on it; wrapped, it shows
      // what AppKit, Compose and Android show, and no longer depends on the text's end.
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
      measurementCache.removeAll(keepingCapacity: true)
      textLayout = nil
      textRuns?.cancel()
      textRuns = nil
    }
  }

  /// One TextKit 1 stack for one attributed string, reused across widths: setting the container's
  /// size lays it out afresh, and a new string gets a new stack rather than an edit.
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
