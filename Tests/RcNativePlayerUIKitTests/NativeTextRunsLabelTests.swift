import CoreGraphics
import Foundation
import RcNativePlayerCore
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerUIKit

/// A label's long text moves between a cut prefix, runs of every line, and widths as its box
/// changes. Kotlin tests not ported here are listed in `NativeTextRunsTests`.
@MainActor @Suite(.serialized) struct NativeTextRunsLabelTests {
  typealias Corpus = NativeLongTextCorpus
  typealias Probe = NativeTextLabelProbe
  typealias Runs = NativeTextRunsTests

  static let longText = Corpus.longText("word ")
  static let width = Runs.widths[1]
  /// A box that cuts the long text, as tall as a scrolled viewport.
  static let cutBox = CGSize(width: width, height: Runs.viewportHeight)
  static let unboundedBox = CGSize(width: width, height: .infinity)
  static let productionLongTextLength = NativeVisibleTextPrefix.longTextLength

  /// Layout passes past which a label that keeps laying its runs out again never settles.
  static let passCap = 6

  /// How a label's layout settled: the passes it ran and the exact sizes it heard of.
  struct SettledLayout {
    var passes = 0
    var settles = 0
  }

  /// Measures `label` at each of `widths` per layout pass, unbounded, and runs another pass
  /// after any exact size arrives, as its owner does, until one hears of none or the cap.
  static func settle(
    _ label: Probe.Label, _ snapshot: NativeSwiftTextSnapshot, measuredAt widths: [CGFloat]
  ) async -> SettledLayout {
    var layout = SettledLayout()
    label.onTextSizeSettled = { layout.settles += 1 }
    var settlesBeforePass: Int?
    while layout.settles != settlesBeforePass, layout.passes < passCap {
      settlesBeforePass = layout.settles
      layout.passes += 1
      for width in widths {
        _ = Probe.measuredSize(of: label, snapshot, in: CGSize(width: width, height: .infinity))
      }
      for runs in label.textRuns.keptRuns { await runs.completion() }
    }
    return layout
  }

  /// A Row measures a weighted text at the row's width, then at its share: each width's exact
  /// size arrives once. Kotlin lays every run out in the pass, so it has no callback to loop on.
  @Test(timeLimitWhereSupported(minutes: 10))
  func aLongTextMeasuredAtTwoWidthsSettlesOncePerWidth() async {
    let snapshot = Corpus.snapshot(Self.longText)
    let label = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let rowWidths = [Runs.widths[2], Runs.widths[1]]

    let layout = await Self.settle(label, snapshot, measuredAt: rowWidths)

    let heights = rowWidths.map {
      Probe.measuredSize(of: label, snapshot, in: CGSize(width: $0, height: .infinity)).height
    }
    let attributed = Probe.attributedText(of: snapshot)
    #expect(layout.passes < Self.passCap)
    #expect(layout.settles == rowWidths.count)
    #expect(
      heights
        == rowWidths.map { NativeWholeTextReference(attributed, width: $0).height.rounded(.up) })
  }

  /// A layout that measures the text at more widths than its runs are kept for lays them out
  /// again each pass, but hears of each width's size once, so it still settles.
  @Test(timeLimitWhereSupported(minutes: 10))
  func aLongTextMeasuredAtMoreWidthsThanItKeepsStillSettles() async {
    let snapshot = Corpus.snapshot(Self.longText)
    let label = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let oneWidthTooMany = Runs.widths + [Runs.widths[1] + Runs.widths[2]]

    let layout = await Self.settle(label, snapshot, measuredAt: oneWidthTooMany)

    #expect(oneWidthTooMany.count > NativeTextRunsByWidth.widthCapacity)
    #expect(layout.passes < Self.passCap)
  }

  /// Kotlin: aCutTextThatComesToShowEveryLineDrawsAsOneComposedThatWay. A cut text whose box
  /// becomes unbounded draws as a label that showed every line from the start: nothing of the
  /// prefix stays.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aCutTextThatComesToShowEveryLineDrawsAsOneShownThatWay() {
    let snapshot = Corpus.snapshot(Self.longText)
    let switched = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let fresh = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let cut = Probe.draw(snapshot, by: switched, in: Self.cutBox)

    for label in [switched, fresh] {
      let measured = Probe.measuredSize(of: label, snapshot, in: Self.unboundedBox)
      Probe.place(label, snapshot, in: CGRect(origin: .zero, size: measured))
    }

    let textHeight = fresh.runsLayer?.bounds.height ?? 0
    #expect(cut.shownUnits > 0 && cut.shownUnits < Self.longText.utf16.count)
    #expect(Probe.shownUnits(of: switched) == 0)
    for viewport in Runs.scrolledViewports(textHeight: textHeight, width: Self.width) {
      #expect(
        switched.runsLayer.map { Probe.pixels(of: $0, in: viewport) }
          == fresh.runsLayer.map { Probe.pixels(of: $0, in: viewport) },
        "scrolled to \(viewport.minY)")
    }
  }

  /// The way back: a text that showed every line, placed in a box that cuts it, draws as a label
  /// that was only ever cut, with no runs left over it.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aTextThatStopsShowingEveryLineDrawsAsOneCutFromTheStart() {
    let snapshot = Corpus.snapshot(Self.longText)
    let switched = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let measured = Probe.measuredSize(of: switched, snapshot, in: Self.unboundedBox)
    Probe.place(switched, snapshot, in: CGRect(origin: .zero, size: measured))
    let showedRuns = switched.runsLayer != nil

    let cut = Probe.draw(snapshot, by: switched, in: Self.cutBox)

    let reference = Probe.draw(
      snapshot, in: Self.cutBox, longTextLength: Self.productionLongTextLength)
    #expect(showedRuns)
    #expect(switched.runsLayer == nil)
    #expect(cut.pixels == reference.pixels)
  }

  /// A long text with no line that wraps, centred, is placed at its widest line's width, as
  /// Kotlin's `RcBasicText` shows it whole, and draws there as the whole text laid out that wide.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aTextWithNoWrappedLineDrawsAsTheWholeTextAtItsOwnWidth() async {
    let centred = Corpus.styles[1]
    let snapshot = Corpus.snapshot(Corpus.longText("ab\n"), style: centred)
    let label = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let rowBox = CGSize(width: Runs.widths[2], height: .infinity)
    _ = Probe.measuredSize(of: label, snapshot, in: rowBox)
    for runs in label.textRuns.keptRuns { await runs.completion() }
    let measured = Probe.measuredSize(of: label, snapshot, in: rowBox)
    Probe.place(label, snapshot, in: CGRect(origin: .zero, size: measured))
    for runs in label.textRuns.keptRuns { await runs.completion() }

    Probe.place(label, snapshot, in: CGRect(origin: .zero, size: measured))

    let whole = NativeWholeTextReference(Probe.attributedText(of: snapshot), width: measured.width)
    #expect(measured.width < rowBox.width)
    #expect(label.runsLayer?.bounds.width == measured.width)
    for viewport in Runs.scrolledViewports(textHeight: whole.height, width: measured.width) {
      #expect(
        label.runsLayer.map { Probe.pixels(of: $0, in: viewport) }
          == Probe.pixels(of: whole, in: viewport),
        "scrolled to \(viewport.minY)")
    }
  }

  /// What padding added and taken away again can leave of a height: (8189 + 3.3) - 3.3.
  static let paddingRoundTripShortfall: CGFloat = 1e-9

  /// A clipped text placed in a box of its measured height, less a rounding error of the layout
  /// arithmetic, still shows every line in runs rather than laying the whole text out at once.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aBoxARoundingErrorShortOfTheTextsHeightStillShowsItInRuns() {
    let snapshot = Corpus.snapshot(Self.longText)
    let label = Probe.makeLabel(snapshot, longTextLength: Self.productionLongTextLength)
    let measured = Probe.measuredSize(of: label, snapshot, in: Self.unboundedBox)
    let shortBox = CGSize(
      width: measured.width, height: measured.height - Self.paddingRoundTripShortfall)

    let measuredInTheShortBox = Probe.measuredSize(of: label, snapshot, in: shortBox)
    Probe.place(label, snapshot, in: CGRect(origin: .zero, size: shortBox))

    #expect(label.runsLayer != nil)
    #expect(Probe.shownUnits(of: label) == 0)
    #expect(measuredInTheShortBox.height <= shortBox.height)
  }

  static func request(isAutosized: Bool = false) -> NativeTextRunsByWidth.Request {
    NativeTextRunsByWidth.Request(
      length: longText.utf16.count, longTextLength: productionLongTextLength, maximumLines: 0,
      isAutosized: isAutosized, clipsHeight: true)
  }

  /// A width whose text was laid out within the budget keeps its exact size once its runs are
  /// dropped for other widths: runs laid out there again report it at once, and the owner hears
  /// of no change.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aWidthLaidOutWithinTheBudgetKeepsItsExactSizeOnceItsRunsAreDropped() throws {
    // Short lines first: an estimate from the first screen is taller than the whole text.
    let text = Corpus.longText("ab\n") + Self.longText
    let attributed = Probe.attributedText(of: Corpus.snapshot(text))
    let whole = NativeWholeTextReference(attributed, width: Self.width)
    let runsByWidth = NativeTextRunsByWidth()
    var settles = 0
    runsByWidth.onSizeSettled = { settles += 1 }
    let otherWidths = (1...NativeTextRunsByWidth.widthCapacity).map { Self.width + CGFloat($0) }
    runsByWidth.layoutBudget = .wholeText
    let request = NativeTextRunsByWidth.Request(
      length: attributed.length, longTextLength: Self.productionLongTextLength, maximumLines: 0,
      isAutosized: false, clipsHeight: true)
    for width in [Self.width] + otherWidths {
      _ = runsByWidth.runsShowingEveryLine(
        request, in: CGSize(width: width, height: .infinity), text: { attributed })
    }
    runsByWidth.layoutBudget = .firstScreen

    let again = try #require(
      runsByWidth.runsShowingEveryLine(request, in: Self.unboundedBox, text: { attributed }))
    let estimate = again.size.height
    let size = runsByWidth.size(of: again)
    again.cancel()

    #expect(estimate != whole.height.rounded(.up))
    #expect(size.height == whole.height.rounded(.up))
    #expect(settles == 0)
  }

  /// A text that changes while its runs are laid out in the background drops them: they never
  /// complete, and the owner hears of no size for the old text.
  @Test(timeLimitWhereSupported(minutes: 1))
  func runsOfATextThatChangesWhileLaidOutNeverSettle() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.longText))
    let runsByWidth = NativeTextRunsByWidth()
    runsByWidth.layoutBudget = .firstScreen
    var settles = 0
    runsByWidth.onSizeSettled = { settles += 1 }
    let runs = runsByWidth.runsShowingEveryLine(
      Self.request(), in: Self.unboundedBox, text: { attributed })

    runsByWidth.discardAll()
    await runs?.completion()

    #expect(runs?.isComplete == false)
    #expect(runsByWidth.keptRuns.isEmpty)
    #expect(settles == 0)
  }

  /// Kotlin's `RcBasicText` lays an autosized text out whole or cut, never in runs.
  @Test func anAutosizedTextIsNeverLaidOutInRuns() {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.longText))
    let runsByWidth = NativeTextRunsByWidth()

    let runs = runsByWidth.runsShowingEveryLine(
      Self.request(isAutosized: true), in: Self.unboundedBox, text: { attributed })

    #expect(runs == nil)
  }
}
