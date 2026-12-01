import CoreGraphics
import Foundation
import RcNativePlayerCore
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerUIKit

/// A long text whose every line shows is laid out in runs (`NativeTextRuns`) and drawn tile by
/// tile (`NativeTextRunsLayer`) as TextKit draws the whole text, wherever it is scrolled to.
///
/// Ports Kotlin's `aTextThatShowsEveryLineBreaksItsLinesAsTheWholeText`; label transitions are in
/// `NativeTextRunsLabelTests`. Not ported: `anAutoSizedCutTextDrawsWhatTheWholeTextDraws` (an
/// autosized text never takes runs), the intrinsic-parent tests (Swift measures no intrinsics)
/// and the baselines (a label has no alignment lines).
@MainActor @Suite(.serialized) struct NativeTextRunsTests {
  typealias Corpus = NativeLongTextCorpus
  typealias Probe = NativeTextLabelProbe

  /// The corpus, plus paragraphs that change direction, so a run may start in either, and
  /// digits before the first letter, which alone sets a paragraph's direction.
  nonisolated static let texts =
    Corpus.texts + [
      ("left to right, then Arabic", Corpus.longText("Abc كتاب ")),
      ("Arabic, then left to right", Corpus.longText("كتاب Abc ")),
      ("digits, then Arabic", Corpus.longText("123 ") + Corpus.longText("كتاب ")),
    ]

  /// The corpus' box widths: narrower than a word, a phone column, and a wide column.
  nonisolated static let widths = Corpus.boxes.map(\.width)
  /// The height of the band a scrolled viewport shows.
  static let viewportHeight: CGFloat = 200

  /// The viewports at the text's top, a third of the way down, and its end: none mirrors
  /// another, so a band read upside down cannot match.
  static func scrolledViewports(textHeight: CGFloat, width: CGFloat) -> [CGRect] {
    let lastTop = max(textHeight - viewportHeight, 0)
    return [0, (lastTop / 3).rounded(), lastTop].map {
      CGRect(x: 0, y: $0, width: width, height: viewportHeight)
    }
  }

  /// One text in one style, shown whole at one width.
  nonisolated struct ScrolledCase: CustomTestStringConvertible {
    let textName: String
    let wholeText: String
    let style: Corpus.Style
    let width: CGFloat

    var testDescription: String { "\(textName), \(style.name), \(width) wide" }

    /// The text as the label shows it.
    @MainActor var attributedText: NSAttributedString {
      Probe.attributedText(of: Corpus.snapshot(wholeText, style: style))
    }
  }

  /// Every text in every style at every width.
  nonisolated static let scrolledCases = texts.flatMap { text in
    Corpus.styles.flatMap { style in
      widths.map { width in
        ScrolledCase(textName: text.name, wholeText: text.wholeText, style: style, width: width)
      }
    }
  }

  /// The runs of `text` at `width`, laid out to its end.
  static func laidOutRuns(of text: NSAttributedString, width: CGFloat) async -> NativeTextRuns {
    let runs = NativeTextRuns(text: text, width: width, budget: .firstScreen)
    await runs.completion()
    return runs
  }

  @Test(timeLimitWhereSupported(minutes: 1), arguments: scrolledCases)
  func aTextThatShowsEveryLineDrawsAsTheWholeTextWhereverItIsScrolled(
    _ testCase: ScrolledCase
  ) async {
    let attributed = testCase.attributedText
    let runs = await Self.laidOutRuns(of: attributed, width: testCase.width)
    let whole = NativeWholeTextReference(attributed, width: testCase.width)
    let viewports = Self.scrolledViewports(textHeight: whole.height, width: testCase.width)

    // In whole points, as a label reports it: summing fractional emoji lines run by run drifts
    // from the whole layout's sum in the eighth decimal on iOS.
    #expect(runs.height.rounded(.up) == whole.height.rounded(.up))
    for viewport in viewports {
      #expect(
        Probe.pixels(of: runs.runs, width: testCase.width, textHeight: whole.height, in: viewport)
          == Probe.pixels(of: whole, in: viewport),
        "scrolled to \(viewport.minY)")
    }
  }

  /// Most cases are laid out in several runs: drawing each text as one run would pass
  /// `aTextThatShowsEveryLineDrawsAsTheWholeTextWhereverItIsScrolled` too.
  @Test(timeLimitWhereSupported(minutes: 2))
  func mostTextsThatShowEveryLineAreLaidOutInRuns() async {
    var laidOutInRuns = 0
    for testCase in Self.scrolledCases {
      let runs = await Self.laidOutRuns(of: testCase.attributedText, width: testCase.width)
      if runs.runs.count > 1 { laidOutInRuns += 1 }
    }

    #expect(
      laidOutInRuns > Self.scrolledCases.count / 2,
      "only \(laidOutInRuns) of \(Self.scrolledCases.count) were laid out in runs")
  }

  /// Dots stacked below a letter hang below its line, into the next run's first line.
  static let dotsBelow = "x" + String(repeating: "\u{323}", count: 4) + " "

  /// How far below a run's top the viewport starts: inside the dots the run above hangs there.
  static let pointsBelowARunsTop: CGFloat = 2

  @Test(timeLimitWhereSupported(minutes: 1))
  func aViewportDrawsTheInkTheRunAboveHangsIntoIt() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText(Self.dotsBelow)))
    let width = Self.widths[1]
    let runs = NativeTextRuns(text: attributed, width: width, budget: .firstScreen)
    await runs.completion()
    let whole = NativeWholeTextReference(attributed, width: width)
    let secondRunTop = runs.runs.dropFirst().first?.top ?? 0
    let viewport = CGRect(
      x: 0, y: secondRunTop + Self.pointsBelowARunsTop, width: width, height: Self.viewportHeight)

    #expect(
      Probe.pixels(of: runs.runs, width: width, textHeight: whole.height, in: viewport)
        == Probe.pixels(of: whole, in: viewport))
  }

  /// Short lines, then words: the first runs are taller per UTF-16 unit than the rest.
  static let shortLinesThenWords = Corpus.longText("ab\n") + NativeHostStrings.megabyte(of: "word ")

  /// Until its last run is laid out the text's height is an estimate from the first runs, here
  /// taller than the whole text's.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aTextThatShowsEveryLineIsEstimatedFromItsFirstRuns() {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.shortLinesThenWords))
    let width = Self.widths[1]
    let whole = NativeWholeTextReference(attributed, width: width)

    let runs = NativeTextRuns(text: attributed, width: width, budget: .firstScreen)
    let estimated = runs.height
    let firstRuns = runs.runs
    runs.cancel()

    #expect((firstRuns.last?.end ?? 0) < attributed.length)
    #expect(estimated > whole.height)
  }

  /// Once its last run is laid out the text takes the whole text's height, and the owner hears
  /// of it once.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aTextThatShowsEveryLineTakesTheWholeTextsHeightOnceLaidOut() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.shortLinesThenWords))
    let width = Self.widths[1]
    let whole = NativeWholeTextReference(attributed, width: width)
    let runs = NativeTextRuns(text: attributed, width: width, budget: .firstScreen)
    var completions = 0
    runs.onComplete = { completions += 1 }

    await runs.completion()

    #expect(runs.size.height == whole.height.rounded(.up))
    #expect(runs.runs.last?.end == attributed.length)
    #expect(completions == 1)
  }

  /// A budget no layout fits in: the first batch after the first screen always overruns it.
  static let budgetNoLayoutFits = NativeTextRunsLayoutBudget.time(seconds: 1e-9)
  /// A budget every corpus text fits in on any host.
  static let budgetEveryCorpusTextFits = NativeTextRunsLayoutBudget.time(seconds: 60)

  /// A long text whose runs all fit in the budget takes its exact height at once and never
  /// refines it.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aLongTextThatFitsInItsBudgetTakesItsExactHeightAtOnce() {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("word ")))
    let width = Self.widths[1]
    let whole = NativeWholeTextReference(attributed, width: width)

    let runs = NativeTextRuns(
      text: attributed, width: width, budget: Self.budgetEveryCorpusTextFits)

    #expect(runs.heightStrategy == .exact)
    #expect(runs.isComplete)
    #expect(runs.size.height == whole.height.rounded(.up))
  }

  /// A long text whose layout overruns the budget is estimated from its first runs, then takes
  /// the whole text's height once, when the background layout ends.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aLongTextThatOverrunsItsBudgetIsEstimatedThenRefined() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Self.shortLinesThenWords))
    let width = Self.widths[1]
    let whole = NativeWholeTextReference(attributed, width: width)

    let runs = NativeTextRuns(text: attributed, width: width, budget: Self.budgetNoLayoutFits)
    let estimated = runs.height
    var refinements = 0
    runs.onComplete = { refinements += 1 }
    await runs.completion()

    #expect(runs.heightStrategy == .estimatedThenRefined)
    #expect(estimated != whole.height)
    #expect(runs.size.height == whole.height.rounded(.up))
    #expect(refinements == 1)
  }

  /// The budget moves runs between the main actor and the background but never changes them, so
  /// the pixels and height are the same.
  @Test(timeLimitWhereSupported(minutes: 2))
  func theBudgetChangesNoRun() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("word ")))
    let width = Self.widths[1]
    func laidOutRuns(budget: NativeTextRunsLayoutBudget) async -> [String] {
      let runs = NativeTextRuns(text: attributed, width: width, budget: budget)
      await runs.completion()
      return runs.runs.map { "\($0.shownCharacters) \($0.end) \($0.top) \($0.bottom)" }
    }

    let onTheMainActor = await laidOutRuns(budget: .wholeText)
    let inTheBackground = await laidOutRuns(budget: .firstScreen)

    #expect(onTheMainActor.count > 2)
    #expect(onTheMainActor == inTheBackground)
  }

  /// The half-frame budget takes another batch, four screens tall, only if the time the first
  /// screen took predicts it ends within the 8 ms.
  @Test func theHalfFrameBudgetTakesABatchPredictedToEndWithinIt() {
    let screen = NativeTextRuns.synchronousExtent
    let batchesPerScreen = NativeTextRuns.batchExtent / screen
    let halfFrameSeconds: TimeInterval = 0.008
    let screenSecondsThatFit = halfFrameSeconds / (1 + batchesPerScreen)
    let budget = NativeTextRunsLayoutBudget.halfFrame

    #expect(
      budget.allowsAnotherBatch(
        elapsedSeconds: screenSecondsThatFit, laidOutHeight: screen, spentBeforeSeconds: 0))
    #expect(
      !budget.allowsAnotherBatch(
        elapsedSeconds: screenSecondsThatFit * 2, laidOutHeight: screen, spentBeforeSeconds: 0))
  }

  /// The texts of one run-loop turn share the half frame: a batch that would fit alone does not
  /// once other texts spent the time it needs.
  @Test func theHalfFrameIsSharedByTheTextsOfOneTurn() {
    let screen = NativeTextRuns.synchronousExtent
    let batchesPerScreen = NativeTextRuns.batchExtent / screen
    let halfFrameSeconds: TimeInterval = 0.008
    let screenSecondsThatFit = halfFrameSeconds / (1 + batchesPerScreen)
    let spentByOtherTexts = halfFrameSeconds / 2

    #expect(
      !NativeTextRunsLayoutBudget.halfFrame.allowsAnotherBatch(
        elapsedSeconds: screenSecondsThatFit, laidOutHeight: screen,
        spentBeforeSeconds: spentByOtherTexts))
  }

  /// The time a turn's texts spent counts toward that turn only: the next starts from zero.
  @Test func theTimeTextsSpentStartsAgainInTheNextTurn() async {
    let spentSeconds: TimeInterval = 1

    NativeTextRunsLayoutTime.record(spentSeconds)
    let spentThisTurn = NativeTextRunsLayoutTime.spentSeconds
    await withCheckedContinuation { nextTurn in DispatchQueue.main.async { nextTurn.resume() } }

    #expect(spentThisTurn >= spentSeconds)
    #expect(NativeTextRunsLayoutTime.spentSeconds == 0)
  }

  /// A megabyte, then a quarter of it: the first frame's runs must not grow with the text.
  static let firstFrameLengths = [
    NativeHostStrings.megabyteLength, NativeHostStrings.megabyteLength / 4,
  ]

  /// One long Arabic word at the length that took TextKit 12 s laid out whole.
  static let longArabicWordUnits = 40_000

  /// The runs laid out before the first frame are the same for a text four times as long: the
  /// main actor's work does not grow with the text. Kotlin's `aMegabyteWordDrawsItsFirstFrameInTime`
  /// times it instead; a wall-clock budget fails on a loaded host.
  @Test(timeLimitWhereSupported(minutes: 2))
  func aLongTextThatShowsEveryLineLaysOutTheSameFirstRunsHoweverLongItIs() {
    let units = ["x", "word ", "ب", "א"]
    let width = Self.widths[1]
    var growing: [String] = []
    for unit in units {
      let firstRunEnds = Self.firstFrameLengths.map { length in
        let text = String(repeating: unit, count: length / unit.utf16.count)
        let runs = NativeTextRuns(
          text: Probe.attributedText(of: Corpus.snapshot(text)), width: width,
          budget: .firstScreen)
        runs.cancel()
        return runs.runs.map(\.end)
      }

      let shorterLength = Self.firstFrameLengths[1]
      if firstRunEnds[0] != firstRunEnds[1] || (firstRunEnds[0].last ?? 0) >= shorterLength {
        growing.append("\(unit): \(firstRunEnds.map { $0.last ?? 0 })")
      }
    }
    let arabicWord = String(repeating: "ب", count: Self.longArabicWordUnits)
    let arabicWordRuns = NativeTextRuns(
      text: Probe.attributedText(of: Corpus.snapshot(arabicWord)), width: width,
      budget: .firstScreen)
    arabicWordRuns.cancel()

    #expect(growing.isEmpty, "\(growing.joined(separator: "\n"))")
    #expect((arabicWordRuns.runs.last?.end ?? 0) < Self.longArabicWordUnits)
  }

  /// A long text with no line that wraps is as wide as its widest line, as Kotlin's `RcBasicText`
  /// shows it whole then (`rcTextChunks`' `wraps`); one that wraps is as wide as its box.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aTextThatShowsEveryLineIsAsWideAsKotlinShowsIt() async {
    let width = Self.widths[2]
    let shortLines = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("ab\n")))
    let words = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("word ")))
    let widestShortLine =
      Probe.lineFragments(of: shortLines, width: width).map(\.usedRect.width).max() ?? 0

    let shortLineRuns = NativeTextRuns(text: shortLines, width: width, budget: .firstScreen)
    let wordRuns = NativeTextRuns(text: words, width: width, budget: .firstScreen)
    await shortLineRuns.completion()
    await wordRuns.completion()

    #expect(shortLineRuns.size.width == widestShortLine.rounded(.up))
    #expect(wordRuns.size.width == width)
  }

  /// Tiles are counted in pixels, so a window moving to a display of another scale keeps them
  /// one run tall.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aNewDisplayScaleKeepsTilesOneRunTall() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("word ")))
    let width = Self.widths[1]
    let runs = NativeTextRuns(text: attributed, width: width, budget: .firstScreen)
    await runs.completion()
    let layer = NativeTextRunsLayer()
    layer.frame = CGRect(x: 0, y: 0, width: width, height: runs.height)
    layer.contentsScale = 1
    layer.show(runs.runs, width: width)
    let retinaScale: CGFloat = 2

    layer.contentsScale = retinaScale

    #expect(
      layer.tileSize
        == NativeTextRunsLayer.tileSize(width: width, runs: runs.runs, scale: retinaScale))
  }

  /// Tiles as wide as the text and as tall as a run: each run is laid out by at most the tiles
  /// it and its overhanging ink cross, not by every 256-pixel default tile.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aScreenOfTilesLaysEachRunOutAtMostThrice() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText("word ")))
    let width = Self.widths[1]
    let screenHeight: CGFloat = 844
    let displayScale: CGFloat = 3
    let runs = NativeTextRuns(text: attributed, width: width, budget: .firstScreen)
    await runs.completion()
    let overhang = runs.runs.map(\.tallestLine).max() ?? 0

    let tileHeight =
      NativeTextRunsLayer.tileSize(width: width, runs: runs.runs, scale: displayScale).height
      / displayScale
    let tileTops = stride(from: 0, to: screenHeight, by: tileHeight)
    let drawsPerRun = Dictionary(
      tileTops.flatMap { top in
        NativeTextRunsLayer.runs(
          runs.runs, inkingBand: top...(top + tileHeight), overhang: overhang
        ).map(\.end)
      }.map { ($0, 1) }, uniquingKeysWith: +)

    let mostDraws = 3
    #expect(runs.runs.count > 1)
    #expect(drawsPerRun.values.allSatisfy { $0 <= mostDraws }, "\(drawsPerRun)")
  }

  /// A scroll measures its text unbounded, then places it in a box of the measured height: the
  /// label then draws every line through its runs layer, and once the exact height arrives it asks
  /// its owner to lay out again and measures the whole text's height.
  @Test(timeLimitWhereSupported(minutes: 1))
  func aLabelAScrollMeasuresUnboundedDrawsEveryLineWhereverItIsScrolled() async {
    let snapshot = Corpus.snapshot(Corpus.longText("word "))
    let width = Self.widths[1]
    let label = Probe.makeLabel(snapshot, longTextLength: NativeVisibleTextPrefix.longTextLength)
    let whole = NativeWholeTextReference(Probe.attributedText(of: snapshot), width: width)
    let unbounded = CGSize(width: width, height: .infinity)
    _ = Probe.measuredSize(of: label, snapshot, in: unbounded)

    let settled = AsyncStream<Void> { settledSizes in
      label.onTextSizeSettled = { settledSizes.yield() }
    }
    // Ends early if the test is cancelled at its time limit.
    for await _ in settled { break }
    let measured = Probe.measuredSize(of: label, snapshot, in: unbounded)
    Probe.place(label, snapshot, in: CGRect(origin: .zero, size: measured))

    #expect(measured.height == whole.height.rounded(.up))
    #expect(Probe.shownUnits(of: label) == 0)
    #expect(Probe.accessibilityText(of: label) == snapshot.value)
    let runsLayer = label.runsLayer
    #expect(runsLayer?.frame.height == measured.height)
    for viewport in Self.scrolledViewports(textHeight: whole.height, width: width) {
      #expect(
        runsLayer.map { Probe.pixels(of: $0, in: viewport) }
          == Probe.pixels(of: whole, in: viewport),
        "scrolled to \(viewport.minY)")
    }
  }
}
