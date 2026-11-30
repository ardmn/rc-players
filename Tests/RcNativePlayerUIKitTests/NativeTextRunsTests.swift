import CoreGraphics
import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

/// A long text whose every line shows is laid out in runs (`NativeTextRuns`) and drawn tile by
/// tile (`NativeTextRunsLayer`); it must draw what TextKit draws of the whole text, wherever it is
/// scrolled to. Ports Kotlin's `aTextThatShowsEveryLineBreaksItsLinesAsTheWholeText`.
@MainActor @Suite(.serialized) struct NativeTextRunsTests {
  typealias Corpus = NativeLongTextCorpus
  typealias Probe = NativeTextLabelProbe

  /// The corpus, plus paragraphs that change direction, so a run may start in either.
  static let texts =
    Corpus.texts + [
      ("left to right, then Arabic", Corpus.longText("Abc كتاب ")),
      ("Arabic, then left to right", Corpus.longText("كتاب Abc ")),
    ]

  /// Narrower than a word, a phone column, and a wide column.
  static let widths: [CGFloat] = [37, 200, 400]
  /// The height of the band a scrolled viewport shows.
  static let viewportHeight: CGFloat = 200

  /// The whole text as one run: TextKit's layout of all of it, the reference.
  static func wholeTextRun(_ text: NSAttributedString, width: CGFloat) -> NativeTextRun {
    let stack = NativeTextRunStack(text: text, width: width)
    let used = stack.manager.usedRect(for: stack.container)
    return NativeTextRun(
      laidOutText: text, shownCharacters: NSRange(location: 0, length: text.length),
      laidOutTop: 0, top: 0, bottom: used.maxY, tallestLine: used.height, end: text.length)
  }

  /// The viewports at the text's top, a third of the way down, and its end: none mirrors
  /// another, so a band read upside down cannot match.
  static func scrolledViewports(textHeight: CGFloat, width: CGFloat) -> [CGRect] {
    let lastTop = max(textHeight - viewportHeight, 0)
    return [0, (lastTop / 3).rounded(), lastTop].map {
      CGRect(x: 0, y: $0, width: width, height: viewportHeight)
    }
  }

  @Test(.timeLimit(.minutes(10)))
  func aTextThatShowsEveryLineDrawsAsTheWholeTextWhereverItIsScrolled() async {
    var differing: [String] = []
    var laidOutInRuns = 0
    var cases = 0
    for text in Self.texts {
      for style in Corpus.styles {
        let attributed = Probe.attributedText(of: Corpus.snapshot(text.wholeText, style: style))
        for width in Self.widths {
          let runs = NativeTextRuns(text: attributed, width: width)
          await runs.completion()
          let whole = Self.wholeTextRun(attributed, width: width)
          cases += 1
          if runs.runs.count > 1 { laidOutInRuns += 1 }

          let label = "\(text.name), \(style.name), \(width) wide"
          // In whole points, as a label reports it: summing fractional emoji lines run by run
          // drifts from the whole layout's sum in the eighth decimal on iOS.
          if runs.height.rounded(.up) != whole.bottom.rounded(.up) {
            differing.append("\(label): height \(runs.height), whole \(whole.bottom)")
          }
          for viewport in Self.scrolledViewports(textHeight: whole.bottom, width: width)
          where Probe.pixels(of: runs.runs, width: width, textHeight: whole.bottom, in: viewport)
            != Probe.pixels(of: [whole], width: width, textHeight: whole.bottom, in: viewport)
          {
            differing.append("\(label): scrolled to \(viewport.minY)")
          }
        }
      }
    }

    #expect(
      differing.isEmpty,
      "\(differing.count) differ:\n\(differing.prefix(20).joined(separator: "\n"))")
    // Most are cut into runs: a check that drew the whole text as one run would pass too.
    #expect(laidOutInRuns > cases / 2, "only \(laidOutInRuns) of \(cases) were laid out in runs")
  }

  /// Dots stacked below a letter hang below its line, into the next run's first line.
  static let dotsBelow = "x" + String(repeating: "\u{323}", count: 4) + " "

  /// How far below a run's top the viewport starts: inside the dots the run above hangs there.
  static let pointsBelowARunsTop: CGFloat = 2

  @Test(.timeLimit(.minutes(1)))
  func aViewportDrawsTheInkTheRunAboveHangsIntoIt() async {
    let attributed = Probe.attributedText(of: Corpus.snapshot(Corpus.longText(Self.dotsBelow)))
    let width = Self.widths[1]
    let runs = NativeTextRuns(text: attributed, width: width)
    await runs.completion()
    let whole = Self.wholeTextRun(attributed, width: width)
    let secondRunTop = runs.runs.dropFirst().first?.top ?? 0
    let viewport = CGRect(
      x: 0, y: secondRunTop + Self.pointsBelowARunsTop, width: width, height: Self.viewportHeight)

    #expect(
      Probe.pixels(of: runs.runs, width: width, textHeight: whole.bottom, in: viewport)
        == Probe.pixels(of: [whole], width: width, textHeight: whole.bottom, in: viewport))
  }

  /// The height before the background layout ends is the first runs' height per UTF-16 unit
  /// times the text's length; afterwards it is exact, and the owner hears of the change.
  @Test(.timeLimit(.minutes(1)))
  func aTextThatShowsEveryLineIsEstimatedThenExact() async {
    // Short lines first, then words: the first runs are taller per unit than the rest.
    let shortLinesThenWords = Corpus.longText("ab\n") + Self.megabyte("word ")
    let attributed = Probe.attributedText(of: Corpus.snapshot(shortLinesThenWords))
    let width = Self.widths[1]
    let runs = NativeTextRuns(text: attributed, width: width)
    var completions = 0
    runs.onComplete = { completions += 1 }
    let firstRuns = runs.runs
    let firstHeight = firstRuns.last?.bottom ?? 0
    let firstUnits = CGFloat(firstRuns.last?.end ?? 0)
    let estimated = runs.height

    await runs.completion()

    #expect(!firstRuns.isEmpty && firstRuns.count < runs.runs.count)
    #expect(
      estimated == firstHeight + firstHeight / firstUnits
        * (CGFloat(attributed.length) - firstUnits))
    #expect(runs.height == runs.runs.last?.bottom)
    #expect(runs.height < estimated)
    #expect(runs.runs.last?.end == attributed.length)
    #expect(completions == 1)
  }

  static let megabyteUnits = 1 << 20

  /// `unit` repeated to about a megabyte of UTF-16 units.
  static func megabyte(_ unit: String) -> String {
    String(repeating: unit, count: megabyteUnits / unit.utf16.count)
  }

  /// A first frame: its runs, and a viewport's pixels drawn from them.
  static let firstFrameBudgetSeconds = 0.1

  /// One long Arabic word at the length that took TextKit 12 s laid out whole.
  static let longArabicWordUnits = 40_000

  @Test(.timeLimit(.minutes(2)))
  func aLongTextThatShowsEveryLineDrawsItsFirstFrameInTime() {
    let texts = [
      ("megabyte of x", Self.megabyte("x")),
      ("megabyte of words", Self.megabyte("word ")),
      ("megabyte Arabic word", Self.megabyte("ب")),
      ("megabyte Hebrew word", Self.megabyte("א")),
      ("40K Arabic word", String(repeating: "ب", count: Self.longArabicWordUnits)),
    ]
    let width = Self.widths[1]
    var slow: [String] = []
    for (name, text) in texts {
      let attributed = Probe.attributedText(of: Corpus.snapshot(text))
      let started = Date()

      let runs = NativeTextRuns(text: attributed, width: width)
      _ = Probe.pixels(
        of: runs.runs, width: width, textHeight: runs.height,
        in: CGRect(x: 0, y: 0, width: width, height: Self.viewportHeight))

      let seconds = Date().timeIntervalSince(started)
      runs.cancel()
      if seconds > Self.firstFrameBudgetSeconds { slow.append("\(name): \(seconds) s") }
    }

    #expect(slow.isEmpty, "\(slow.joined(separator: "\n"))")
  }

  /// A scroll measures its text unbounded, then places it in a box of the measured height: the
  /// label then draws every line through its runs layer, and once the exact height arrives it asks
  /// its owner to lay out again and measures the whole text's height.
  @Test(.timeLimit(.minutes(1)))
  func aLabelAScrollMeasuresUnboundedDrawsEveryLineWhereverItIsScrolled() async {
    let snapshot = Corpus.snapshot(Corpus.longText("word "))
    let width = Self.widths[1]
    let label = Probe.makeLabel(snapshot, longTextLength: NativeVisibleTextPrefix.longTextLength)
    let whole = Self.wholeTextRun(Probe.attributedText(of: snapshot), width: width)
    let unbounded = CGSize(width: width, height: .infinity)
    _ = Probe.measuredSize(of: label, snapshot, in: unbounded)

    let settled = AsyncStream<Void> { settledSizes in
      label.onTextSizeSettled = { settledSizes.yield() }
    }
    // Ends early if the test is cancelled at its time limit.
    for await _ in settled { break }
    let measured = Probe.measuredSize(of: label, snapshot, in: unbounded)
    Probe.place(label, snapshot, in: CGRect(origin: .zero, size: measured))

    #expect(measured.height == whole.bottom.rounded(.up))
    #expect(Probe.shownUnits(of: label) == 0)
    #expect(Probe.accessibilityText(of: label) == snapshot.value)
    let runsLayer = label.runsLayer
    #expect(runsLayer?.frame.height == measured.height)
    for viewport in Self.scrolledViewports(textHeight: whole.bottom, width: width) {
      #expect(
        runsLayer.map { Probe.pixels(of: $0, in: viewport) }
          == Probe.pixels(of: [whole], width: width, textHeight: whole.bottom, in: viewport),
        "scrolled to \(viewport.minY)")
    }
  }
}
