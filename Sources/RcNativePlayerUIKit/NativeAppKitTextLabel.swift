#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import CoreText
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif
  #if canImport(RcPlayerAppleFonts)
    import RcPlayerAppleFonts
  #endif

  /// A text component's `NSTextField`: its font, colour and line settings from the text snapshot,
  /// its TextKit measurement, and a draw of only the prefix its box shows
  /// (`NativeVisibleTextPrefix`) while VoiceOver reads the whole text.
  final class NativeMacTextLabel: NSTextField {
    /// The component's whole text; `stringValue` may hold only its visible prefix.
    var wholeText = "" {
      didSet {
        guard wholeText != oldValue else { return }
        wholeUTF16 = NSString(string: wholeText)
        // Until a layout picks the prefix: setting a megabyte on the field took 60-115 ms.
        stringValue = ""
        shownLength = 0
        show(length: longTextLength)
        discardRuns()
      }
    }

    /// A long text's runs at the last width it showed every line at (`NativeTextRuns`).
    private var textRuns: NativeTextRuns?
    /// Draws `textRuns` while the field shows every line of a long text.
    private(set) var runsLayer: NativeTextRunsLayer?
    /// Called when a long text's size, estimated at first, becomes exact, so the owner lays out
    /// again.
    var onTextSizeSettled: (() -> Void)?

    /// `wholeText` in UTF-16 once: bridging a non-ASCII megabyte took 4 ms each time.
    private(set) var wholeUTF16: NSString = ""

    /// A label showing `text`; see `configure`.
    static func make(
      _ text: NativeSwiftTextSnapshot, fontNames: [Int: String], conformanceFontName: String?,
      textColor: NSColor
    ) -> NativeMacTextLabel {
      // Empty: a label made with the text sizes itself to fit all of it, a second a megabyte.
      let label = NativeMacTextLabel(labelWithString: "")
      label.drawsBackground = false
      label.isSelectable = false
      label.configure(
        text, fontNames: fontNames, conformanceFontName: conformanceFontName, textColor: textColor)
      return label
    }

    /// The UTF-16 length of `wholeText` the field shows.
    private var shownLength = 0

    /// The length a text must pass before a box may cut it (`NativeVisibleTextPrefix`).
    var longTextLength = NativeVisibleTextPrefix.longTextLength

    /// Draws the first `length` UTF-16 units of the whole text.
    func show(length: Int) {
      let shown = NativeVisibleTextPrefix.headLength(of: wholeUTF16, units: length)
      guard shown != shownLength else { return }
      shownLength = shown
      stringValue = shown < wholeUTF16.length ? wholeUTF16.substring(to: shown) : wholeText
    }

    override func accessibilityValue() -> String? { wholeText }

    /// The horizontal padding an `NSTextField` label's cell draws its text inside, on each side. A
    /// label asked to fit `core_text_simple`'s 228-point line answered 232.
    static let cellInset: CGFloat = 2

    /// The size `text` takes within `maxWidth` laid out by TextKit as UIKit measures it, not the
    /// field's fitting size, which adds its cell padding (a 228-point line answered 232).
    func measured(_ text: NativeSwiftTextSnapshot, maxWidth: CGFloat, maxHeight: CGFloat)
      -> CGSize
    {
      laidOut(text, maxWidth: maxWidth, maxHeight: maxHeight)?.size ?? .zero
    }

    /// `measured`'s size, and the UTF-16 length of the text it laid out for that box.
    private func laidOut(_ text: NativeSwiftTextSnapshot, maxWidth: CGFloat, maxHeight: CGFloat)
      -> (size: CGSize, prefixLength: Int, showsRuns: Bool)?
    {
      guard let font else { return nil }
      if let runs = runsShowingEveryLine(text, maxWidth: maxWidth, maxHeight: maxHeight) {
        return (
          // As wide as the box, as Kotlin's runs are: a narrower width would break lines anew.
          size: CGSize(width: maxWidth, height: runs.height.rounded(.up)),
          prefixLength: wholeUTF16.length, showsRuns: true
        )
      }
      let laidOut = Self.textLayoutSize(
        text, utf16: wholeUTF16, font: font, maxWidth: maxWidth, maxHeight: maxHeight,
        maximumLines: NativeTextPolicy.numberOfLines(
          overflow: text.overflow, maximum: text.maximumLines),
        longTextLength: longTextLength)
      return (
        size: CGSize(
          width: laidOut.size.width.rounded(.up), height: laidOut.size.height.rounded(.up)),
        prefixLength: laidOut.prefixLength, showsRuns: false
      )
    }

    /// The runs of a long text that a `maxWidth` x `maxHeight` box shows every line of, nil for
    /// a text the box may cut or that is short. A box of finite height shows every line when it
    /// holds the runs' height, as the box a scroll places the text in after measuring it
    /// unbounded does.
    private func runsShowingEveryLine(
      _ text: NativeSwiftTextSnapshot, maxWidth: CGFloat, maxHeight: CGFloat
    ) -> NativeTextRuns? {
      let maximumLines = NativeTextPolicy.numberOfLines(
        overflow: text.overflow, maximum: text.maximumLines)
      guard wholeUTF16.length > longTextLength, maximumLines == 0, maxWidth.isFinite,
        maxWidth > 0
      else { return nil }
      let runsAtWidth = textRuns?.width == maxWidth ? textRuns : nil
      let clipsHeight = text.overflow != NativeSwiftTextOverflow.visible
      let holdsTheRuns = runsAtWidth.map { maxHeight >= $0.height.rounded(.up) } ?? false
      guard !clipsHeight || !maxHeight.isFinite || holdsTheRuns else { return nil }
      if let runsAtWidth { return runsAtWidth }

      textRuns?.cancel()
      let runs = NativeTextRuns(text: runsText, width: maxWidth)
      runs.onRunsAdded = { [weak self, weak runs] band in
        guard let self, let runs, self.textRuns === runs else { return }
        self.runsLayer?.show(runs.runs, width: runs.width, changedBand: band)
      }
      runs.onComplete = { [weak self, weak runs] in
        guard let self, let runs, self.textRuns === runs else { return }
        self.onTextSizeSettled?()
      }
      textRuns = runs
      return runs
    }

    /// The whole text with the field's font, colour and alignment, as the runs draw it.
    var runsText: NSAttributedString {
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = alignment
      return NSAttributedString(
        string: wholeText,
        attributes: [
          .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
          .foregroundColor: textColor ?? NSColor.labelColor,
          .paragraphStyle: paragraph,
        ])
    }

    /// Draws every line of the long text through `runsLayer`, over the field's own empty text,
    /// within `content`, the field's frame less its cell's padding.
    private func showRuns(in content: CGRect) {
      guard let textRuns else { return }
      shownLength = 0
      if !stringValue.isEmpty { stringValue = "" }
      wantsLayer = true
      let runsLayer = self.runsLayer ?? NativeTextRunsLayer()
      if self.runsLayer == nil {
        self.runsLayer = runsLayer
        layer?.addSublayer(runsLayer)
      }
      runsLayer.contentsScale = window?.backingScaleFactor ?? layer?.contentsScale ?? 1
      runsLayer.frame = content
      runsLayer.show(textRuns.runs, width: textRuns.width)
    }

    private func hideRuns() {
      runsLayer?.removeFromSuperlayer()
      runsLayer = nil
    }

    /// Forgets the runs, for a new text, font, colour or alignment.
    private func discardRuns() {
      textRuns?.cancel()
      textRuns = nil
    }

    /// Frames the field in `content`, its component's content box, at the height `text` takes
    /// there, showing only the prefix of `text` that the box shows.
    func place(_ text: NativeSwiftTextSnapshot?, in content: CGRect) {
      let measured = text.flatMap {
        laidOut($0, maxWidth: content.width, maxHeight: content.height)
      }
      if measured?.showsRuns != true { hideRuns() }
      if let measured, !measured.showsRuns {
        show(
          length: NativeVisibleTextPrefix.drawnLength(
            of: wholeUTF16, laidOutLength: measured.prefixLength))
      }
      // The cell draws its text inset by its padding, so the field is that much wider either side
      // and the glyphs start where the measured box does.
      frame = NSRect(
        x: content.minX - Self.cellInset, y: content.minY,
        width: content.width + Self.cellInset * 2,
        height: min(measured?.size.height ?? intrinsicContentSize.height, content.height))
      if measured?.showsRuns == true {
        showRuns(
          in: CGRect(x: Self.cellInset, y: 0, width: content.width, height: frame.height))
      }
    }

    /// The block TextKit lays `utf16`, the value of `text`, out in at `font`, within `maxWidth` and
    /// at most `maximumLines` lines (0 for no cap), and the UTF-16 length of it laid out: a long
    /// text only up to what a `maxWidth` x `maxHeight` box shows (`NativeVisibleTextPrefix`).
    static func textLayoutSize(
      _ text: NativeSwiftTextSnapshot, utf16: NSString, font: NSFont, maxWidth: CGFloat,
      maxHeight: CGFloat, maximumLines: Int, longTextLength: Int
    ) -> (size: CGSize, prefixLength: Int) {
      guard maxWidth > 0 else { return (size: .zero, prefixLength: 0) }
      let whole = NSAttributedString(string: utf16 as String, attributes: [.font: font])
      let container = NSTextContainer(
        size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
      container.lineFragmentPadding = 0
      container.maximumNumberOfLines = maximumLines
      container.lineBreakMode = lineBreakMode(overflow: text.overflow, maximumLines: 1)
      if maximumLines != 1, NativeTextPolicy.lineBreak(overflow: text.overflow) == .clip {
        container.lineBreakMode = .byWordWrapping
      }
      let clipsHeight = text.overflow != NativeSwiftTextOverflow.visible
      let prefixLength = NativeVisibleTextPrefix.length(
        of: whole, width: maxWidth, height: clipsHeight ? maxHeight : .infinity,
        maximumLines: maximumLines, lineBreakMode: container.lineBreakMode,
        longTextLength: longTextLength)
      let storage = NSTextStorage(
        attributedString: prefixLength < whole.length
          ? whole.attributedSubstring(from: NSRange(location: 0, length: prefixLength)) : whole)
      let manager = NSLayoutManager()
      manager.addTextContainer(container)
      storage.addLayoutManager(manager)
      manager.ensureLayout(for: container)
      let used = manager.usedRect(for: container)
      return (
        size: CGSize(width: min(used.width, maxWidth), height: used.height),
        prefixLength: prefixLength
      )
    }

    /// Everything a label takes from its text snapshot, for a new label and an updated one alike.
    /// Each property is written only when it differs, so an unchanged label is not redisplayed.
    func configure(
      _ text: NativeSwiftTextSnapshot, fontNames: [Int: String], conformanceFontName: String?,
      textColor: NSColor
    ) {
      wholeText = text.value
      // A dp-typed size (`sizeIsDensityTyped`) needs no scaling here: AppKit points are this
      // player's dp, so dp-typed values resolve at density 1, as its padding does.
      let size = max(CGFloat(text.size), 1)
      let weight = NSFont.Weight(rawValue: min(max(CGFloat(text.weight - 400) / 500, -1), 1))
      var font = NSFont.systemFont(ofSize: size, weight: weight)
      if let name = conformanceFontName ?? fontNames[text.familyID],
        let downloaded = NSFont(name: name, size: size)
      {
        font = downloaded
      }
      if text.style == NativeSwiftFontStyle.italic,
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) as NSFont?
      {
        font = italic
      }
      // Last, so a `wght` the document sets overrides the run's weight on a variable face.
      if !text.fontSettings.isEmpty {
        let applied = RemoteComposeFontSettings.descriptor(
          font.fontDescriptor as CTFontDescriptor,
          applyingAxes: NativeSwiftFontSettings.axes(text.fontSettings).map {
            (tag: $0.tag, value: CGFloat($0.value))
          },
          features: NativeSwiftFontSettings.features(text.fontSettings).map {
            (tag: $0.tag, value: $0.value)
          })
        font = NSFont(descriptor: applied as NSFontDescriptor, size: size) ?? font
      }
      if self.font != font {
        self.font = font
        discardRuns()
      }
      if self.textColor != textColor {
        self.textColor = textColor
        discardRuns()
      }
      // The same line count the component is measured with (`measured`), so the field paints
      // every line it was given room for: a multi-line clip or visible layout is not capped.
      let maximumLines = NativeTextPolicy.numberOfLines(
        overflow: text.overflow, maximum: text.maximumLines)
      if maximumNumberOfLines != maximumLines { maximumNumberOfLines = maximumLines }
      let lineBreakMode = Self.lineBreakMode(
        overflow: text.overflow, maximumLines: text.maximumLines)
      if self.lineBreakMode != lineBreakMode { self.lineBreakMode = lineBreakMode }
      // A truncating mode makes the field one line; several lines with an ellipsis wrap instead and
      // truncate only the last one they show.
      let truncatesLast =
        text.maximumLines > 1 && NativeTextPolicy.lineBreak(overflow: text.overflow) != .clip
        && NativeTextPolicy.lineBreak(overflow: text.overflow) != .wordWrap
      if cell?.truncatesLastVisibleLine != truncatesLast {
        cell?.truncatesLastVisibleLine = truncatesLast
      }
      let alignment = Self.alignment(text.alignment, direction: userInterfaceLayoutDirection)
      if self.alignment != alignment {
        self.alignment = alignment
        discardRuns()
      }
    }

    /// The shared `NativeTextPolicy` alignment, so AppKit and UIKit resolve start/end, RTL and the
    /// explicit values identically.
    private static func alignment(
      _ value: NativeSwiftTextAlignment, direction: NSUserInterfaceLayoutDirection
    ) -> NSTextAlignment {
      switch NativeTextPolicy.alignment(
        value: value, justified: false,
        direction: direction == .rightToLeft ? .rightToLeft : .leftToRight
      ) {
      case .left: return .left
      case .right: return .right
      case .center: return .center
      case .justified: return .justified
      }
    }

    /// The shared `NativeTextPolicy` line break. An `NSTextField` only wraps under a wrapping mode,
    /// so a multi-line clipped label wraps and is clipped by its frame rather than being cut to one
    /// line by `.byClipping`.
    static func lineBreakMode(overflow: Int, maximumLines: Int) -> NSLineBreakMode {
      switch NativeTextPolicy.lineBreak(overflow: overflow) {
      case .clip: return maximumLines > 1 ? .byWordWrapping : .byClipping
      case .wordWrap: return .byWordWrapping
      case .tail: return maximumLines > 1 ? .byWordWrapping : .byTruncatingTail
      case .head: return maximumLines > 1 ? .byWordWrapping : .byTruncatingHead
      case .middle: return maximumLines > 1 ? .byWordWrapping : .byTruncatingMiddle
      }
    }
  }
#endif
