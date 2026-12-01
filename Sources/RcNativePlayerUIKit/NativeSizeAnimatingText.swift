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

/// How a text paints while its box animates: lines keep their laid-out width, and the block is
/// aligned in and clipped to the animated box (TextLayout.java:339-367, CoreText.java:533-567).
struct NativeSizeAnimatingText {
  /// The content box as laid out; lines break at its width.
  var laidOutContent: CGRect
  /// The text's content box this frame.
  var shownContent: CGRect

  /// Above the animator's `Float` rounding error and far below a pixel, so a box that only moves
  /// does not count as resizing.
  static let sizeTolerance: CGFloat = 1.0 / 256

  /// `label` shifted by its alignment's share of the width change: AndroidX aligns the block in
  /// the animated width.
  func aligned(_ label: CGRect, style: NativeSizeAnimatingTextStyle) -> CGRect {
    guard isResizing else { return label }

    let alignment = NativeTextPolicy.alignment(
      value: style.alignment, justified: style.isJustified, direction: style.direction)
    return label.offsetBy(dx: alignment.shareOfExtraWidth * widthDifference, dy: 0)
  }

  /// The animated box `text` clips to while it resizes; a visible overflow clips only a single
  /// run wider than it (TextLayout.java:355-378, CoreText.java:549-572).
  ///
  /// - Parameters:
  ///   - ascent: The font's ascent in points, as a positive distance.
  ///   - pointsPerDocumentUnit: Points per document unit, AndroidX's canvas unit.
  ///   - oneLineWidth: Measures `text` on one line; called only when the result depends on it.
  func clip(
    _ text: String, style: NativeSizeAnimatingTextStyle, ascent: CGFloat,
    pointsPerDocumentUnit: CGFloat, oneLineWidth: () -> CGFloat
  ) -> CGRect? {
    let run = NativeTextRun(
      text: text, maximumLines: style.maximumLines, ascent: ascent,
      pointsPerDocumentUnit: pointsPerDocumentUnit)
    let clips =
      isResizing
      && (style.overflow != NativeSwiftTextOverflow.visible
        || run.paintsAsOneRun(
          widerThan: shownContent.width, laidOutIn: laidOutContent.width,
          oneLineWidth: oneLineWidth))
    return clips ? shownContent : nil
  }

  /// How much wider the animated box is than the laid-out one.
  private var widthDifference: CGFloat { shownContent.width - laidOutContent.width }

  private var isResizing: Bool {
    abs(widthDifference) > Self.sizeTolerance
      || abs(shownContent.height - laidOutContent.height) > Self.sizeTolerance
  }
}

/// The parts of a text's style that decide how it paints while its box animates.
struct NativeSizeAnimatingTextStyle {
  var alignment: NativeSwiftTextAlignment
  var isJustified: Bool
  /// The direction a start or end alignment resolves in.
  var direction: NativeTextDirection
  /// A `NativeSwiftTextOverflow` value.
  var overflow: Int
  /// The most lines the document lets the text take.
  var maximumLines: Int
}

/// A text as AndroidX measures it to choose between one run and wrapped lines
/// (TextLayout.java:509-560, CoreText.java:800-882).
struct NativeTextRun {
  /// The characters the text shows.
  var text: String
  /// The most lines the document lets the text take.
  var maximumLines: Int
  /// The font's ascent in points, a positive distance.
  var ascent: CGFloat
  /// Points per document unit: AndroidX measures text in those canvas units.
  var pointsPerDocumentUnit: CGFloat

  /// Whether AndroidX paints the text as one run wider than `shownWidth`.
  ///
  /// - Parameter oneLineWidth: Measures the whole text on one line; not called for a text with a
  ///   line or tab break.
  func paintsAsOneRun(
    widerThan shownWidth: CGFloat, laidOutIn laidOutWidth: CGFloat, oneLineWidth: () -> CGFloat
  ) -> Bool {
    let breaksLines = text.unicodeScalars.contains { $0 == "\n" || $0 == "\t" }
    return !breaksLines
      && isOneRun(ofWidth: oneLineWidth(), widerThan: shownWidth, laidOutIn: laidOutWidth)
  }

  /// Whether a run `width` wide with no line break paints as one run wider than `shownWidth`.
  private func isOneRun(
    ofWidth width: CGFloat, widerThan shownWidth: CGFloat, laidOutIn laidOutWidth: CGFloat
  ) -> Bool {
    let wraps = maximumLines > 1 && laidOutWidth > 0 && width + roundedAscent > laidOutWidth
    return !wraps && width > shownWidth
  }

  /// The ascent as AndroidX reports it: `Math.round` of the negative ascent in document units
  /// (AndroidPaintContext.java:647), so half a unit rounds towards the baseline.
  private var roundedAscent: CGFloat {
    guard pointsPerDocumentUnit > 0 else { return ascent }

    let negativeAscentInDocumentUnits = -ascent / pointsPerDocumentUnit
    return -(negativeAscentInDocumentUnits + 0.5).rounded(.down) * pointsPerDocumentUnit
  }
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

extension NativeResolvedTextAlignment {
  /// The part of a box's extra width that goes before a block aligned this way.
  fileprivate var shareOfExtraWidth: CGFloat {
    switch self {
    case .left, .justified: 0
    case .center: 0.5
    case .right: 1
    }
  }
}

