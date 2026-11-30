import CoreGraphics
import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

/// A label's long text moves between a cut prefix and runs of every line, and between widths,
/// as its box changes. Ports Kotlin's `aCutTextThatComesToShowEveryLineDrawsAsOneComposedThatWay`
/// both ways. Not ported: `anAutoSizedCutTextDrawsWhatTheWholeTextDraws` (an autosized text is
/// never laid out in runs, checked below), the intrinsic-parent tests (no intrinsic measurement
/// here) and `aTextThatShowsEveryLineTakesTheWholeTextsHeightAndBaselines`' baselines (a label
/// has no alignment lines).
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

  /// A Row measures a weighted text at the row's width, then at its share; each width's exact
  /// size arrives once, and a pass that follows lays nothing out again. Kotlin lays every run
  /// out within the pass (`RcLongText.kt` `rcTextChunks`), so it has no such callback to loop on.
  /// The cap ends a loop; the time limit only outlasts suites that hold the main actor meanwhile.
  @Test(.timeLimit(.minutes(10)))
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
      heights == rowWidths.map { Runs.wholeTextRun(attributed, width: $0).bottom.rounded(.up) })
  }

  /// A layout that measures the text at more widths than its runs are kept for lays them out
  /// again each pass, but hears of each width's size once, so it still settles.
  @Test(.timeLimit(.minutes(10)))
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
  @Test(.timeLimit(.minutes(1)))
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
  @Test(.timeLimit(.minutes(1)))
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
  @Test(.timeLimit(.minutes(1)))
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

    let whole = Runs.wholeTextRun(Probe.attributedText(of: snapshot), width: measured.width)
    #expect(measured.width < rowBox.width)
    #expect(label.runsLayer?.bounds.width == measured.width)
    for viewport in Runs.scrolledViewports(textHeight: whole.bottom, width: measured.width) {
      #expect(
        label.runsLayer.map { Probe.pixels(of: $0, in: viewport) }
          == Probe.pixels(
            of: [whole], width: measured.width, textHeight: whole.bottom, in: viewport),
        "scrolled to \(viewport.minY)")
    }
  }

  static func request(isAutosized: Bool = false) -> NativeTextRunsByWidth.Request {
    NativeTextRunsByWidth.Request(
      length: longText.utf16.count, longTextLength: productionLongTextLength, maximumLines: 0,
      isAutosized: isAutosized, clipsHeight: true)
  }

  /// A text that changes while its runs are laid out in the background drops them: they never
  /// complete, and the owner hears of no size for the old text.
  @Test(.timeLimit(.minutes(1)))
  func runsOfATextThatChangesWhileLaidOutNeverSettle() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.longText))
    let runsByWidth = NativeTextRunsByWidth()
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
