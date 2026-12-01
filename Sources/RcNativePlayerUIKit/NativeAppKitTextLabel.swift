#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import CoreText
import Darwin
import QuartzCore
#if canImport(RcNativePlayerCore)
  @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore
#endif
#if canImport(RcPlayerAppleFonts)
  import RcPlayerAppleFonts
#endif

extension NativeMacComponentView {
  /// The text's own one-line advance, rounded up to a whole point as the reference's measured
  /// placeable is. Read from the attributed string rather than the field, whose cell adds padding
  /// the overflow distance must not count.
  static func unboundedWidth(of label: NSTextField) -> CGFloat {
    label.attributedStringValue.size().width.rounded(.up)
  }

  /// The horizontal padding an `NSTextField` label's cell draws its text inside, on each side. A
  /// label asked to fit `core_text_simple`'s 228-point line answered 232.
  static let labelInset: CGFloat = 2

  /// The height of one line of the label's font, as TextKit sets it.
  static func lineHeight(of label: NSTextField) -> CGFloat {
    guard let font = label.font else { return label.intrinsicContentSize.height }
    return NSLayoutManager().defaultLineHeight(for: font).rounded(.up)
  }

  /// The size a `CoreText` component's text takes within `maxWidth`, laid out by TextKit as the
  /// UIKit renderer measures it: no line-fragment padding, the policy's line count, and a
  /// truncating last line under an ellipsis. The field's own fitting size is not used — it adds
  /// its cell padding (`core_text_simple`'s 228-point line answered 232) — and a truncating
  /// line-break mode there makes it one line, where TextKit truncates only the last it keeps.
  /// Line breaking is TextKit's own: where it wraps differently from Android, that is an accepted
  /// difference, not something this host imitates.
  static func measuredText(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, maxWidth: CGFloat
  ) -> CGSize {
    guard let font = label.font else { return .zero }
    let size = textLayoutSize(
      text, font: font, maxWidth: maxWidth,
      maximumLines: NativeTextPolicy.numberOfLines(
        overflow: text.overflow, maximum: text.maximumLines))
    return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
  }

  /// The block TextKit lays `text` out in at `font`, within `maxWidth` and at most `maximumLines`
  /// lines (0 for no cap).
  static func textLayoutSize(
    _ text: NativeSwiftTextSnapshot, font: NSFont, maxWidth: CGFloat, maximumLines: Int
  ) -> CGSize {
    guard maxWidth > 0 else { return .zero }
    let storage = NSTextStorage(string: text.value, attributes: [.font: font])
    let manager = NSLayoutManager()
    let container = NSTextContainer(
      size: CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.maximumNumberOfLines = maximumLines
    container.lineBreakMode = lineBreakMode(overflow: text.overflow, maximumLines: 1)
    if maximumLines != 1, NativeTextPolicy.lineBreak(overflow: text.overflow) == .clip {
      container.lineBreakMode = .byWordWrapping
    }
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let used = manager.usedRect(for: container)
    return CGSize(width: min(used.width, maxWidth), height: used.height)
  }

  /// `font` at another point size, the rest of its description kept.
  static func resized(_ font: NSFont, to size: CGFloat) -> NSFont {
    NSFont(descriptor: font.fontDescriptor, size: size) ?? font
  }

  /// `CoreText` autosize within `available`: the font size `NativeSwiftTextAutosize.fontSize`
  /// chooses, testing each candidate with TextKit's own layout, and the block it takes.
  ///
  /// The candidate block is the declared `maxLines` of text, whatever the overflow, as the
  /// reference measures it; it fits when it is strictly shorter than the space. The size is not
  /// rounded: a half-point font lays out a half-point block, as `core_text_autosize_height_driven`
  /// records (23.5 in a 24-point box).
  static func autosizedText(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, autosize: NativeSwiftTextAutosize,
    available: CGSize
  ) -> MacAutosizedText? {
    guard let font = label.font else { return nil }
    let lineCap = text.maximumLines == Int.max ? 0 : text.maximumLines
    func block(_ size: Float) -> CGSize {
      textLayoutSize(
        text, font: resized(font, to: CGFloat(size)), maxWidth: available.width,
        maximumLines: lineCap)
    }
    let fontSize = autosize.fontSize { block($0).height < available.height }
    return MacAutosizedText(fontSize: CGFloat(fontSize), size: block(fontSize))
  }

  static func makeLabel(
    _ text: NativeSwiftTextSnapshot, fontNames: [Int: String], conformanceFontName: String?
  ) -> NSTextField {
    let label = NSTextField(labelWithString: text.value)
    label.drawsBackground = false
    label.isSelectable = false
    configure(label, text: text, fontNames: fontNames, conformanceFontName: conformanceFontName)
    return label
  }

  /// Everything a label takes from its text snapshot, for a new label and an updated one alike.
  /// Each property is written only when it differs, so an unchanged label is not redisplayed.
  static func configure(
    _ label: NSTextField, text: NativeSwiftTextSnapshot, fontNames: [Int: String],
    conformanceFontName: String?
  ) {
    if !NativeRedrawEquality.same(label.stringValue, text.value) {
      label.stringValue = text.value
    }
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
    if label.font != font { label.font = font }
    let textColor = color(Int32(bitPattern: text.colorARGB))
    if label.textColor != textColor { label.textColor = textColor }
    // The same line count the component is measured with (`measuredText`), so the field paints
    // every line it was given room for: a multi-line clip or visible layout is not capped.
    let maximumLines = NativeTextPolicy.numberOfLines(
      overflow: text.overflow, maximum: text.maximumLines)
    if label.maximumNumberOfLines != maximumLines {
      label.maximumNumberOfLines = maximumLines
    }
    let lineBreakMode = Self.lineBreakMode(
      overflow: text.overflow, maximumLines: text.maximumLines)
    if label.lineBreakMode != lineBreakMode { label.lineBreakMode = lineBreakMode }
    // A truncating mode makes the field one line; several lines with an ellipsis wrap instead and
    // truncate only the last one they show.
    let truncatesLast =
      text.maximumLines > 1 && NativeTextPolicy.lineBreak(overflow: text.overflow) != .clip
      && NativeTextPolicy.lineBreak(overflow: text.overflow) != .wordWrap
    if label.cell?.truncatesLastVisibleLine != truncatesLast {
      label.cell?.truncatesLastVisibleLine = truncatesLast
    }
    let alignment = Self.alignment(
      text.alignment, direction: label.userInterfaceLayoutDirection)
    if label.alignment != alignment { label.alignment = alignment }
  }

  /// The shared `NativeTextPolicy` alignment, so AppKit and UIKit resolve start/end, RTL and the
  /// explicit values identically.
  static func alignment(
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
