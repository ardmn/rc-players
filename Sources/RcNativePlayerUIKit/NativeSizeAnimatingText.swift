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
    let lineWidth =
      oneRunWidth.map { max(laidOutContent.width, shownContent.width, $0) }
      ?? laidOutContent.width
    let clips = style.clips(oneRunWidth: oneRunWidth, shownWidth: shownContent.width)
    // The label aligns a run in its line by direction; AndroidX places it by the alignment value
    // alone, so the label moves by the difference.
    let runCorrection = oneRunWidth.map { runWidth in
      (style.alignment.shareOfExtraWidth - style.labelShareOfExtraWidth) * (lineWidth - runWidth)
    }
    return NativeSizeAnimatingTextPaint(
      lineWidth: lineWidth, oneRunWidth: oneRunWidth,
      alignmentShift: style.alignment.shareOfExtraWidth * (shownContent.width - lineWidth)
        + (runCorrection ?? 0),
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
  /// The most height the label takes, or nil when it keeps its natural height: a one run, or
  /// `VISIBLE` lines, which AndroidX does not clip. Other lines keep their layout up to the taller
  /// of the laid-out and shown boxes, so only `clip` cuts them by the shown height
  /// (TextLayout.java:355-366).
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
  /// The direction the label resolves `alignment` in.
  let direction: NativeTextDirection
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

  /// The share of extra width the label puts before a run, aligning it by `direction`.
  fileprivate var labelShareOfExtraWidth: CGFloat {
    NativeTextPolicy.alignment(value: alignment, justified: false, direction: direction)
      .shareOfExtraWidth
  }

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

extension NativeResolvedTextAlignment {
  /// The part of a box's extra width a label aligned this way puts before its text.
  fileprivate var shareOfExtraWidth: CGFloat {
    switch self {
    case .left, .justified: 0
    case .center: 0.5
    case .right: 1
    }
  }
}

extension NativeSwiftTextSnapshot {
  /// Whether `CoreText` measures this text as lines whatever its width: autosize does
  /// (CoreText.java:718-756).
  var autosizeForcesLineLayout: Bool { autosize != nil }
}

#if canImport(UIKit)
  extension NativeTextStyle {
    /// Whether the style has a property `CoreText` always lays out as lines
    /// (CoreText.java:718-756, 800-810).
    var hasLineLayoutProperty: Bool {
      isAutosized || letterSpacing != 0 || lineHeightMultiplier != 1 || lineHeightAdd > 0
        || isUnderlined || isStruckThrough || isJustified || breakStrategy > 0 || hyphenation > 0
    }
  }
#endif

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  final class NativeMacTextLabel: NSTextField {
    var lineBreaks = NativeTextLineBreakCache()
    var measurements = NativeTextMeasurementCache()
    var measurementOverflow: Int?
    private var naturalWidth: CGFloat?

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
