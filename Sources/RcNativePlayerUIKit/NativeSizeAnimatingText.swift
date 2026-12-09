import CoreGraphics
import Foundation
import QuartzCore

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

#if canImport(RcNativePlayerCore)
  @_spi(LayoutAnimation) import RcNativePlayerCore
#endif

/// How a text paints while its box animates: wrapped lines keep their laid-out size, a one-line
/// run is drawn whole, and the block is aligned in and clipped to the animated box
/// (TextLayout.java:339-378, CoreText.java:533-572).
struct NativeSizeAnimatingText {
  /// The content box as laid out; wrapped lines break at its width.
  let laidOutContent: CGRect
  /// The text's content box this frame.
  let shownContent: CGRect
  /// The constraint that chose one run or lines before placement and animation.
  var measurementWidth: CGFloat? = nil

  /// Above the bounds state's `Float` rounding error and far below a pixel, so a box that only moves
  /// does not count as resizing.
  static let sizeTolerance: CGFloat = 1.0 / 256

  /// How `text` paints this frame; a settled text paints as laid out.
  ///
  /// - Parameters:
  ///   - ascent: The font's ascent in points, as a positive distance.
  ///   - pointsPerDocumentUnit: Points per document unit, AndroidX's canvas unit.
  ///   - oneLineWidth: Measures `text` on one line; called only while the box resizes.
  func paint(
    style: NativeSizeAnimatingTextStyle, ascent: CGFloat, pointsPerDocumentUnit: CGFloat,
    hasLineBreaks: () -> Bool, oneLineWidth: () -> CGFloat
  ) -> NativeSizeAnimatingTextPaint {
    guard isResizing else { return NativeSizeAnimatingTextPaint(settledIn: laidOutContent) }

    let run = NativeTextRun(
      maximumLines: style.maximumLines, ascent: ascent,
      pointsPerDocumentUnit: pointsPerDocumentUnit,
      forcesLineLayout: style.forcesLineLayout, scansForLineBreaks: style.scansForLineBreaks)
    let oneRunWidth = run.oneRunWidth(
      laidOutIn: measurementWidth ?? laidOutContent.width, hasLineBreaks: hasLineBreaks,
      oneLineWidth: oneLineWidth)
    // A run's label is exactly the run wide, placed by the alignment value alone as AndroidX
    // places the run (TextLayout.java:339-353).
    let lineWidth = oneRunWidth ?? laidOutContent.width
    let clips = style.clips(oneRunWidth: oneRunWidth, shownWidth: shownContent.width)
    return NativeSizeAnimatingTextPaint(
      lineWidth: lineWidth, oneRunWidth: oneRunWidth,
      alignmentShift: style.alignment.shareOfExtraWidth * (shownContent.width - lineWidth),
      clip: clips ? shownContent : nil,
      labelHeightLimit: oneRunWidth == nil && style.clipsByOverflow
        ? max(laidOutContent.height, shownContent.height) : nil)
  }

  private var isResizing: Bool {
    abs(shownContent.width - laidOutContent.width) > Self.sizeTolerance
      || abs(shownContent.height - laidOutContent.height) > Self.sizeTolerance
  }
}

/// Where and how wide a size-animating text's label draws this frame, and what it clips to.
struct NativeSizeAnimatingTextPaint: Equatable {
  /// The width the label lays its lines out in.
  let lineWidth: CGFloat
  /// The measured advance when AndroidX paints the text as one run.
  let oneRunWidth: CGFloat?
  var isOneRun: Bool { oneRunWidth != nil }
  /// How far right of the laid-out content box the label moves to sit aligned in the shown one.
  let alignmentShift: CGFloat
  /// The shown content box the text clips to, or nil when it does not clip.
  let clip: CGRect?
  /// The most height the label takes; nil keeps its natural height (one run, or `VISIBLE` lines,
  /// which AndroidX TextLayout.java:355-366 does not clip). Otherwise `clip` cuts the shown height.
  let labelHeightLimit: CGFloat?

  /// The width to measure the label's height at: unbounded for one run, so its one-line
  /// measurement is reused every frame.
  var measuringWidth: CGFloat { isOneRun ? .greatestFiniteMagnitude : lineWidth }

  /// The label's height for text `measured` tall at `measuringWidth`.
  func labelHeight(measured: CGFloat) -> CGFloat {
    labelHeightLimit.map { min(measured, $0) } ?? measured
  }
}

extension NativeSizeAnimatingTextPaint {
  /// `laidOutContent`'s label, unmoved and unclipped.
  init(settledIn laidOutContent: CGRect) {
    self.init(
      lineWidth: laidOutContent.width, oneRunWidth: nil, alignmentShift: 0, clip: nil,
      labelHeightLimit: laidOutContent.height)
  }
}

/// The parts of a text's style that decide how it paints while its box animates.
struct NativeSizeAnimatingTextStyle {
  let alignment: NativeSwiftTextAlignment
  /// A `NativeSwiftTextOverflow` value.
  let overflow: Int
  /// The most lines the document lets the text take.
  var maximumLines: Int
  /// Whether the text is a `CoreText`, which clips a one run by its overflow as well
  /// (CoreText.java:563).
  let isCoreText: Bool
  /// Whether the text has a property `CoreText` always lays out as lines, such as autosize or
  /// letter spacing (CoreText.java:728-810).
  let hasLineLayoutProperty: Bool

  /// Whether AndroidX lays the text out as lines at any width; an ellipsis forces it only in
  /// `CoreText` (CoreText.java:794-798; TextLayout.java:511-517 leaves it as a TODO).
  fileprivate var forcesLineLayout: Bool {
    hasLineLayoutProperty || (isCoreText && ellipsizes)
  }

  /// Whether a line or tab break lays the text out as lines; a one-line ellipsized `TextLayout`
  /// skips that scan (TextLayout.java:511-527).
  fileprivate var scansForLineBreaks: Bool { !(maximumLines == 1 && ellipsizes) }

  private var ellipsizes: Bool {
    [
      NativeSwiftTextOverflow.ellipsis, NativeSwiftTextOverflow.startEllipsis,
      NativeSwiftTextOverflow.middleEllipsis,
    ].contains(overflow)
  }

  /// Whether the overflow clips: every value but `VISIBLE` (TextLayout.java:357,
  /// CoreText.java:563).
  fileprivate var clipsByOverflow: Bool { overflow != NativeSwiftTextOverflow.visible }

  /// Whether the text clips to its shown box while it resizes: lines by their overflow, a one run
  /// when wider than the box, or by its overflow in `CoreText` (TextLayout.java:355-378,
  /// CoreText.java:549-572).
  fileprivate func clips(oneRunWidth: CGFloat?, shownWidth: CGFloat) -> Bool {
    oneRunWidth.map { $0 > shownWidth || (isCoreText && clipsByOverflow) } ?? clipsByOverflow
  }
}

/// A text as AndroidX measures it to choose between one run and lines
/// (TextLayout.java:509-560, CoreText.java:785-882).
struct NativeTextRun {
  /// The most lines the document lets the text take.
  let maximumLines: Int
  /// The font's ascent in points, a positive distance.
  let ascent: CGFloat
  /// Points per document unit: AndroidX measures text in those canvas units.
  let pointsPerDocumentUnit: CGFloat
  /// Whether the style lays the text out as lines at any width.
  var forcesLineLayout: Bool = false
  /// Whether a line or tab break in `text` lays it out as lines.
  var scansForLineBreaks = true

  /// The run's one-line width when AndroidX paints the text as one run, or nil when it lays it out
  /// as lines.
  ///
  /// - Parameter oneLineWidth: Measures the whole text on one line; not called for a text laid
  ///   out as lines whatever its width.
  func oneRunWidth(
    laidOutIn laidOutWidth: CGFloat, hasLineBreaks: () -> Bool, oneLineWidth: () -> CGFloat
  ) -> CGFloat? {
    guard !forcesLineLayout else { return nil }
    guard !scansForLineBreaks || !hasLineBreaks() else { return nil }

    let width = oneLineWidth()
    let wraps = maximumLines > 1 && laidOutWidth > 0 && width + roundedAscent > laidOutWidth
    return wraps ? nil : width
  }

  /// The ascent as AndroidX reports it: `Math.round` of the negative ascent in document units
  /// (AndroidPaintContext.java:647), so half a unit rounds towards the baseline.
  private var roundedAscent: CGFloat {
    guard pointsPerDocumentUnit > 0 else { return ascent }

    let negativeAscentInDocumentUnits = -ascent / pointsPerDocumentUnit
    return -(negativeAscentInDocumentUnits + 0.5).rounded(.down) * pointsPerDocumentUnit
  }
}

/// A label's lazy line/tab-break classification. Replace it when the label's text changes.
struct NativeTextLineBreakCache {
  private var containsBreak: Bool?

  mutating func hasBreaks(in text: @autoclosure () -> String) -> Bool {
    if let containsBreak { return containsBreak }
    // These ASCII bytes cannot occur inside a multibyte UTF-8 character.
    let result = text().utf8.contains { $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\t") }
    containsBreak = result
    return result
  }
}

/// A label's TextKit measurements at exact widths, bounded for documents with many constraints.
struct NativeTextMeasurementCache {
  private var sizes: [CGFloat: CGSize] = [:]
  private static let limit = 16

  subscript(width: CGFloat) -> CGSize? { sizes[width] }

  mutating func store(_ size: CGSize, at width: CGFloat) {
    if sizes.count >= Self.limit { sizes.removeAll(keepingCapacity: true) }
    sizes[width] = size
  }

  mutating func removeAll() { sizes.removeAll(keepingCapacity: true) }
}

extension CALayer {
  /// Masks this layer to `frame` in its own coordinates, or unmasks it when `frame` is nil.
  func mask(to frame: CGRect?) {
    guard let frame else {
      mask = nil
      return
    }

    let shownMask = mask ?? Self.opaqueMask()
    // The mask follows the animation frame by frame, so it must not animate implicitly.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    shownMask.frame = frame
    CATransaction.commit()
    mask = shownMask
  }

  /// A mask that shows everything inside its frame.
  private static func opaqueMask() -> CALayer {
    let mask = CALayer()
    mask.backgroundColor = CGColor(gray: 0, alpha: 1)
    return mask
  }
}

extension NativeSwiftTextAlignment {
  /// The part of a box's extra width that goes before a block aligned this way: matches AndroidX
  /// TextLayout paint, which reads the value alone (TextLayout.java:339-353@eea249910d72).
  fileprivate var shareOfExtraWidth: CGFloat {
    switch self {
    case .left, .start, .justify: 0
    case .center: 0.5
    case .right, .end: 1
    }
  }
}

extension NativeTextStyle {
  /// Whether the style has a property `CoreText` always lays out as lines
  /// (CoreText.java:718-756, 800-810).
  var hasLineLayoutProperty: Bool {
    isAutosized || letterSpacing != 0 || lineHeightMultiplier != 1 || lineHeightAdd > 0
      || isUnderlined || isStruckThrough || isJustified || breakStrategy > 0 || hyphenation > 0
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  final class NativeMacTextLabel: NSTextField {
    var lineBreaks = NativeTextLineBreakCache()
    private var measurements = NativeTextMeasurementCache()
    var measurementOverflow: Int?
    private var naturalWidth: CGFloat?

    /// The horizontal padding the field's cell draws its text inside, on each side. A label asked
    /// to fit `core_text_simple`'s 228-point line answered 232.
    private static let inset: CGFloat = 2
    /// A centred cell's padding on each side: a centred field needs its text's advance plus 8
    /// points to keep it on one line, a leading or trailing one plus 4.
    private static let centeredInset: CGFloat = 4

    /// The attributed text's advance, with no horizontal padding from the field's cell.
    func unboundedWidth() -> CGFloat {
      if let naturalWidth { return naturalWidth }
      let width = attributedStringValue.size().width.rounded(.up)
      naturalWidth = width
      return width
    }

    func invalidateMeasurements() {
      naturalWidth = nil
      measurements.removeAll()
    }

    /// Lays `text` out in `contentBoxes`' laid-out content box and shows it in its shown one, or
    /// slides it as a marquee.
    ///
    /// - Parameters:
    ///   - isCoreText: Whether the component is a `CoreText`, which clips differently.
    ///   - autosized: The sizes autosize chose for the spaces the component was measured in.
    ///   - marqueeOffset: Slides the marquee for the text's unbounded width and returns its
    ///     offset; nil when the text has no marquee.
    ///   - component: The view the content boxes are in.
    func layoutInComponent(
      _ contentBoxes: NativeSizeAnimatingText, text: NativeSwiftTextSnapshot, isCoreText: Bool,
      autosized: some Collection<MacAutosizedText>,
      marqueeOffset: ((_ naturalWidth: CGFloat) -> CGFloat)?, in component: NSView
    ) {
      let content = contentBoxes.laidOutContent
      if let autosize = text.autosize {
        applyAutosize(autosize, of: text, chosenFrom: autosized, toFill: content.size)
      }
      let style = NativeSizeAnimatingTextStyle(
        alignment: text.alignment, overflow: text.overflow, maximumLines: text.maximumLines,
        isCoreText: isCoreText,
        hasLineLayoutProperty: NativeTextStyle(swiftSnapshot: text).hasLineLayoutProperty)
      // AppKit lays the document out at one point per document unit.
      let paint = contentBoxes.paint(
        style: style, ascent: font?.ascender ?? 0, pointsPerDocumentUnit: 1,
        hasLineBreaks: { lineBreaks.hasBreaks(in: text.value) },
        oneLineWidth: { unboundedWidth() })
      let height = paint.labelHeight(
        measured: measuredSize(of: text, maxWidth: paint.measuringWidth).height)
      if let marqueeOffset {
        // A marquee measures its content unbounded along x and slides it under the component's
        // clip (`applyAndroidXMarquee`).
        let natural = unboundedWidth()
        frame = NSRect(
          x: content.minX + marqueeOffset(natural) - Self.inset, y: content.minY,
          width: max(content.width, natural) + Self.inset * 2, height: height)
      } else {
        // The field draws its text inset by its cell's padding, so it is widened by that much
        // either side and the glyphs start where the measured box does. A run's label is exactly
        // the run wide, so it needs a centred cell's larger padding to stay on one line.
        let inset = paint.isOneRun && alignment == .center ? Self.centeredInset : Self.inset
        frame = NSRect(
          x: content.minX + paint.alignmentShift - inset, y: content.minY,
          width: paint.lineWidth + inset * 2, height: height)
      }
      // A label gets its own layer only while it needs a mask; otherwise it draws into its
      // parent's layer.
      if paint.clip != nil { wantsLayer = true }
      layer?.mask(to: paint.clip.map { convert($0, from: component) })
      if paint.clip == nil, wantsLayer { wantsLayer = false }
    }

    /// Sets the font to the size autosize chose for the space whose block is nearest `content`,
    /// searching afresh with `content` itself when none was measured.
    private func applyAutosize(
      _ autosize: NativeSwiftTextAutosize, of text: NativeSwiftTextSnapshot,
      chosenFrom autosized: some Collection<MacAutosizedText>, toFill content: CGSize
    ) {
      guard let font else { return }

      let chosen =
        autosized.min {
          abs($0.size.width - content.width) + abs($0.size.height - content.height)
            < abs($1.size.width - content.width) + abs($1.size.height - content.height)
        } ?? autosizedText(text, autosize: autosize, available: content)
      if let chosen, font.pointSize != chosen.fontSize {
        self.font = Self.resized(font, to: chosen.fontSize)
        invalidateMeasurements()
      }
    }

    /// The size a `CoreText` component's text takes within `maxWidth`, laid out by TextKit as the
    /// UIKit renderer measures it: no line-fragment padding, the policy's line count, and a
    /// truncating last line under an ellipsis. The field's own fitting size is not used — it adds
    /// its cell padding (`core_text_simple`'s 228-point line answered 232) — and a truncating
    /// line-break mode there makes it one line, where TextKit truncates only the last it keeps.
    /// Line breaking is TextKit's own: where it wraps differently from Android, that is an
    /// accepted difference, not something this host imitates.
    func measuredSize(of text: NativeSwiftTextSnapshot, maxWidth: CGFloat) -> CGSize {
      guard let font, maxWidth > 0 else { return .zero }
      if let cached = measurements[maxWidth] { return cached }
      let size = Self.textLayoutSize(
        text, font: font, maxWidth: maxWidth,
        maximumLines: NativeTextPolicy.numberOfLines(
          overflow: text.overflow, maximum: text.maximumLines))
      let measured = CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
      measurements.store(measured, at: maxWidth)
      return measured
    }

    /// `CoreText` autosize within `available`: the font size `NativeSwiftTextAutosize.fontSize`
    /// chooses, testing each candidate with TextKit's own layout, and the block it takes.
    ///
    /// The candidate block is the declared `maxLines` of text, whatever the overflow, as the
    /// reference measures it; it fits when it is strictly shorter than the space. The size is not
    /// rounded: a half-point font lays out a half-point block, as
    /// `core_text_autosize_height_driven` records (23.5 in a 24-point box).
    func autosizedText(
      _ text: NativeSwiftTextSnapshot, autosize: NativeSwiftTextAutosize, available: CGSize
    ) -> MacAutosizedText? {
      guard let font else { return nil }

      let lineCap = text.maximumLines == Int.max ? 0 : text.maximumLines
      func block(_ size: Float) -> CGSize {
        Self.textLayoutSize(
          text, font: Self.resized(font, to: CGFloat(size)), maxWidth: available.width,
          maximumLines: lineCap)
      }
      let fontSize = autosize.fontSize { block($0).height < available.height }
      return MacAutosizedText(fontSize: CGFloat(fontSize), size: block(fontSize))
    }

    /// The block TextKit lays `text` out in at `font`, within `maxWidth` and at most
    /// `maximumLines` lines (0 for no cap).
    private static func textLayoutSize(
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
    private static func resized(_ font: NSFont, to size: CGFloat) -> NSFont {
      NSFont(descriptor: font.fontDescriptor, size: size) ?? font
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

  /// The font size `CoreText` autosize chose, and the block the text takes at it.
  struct MacAutosizedText {
    let fontSize: CGFloat
    let size: CGSize
  }
#endif
