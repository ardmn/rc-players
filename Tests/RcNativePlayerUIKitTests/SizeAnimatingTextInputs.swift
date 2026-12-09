import CoreGraphics

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Widths, text and styles the `NativeSizeAnimatingText` and `NativeTextRun` tests build from.
enum SizeAnimatingTextInputs {
  static let narrowWidth: CGFloat = 50
  static let wideWidth: CGFloat = 100
  static let boxHeight: CGFloat = 40
  /// Any font ascent smaller than `wideWidth`.
  static let textAscent: CGFloat = 12
  /// One word, so it never breaks into lines by itself.
  static let oneWord = "MMMM"
  /// More than one line.
  static let severalLines = 2

  /// A one-line `TextLayout` style, left-aligned and clipping unless told otherwise.
  static func style(
    alignment: NativeSwiftTextAlignment = .left, overflow: Int = NativeSwiftTextOverflow.clip,
    maximumLines: Int = 1, isCoreText: Bool = false, hasLineLayoutProperty: Bool = false
  ) -> NativeSizeAnimatingTextStyle {
    NativeSizeAnimatingTextStyle(
      alignment: alignment, direction: .leftToRight, overflow: overflow, maximumLines: maximumLines,
      isCoreText: isCoreText,
      hasLineLayoutProperty: hasLineLayoutProperty)
  }

  /// `oneWord` at `textAscent`, one point per document unit, allowed `maximumLines` lines.
  static func oneWordRun(maximumLines: Int, forcesLineLayout: Bool = false) -> NativeTextRun {
    NativeTextRun(
      maximumLines: maximumLines, ascent: textAscent, pointsPerDocumentUnit: 1,
      forcesLineLayout: forcesLineLayout)
  }
}
