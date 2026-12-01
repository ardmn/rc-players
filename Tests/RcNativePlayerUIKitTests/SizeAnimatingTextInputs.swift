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

  /// A one-line style, left-aligned and clipping unless told otherwise.
  static func style(
    alignment: NativeSwiftTextAlignment = .left, isJustified: Bool = false,
    direction: NativeTextDirection = .leftToRight
  ) -> NativeSizeAnimatingTextStyle {
    NativeSizeAnimatingTextStyle(
      alignment: alignment, isJustified: isJustified, direction: direction,
      overflow: NativeSwiftTextOverflow.clip, maximumLines: 1)
  }

  /// `oneWord` at `textAscent`, one point per document unit, allowed `maximumLines` lines.
  static func oneWordRun(maximumLines: Int) -> NativeTextRun {
    NativeTextRun(
      text: oneWord, maximumLines: maximumLines, ascent: textAscent, pointsPerDocumentUnit: 1)
  }
}
