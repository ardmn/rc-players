import CoreGraphics
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Whether AndroidX paints a text as one run or as lines, which decides how wide its label is and
/// whether it clips while its box animates (TextLayout.java:509-560, CoreText.java:785-882).
@Suite struct NativeSizeAnimatingTextRunTests {
  typealias Inputs = SizeAnimatingTextInputs

  /// AndroidX adds the ascent as `Math.round` of the negative ascent in document units
  /// (AndroidPaintContext.java:647), so half a unit rounds towards the baseline.
  @Test func anAscentOfHalfADocumentUnitRoundsTowardsTheBaseline() {
    let pointsPerDocumentUnit: CGFloat = 2
    let ascentInDocumentUnits: CGFloat = 10.5
    let roundedAscentInDocumentUnits: CGFloat = 10
    let run = NativeTextRun(
      maximumLines: Inputs.severalLines,
      ascent: ascentInDocumentUnits * pointsPerDocumentUnit,
      pointsPerDocumentUnit: pointsPerDocumentUnit)
    let widthThatJustFits = Inputs.wideWidth - roundedAscentInDocumentUnits * pointsPerDocumentUnit

    let oneRunWidth = run.oneRunWidth(
      laidOutIn: Inputs.wideWidth, hasLineBreaks: { false }, oneLineWidth: { widthThatJustFits })

    #expect(oneRunWidth == widthThatJustFits)
  }

  /// AndroidX lays a text with a line or tab break out as lines (TextLayout.java:519-527), so it
  /// is never one run and is never measured.
  @Test(arguments: ["MMMM\nMMMM", "MMMM\tMMMM"])
  func aRunWithALineOrTabBreakIsNotPaintedAsOneRun(text: String) {
    let run = NativeTextRun(
      maximumLines: 1, ascent: Inputs.textAscent, pointsPerDocumentUnit: 1)
    var breaks = NativeTextLineBreakCache()
    var measurements = 0

    let oneRunWidth = run.oneRunWidth(
      laidOutIn: Inputs.wideWidth,
      hasLineBreaks: { breaks.hasBreaks(in: text) },
      oneLineWidth: {
        measurements += 1
        return Inputs.wideWidth
      })

    #expect(oneRunWidth == nil)
    #expect(measurements == 0)
  }

  /// `CoreText` lays a text with autosize, letter spacing and the like out as lines at any width
  /// (CoreText.java:800-810), so it is never one run and is never measured.
  @Test func aRunWhoseStyleForcesLineLayoutIsNotPaintedAsOneRun() {
    let run = Inputs.oneWordRun(maximumLines: 1, forcesLineLayout: true)

    let oneRunWidth = run.oneRunWidth(
      laidOutIn: Inputs.wideWidth,
      hasLineBreaks: {
        Issue.record("forced lines should skip the scan")
        return false
      },
      oneLineWidth: {
        Issue.record("forced lines should skip the one-run measurement")
        return Inputs.narrowWidth
      })

    #expect(oneRunWidth == nil)
  }

  /// AndroidX wraps a text allowed several lines when its width plus ascent passes the laid-out
  /// width (TextLayout.java:532); one allowed a single line stays one run.
  @Test func aRunWhoseWidthPlusAscentPassesTheBoxWrapsOnlyWhenAllowedSeveralLines() {
    let widthLeavingLessThanTheAscent = Inputs.wideWidth - Inputs.textAscent / 2
    func oneRunWidth(maximumLines: Int) -> CGFloat? {
      Inputs.oneWordRun(maximumLines: maximumLines).oneRunWidth(
        laidOutIn: Inputs.wideWidth, hasLineBreaks: { false },
        oneLineWidth: { widthLeavingLessThanTheAscent })
    }

    let severalLines = oneRunWidth(maximumLines: Inputs.severalLines)
    let oneLine = oneRunWidth(maximumLines: 1)

    #expect(severalLines == nil)
    #expect(oneLine == widthLeavingLessThanTheAscent)
  }

  /// AndroidX lays a text out as lines only within a positive width (TextLayout.java:532).
  @Test func aRunLaidOutAtNoWidthIsPaintedAsOneRun() {
    let run = Inputs.oneWordRun(maximumLines: Inputs.severalLines)

    let oneRunWidth = run.oneRunWidth(
      laidOutIn: 0, hasLineBreaks: { false }, oneLineWidth: { Inputs.wideWidth })

    #expect(oneRunWidth == Inputs.wideWidth)
  }
}
