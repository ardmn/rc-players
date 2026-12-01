import CoreGraphics
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Whether AndroidX paints a text as one run or as wrapped lines, which decides whether a
/// visible-overflow text clips while its box animates (TextLayout.java:509-560).
@Suite struct NativeSizeAnimatingTextRunTests {
  typealias Inputs = SizeAnimatingTextInputs

  /// AndroidX adds the ascent as `Math.round` of the negative ascent in document units
  /// (AndroidPaintContext.java:647), so half a unit rounds towards the baseline.
  @Test func anAscentOfHalfADocumentUnitRoundsTowardsTheBaseline() {
    let pointsPerDocumentUnit: CGFloat = 2
    let ascentInDocumentUnits: CGFloat = 10.5
    let roundedAscentInDocumentUnits: CGFloat = 10
    let run = NativeTextRun(
      text: Inputs.oneWord, maximumLines: Inputs.severalLines,
      ascent: ascentInDocumentUnits * pointsPerDocumentUnit,
      pointsPerDocumentUnit: pointsPerDocumentUnit)
    let widthThatJustFits = Inputs.wideWidth - roundedAscentInDocumentUnits * pointsPerDocumentUnit

    let paintsAsOneRun = run.paintsAsOneRun(
      widerThan: Inputs.narrowWidth, laidOutIn: Inputs.wideWidth
    ) { widthThatJustFits }

    #expect(paintsAsOneRun)
  }

  /// AndroidX lays a text with a line or tab break out as lines (TextLayout.java:519-527), so it
  /// is never one run and is never measured.
  @Test(arguments: ["MMMM\nMMMM", "MMMM\tMMMM"])
  func aRunWithALineOrTabBreakIsNotPaintedAsOneRun(text: String) {
    let run = NativeTextRun(
      text: text, maximumLines: 1, ascent: Inputs.textAscent, pointsPerDocumentUnit: 1)
    var measurements = 0

    let paintsAsOneRun = run.paintsAsOneRun(
      widerThan: Inputs.narrowWidth, laidOutIn: Inputs.wideWidth
    ) {
      measurements += 1
      return Inputs.wideWidth
    }

    #expect(!paintsAsOneRun)
    #expect(measurements == 0)
  }

  /// AndroidX wraps a text allowed several lines when its width plus ascent passes the laid-out
  /// width (TextLayout.java:532); one allowed a single line stays one run.
  @Test func aRunWhoseWidthPlusAscentPassesTheBoxWrapsOnlyWhenAllowedSeveralLines() {
    let widthLeavingLessThanTheAscent = Inputs.wideWidth - Inputs.textAscent / 2
    func paintsAsOneRun(maximumLines: Int, widerThan shownWidth: CGFloat) -> Bool {
      Inputs.oneWordRun(maximumLines: maximumLines).paintsAsOneRun(
        widerThan: shownWidth, laidOutIn: Inputs.wideWidth
      ) { widthLeavingLessThanTheAscent }
    }

    let severalLinesInNarrowBox = paintsAsOneRun(
      maximumLines: Inputs.severalLines, widerThan: Inputs.narrowWidth)
    let oneLineInNarrowBox = paintsAsOneRun(maximumLines: 1, widerThan: Inputs.narrowWidth)
    let oneLineInWideBox = paintsAsOneRun(maximumLines: 1, widerThan: Inputs.wideWidth)

    #expect(!severalLinesInNarrowBox)
    #expect(oneLineInNarrowBox)
    #expect(!oneLineInWideBox)
  }

  /// AndroidX lays a text out as lines only within a positive width (TextLayout.java:532).
  @Test func aRunLaidOutAtNoWidthIsPaintedAsOneRun() {
    let run = Inputs.oneWordRun(maximumLines: Inputs.severalLines)

    let paintsAsOneRun = run.paintsAsOneRun(widerThan: Inputs.narrowWidth, laidOutIn: 0) {
      Inputs.wideWidth
    }

    #expect(paintsAsOneRun)
  }
}
