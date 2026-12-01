import CoreGraphics
import CoreText
import Foundation
import RcNativePlayerCore
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerUIKit

/// A text label that lays out only the visible prefix of a long text (`NativeVisibleTextPrefix`)
/// draws what the same label draws with the whole text, the reference here. Ports Kotlin's
/// `RcLongTextTest`; every text may be cut, as there.
@MainActor @Suite(.serialized) struct NativeLongTextTests {
  typealias Corpus = NativeLongTextCorpus
  typealias Probe = NativeTextLabelProbe

  /// Every text longer than one UTF-16 unit may be cut; the label still shows a non-empty head
  /// before its first layout, as it does under the production threshold.
  static let cutsEveryText = 1
  /// No text is cut: the label lays out the whole text, as before the cut existed.
  static let cutsNoText = Int.max

  /// Whether a cut label drew a case as the whole text draws, and whether it cut the text.
  struct CutTextComparison {
    let drawsTheSame: Bool
    let wasCut: Bool
  }

  static func drawsTheWhole(
    _ wholeText: String, style: Corpus.Style = Corpus.defaultStyle,
    limit: Corpus.LineLimit = Corpus.unlimited, in box: CGSize
  ) -> CutTextComparison {
    let reference = Probe.draw(
      Corpus.snapshot(wholeText, style: style, limit: limit), in: box, longTextLength: cutsNoText)
    let candidate = Probe.draw(
      Corpus.snapshot(wholeText, style: style, limit: limit), in: box, longTextLength: cutsEveryText
    )
    return CutTextComparison(
      drawsTheSame: candidate.pixels == reference.pixels,
      wasCut: candidate.shownUnits < wholeText.utf16.count)
  }

  // Kotlin: aCutTextDrawsWhatTheWholeTextDraws, one case at a time.
  @Test(timeLimitWhereSupported(minutes: 1), arguments: Corpus.cases)
  func aCutTextDrawsWhatTheWholeTextDraws(_ testCase: Corpus.Case) {
    let comparison = Self.drawsTheWhole(
      testCase.wholeText, style: testCase.style, limit: testCase.limit, in: testCase.box)

    #expect(comparison.drawsTheSame)
  }

  /// Whether a label cutting every text lays out less than the whole of `testCase`.
  static func isCut(_ testCase: Corpus.Case) -> Bool {
    let shownUnits = Probe.laidOutUnits(
      Corpus.snapshot(testCase.wholeText, style: testCase.style, limit: testCase.limit),
      in: testCase.box, longTextLength: cutsEveryText)
    return shownUnits < testCase.wholeText.utf16.count
  }

  /// The UTF-16 units CoreText resolves directions in at once: on a line of 12,000 Arabic letters
  /// it reports no right-to-left run, on one of 10,001 it does.
  nonisolated static let directionPieceUnits = 4_096

  /// Whether CoreText lays any of `text` out right to left, as Kotlin's `isRightToLeft` finds an R
  /// or AL char.
  nonisolated static func hasRightToLeftRun(_ text: String) -> Bool {
    let whole = text as NSString
    return stride(from: 0, to: whole.length, by: directionPieceUnits).contains { start in
      let piece = whole.rangeOfComposedCharacterSequences(
        for: NSRange(location: start, length: min(directionPieceUnits, whole.length - start)))
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: whole.substring(with: piece)))
      let glyphRuns = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
      return glyphRuns.contains { CTRunGetStatus($0).contains(.rightToLeft) }
    }
  }

  /// The corpus texts with a right-to-left run.
  nonisolated static let rightToLeftTexts = Corpus.texts.filter { hasRightToLeftRun($0.wholeText) }

  /// Kotlin: the cut counts of aCutTextDrawsWhatTheWholeTextDraws, setting by setting. Most texts
  /// are cut, and most right-to-left ones: comparing each whole text with itself would pass that
  /// test too.
  @Test(timeLimitWhereSupported(minutes: 1), arguments: Corpus.settings)
  func mostTextsAreCut(in setting: Corpus.Setting) {
    let cutTexts = Corpus.texts.filter { Self.isCut(Corpus.Case(text: $0, setting: setting)) }
    let cutTextNames = Set(cutTexts.map(\.name))
    let cutRightToLeftTexts = Self.rightToLeftTexts.filter { cutTextNames.contains($0.name) }

    #expect(
      cutTexts.count > Corpus.texts.count / 2,
      "only \(cutTexts.count) of \(Corpus.texts.count) were cut")
    #expect(
      cutRightToLeftTexts.count > Self.rightToLeftTexts.count / 2,
      "only \(cutRightToLeftTexts.count) of \(Self.rightToLeftTexts.count) right-to-left texts were cut")
  }

  /// UILabel and NSTextField shape a string only up to
  /// ``NativeVisibleTextPrefix/stringDrawingShapedLength`` UTF-16 units, so a cut prefix of a
  /// longer text must be longer than that to draw as the whole text does.
  @Test func stringDrawingShapesATextUpToItsLimitOnly() {
    let arabic = Corpus.longText("ب") as NSString
    let limit = NativeVisibleTextPrefix.stringDrawingShapedLength
    func drawn(units: Int) -> Data {
      Probe.draw(
        Corpus.snapshot(arabic.substring(to: units)), in: Self.smallBox,
        longTextLength: Self.cutsNoText
      ).pixels
    }

    let shaped = drawn(units: limit)
    let unshaped = drawn(units: limit + 1)
    let whole = drawn(units: arabic.length)

    #expect(shaped != unshaped)
    #expect(unshaped == whole)
  }

  /// The width of the box the first prefix is laid out in.
  static let prefixBoxWidth: CGFloat = 200
  /// Short words before a long one, so the prefix's last line breaks inside the long word.
  static let shortWords = 500
  /// Far enough into a line for an `x`'s ink to show.
  static let glyphTop: CGFloat = 10
  /// The prefix's last lines Kotlin's `RC_UNSETTLED_PREFIX_LINES` counts as breaking where the
  /// prefix ends.
  static let linesThePrefixEndMayBreak = 2

  /// Kotlin: aPrefixWhoseLastLinesShowIsNotTaken. A prefix whose unsettled last lines show in
  /// the box is not taken: they break where the prefix ends, not where the whole text does. The
  /// texts are shaped whole, so the label draws exactly the prefix it laid out.
  @Test func aPrefixWhoseLastLinesShowIsNotTaken() {
    let shapedUnits = NativeVisibleTextPrefix.stringDrawingShapedLength
    let shortWordsText = String(repeating: "w ", count: Self.shortWords)
    let texts = [
      String(repeating: "x", count: shapedUnits),
      shortWordsText + String(repeating: "y", count: shapedUnits - shortWordsText.utf16.count),
    ]
    for text in texts {
      let firstPrefix = String(
        decoding: Array(text.utf16.prefix(NativeVisibleTextPrefix.firstPrefixLength)),
        as: UTF16.self)
      let prefixLineTops = Probe.lineTops(
        of: Corpus.snapshot(firstPrefix), width: Self.prefixBoxWidth)

      for shown in 1...Self.linesThePrefixEndMayBreak {
        let boxHeight = prefixLineTops[prefixLineTops.count - shown] + Self.glyphTop
        let box = CGSize(width: Self.prefixBoxWidth, height: boxHeight)
        let comparison = Self.drawsTheWhole(text, in: box)

        #expect(
          comparison.drawsTheSame,
          "\(text.prefix(4)): the box shows the prefix's line \(-shown), drawn otherwise")
        // Cut, or the whole text would only be compared with itself.
        #expect(comparison.wasCut)
      }
    }
  }

  nonisolated static let smallBox = CGSize(width: 100, height: 100)
  /// As wide as ``smallBox``, tall enough to show more lines than it.
  nonisolated static let tallBox = CGSize(width: 100, height: 4_000)

  /// Kotlin: theSemanticsHoldTheWholeText. VoiceOver reads the whole text, not the part laid out.
  @Test func accessibilityHoldsTheWholeText() {
    let text = Corpus.longText("word ")

    let drawn = Probe.draw(
      Corpus.snapshot(text), in: Self.smallBox, longTextLength: Self.cutsEveryText)

    #expect(drawn.shownUnits < text.utf16.count)
    #expect(drawn.accessibilityText == text)
  }

  /// Words, and short lines whose head is narrower than the box while a later line is not.
  nonisolated static let measuredTexts = [
    Corpus.longText("word "),
    Corpus.longText("ab\n") + String(repeating: "x ", count: Corpus.longLineWords),
  ]

  /// Kotlin: anIntrinsicParentGetsTheWholeTextsSize. A cut text measures as the whole text does,
  /// up to the box: a parent sizes it as it would the whole text.
  @Test(arguments: measuredTexts, [Self.smallBox, Self.tallBox])
  func aCutTextMeasuresAsTheWholeTextInTheBox(_ wholeText: String, _ box: CGSize) {
    let text = Corpus.snapshot(wholeText)

    let reference = Probe.measuredSize(text, in: box, longTextLength: Self.cutsNoText)
    let candidate = Probe.measuredSize(text, in: box, longTextLength: Self.cutsEveryText)

    #expect(candidate.width == reference.width)
    #expect(min(candidate.height, box.height) == min(reference.height, box.height))
  }

  /// In a box of unbounded height (a scroll, or overflow that shows past the box) a text is
  /// cut at its line cap only, and with no cap laid out whole, as Kotlin's search stops on the
  /// cap alone there.
  @Test(arguments: [3, 0])
  func anUnboundedBoxCutsATextAtItsLineCapOnly(_ lineCap: Int) {
    let text = NSAttributedString(string: Corpus.longText("word "))

    let shown = NativeVisibleTextPrefix.length(
      of: text, width: Self.smallBox.width, height: .infinity, maximumLines: lineCap,
      lineBreakMode: .byTruncatingTail, longTextLength: Self.cutsEveryText)

    let noCap = 0
    #expect((shown < text.length) == (lineCap != noCap), "\(shown) of \(text.length)")
  }

  /// A paragraph takes its direction from its first letter, so a prefix of digits alone would
  /// draw left to right what the whole Arabic paragraph draws right to left.
  @Test func aCutTextTakesItsParagraphsFirstLetter() {
    // Numbers of three lengths, which a right-to-left paragraph lays out in the other order.
    let numbers = "1 22 333 "
    let arabicWord = "كتاب "
    // Past the first prefix, so a cut there would hold no letter.
    let numbersFirst = String(
      repeating: numbers,
      count: NativeVisibleTextPrefix.firstPrefixLength / numbers.utf16.count + 1)
    // Shaped whole, so the whole text draws right to left.
    let arabicUnits = NativeVisibleTextPrefix.stringDrawingShapedLength - numbersFirst.utf16.count
    let digitsThenArabic =
      numbersFirst
      + String(repeating: arabicWord, count: arabicUnits / arabicWord.utf16.count)

    let comparison = Self.drawsTheWhole(digitsThenArabic, in: Self.smallBox)

    #expect(comparison.drawsTheSame)
    #expect(comparison.wasCut)
  }

  /// Kotlin: aCutTextInAResizedBoxDrawsWhatTheWholeTextDraws.
  @Test func aCutTextInAResizedBoxDrawsWhatTheWholeTextDraws() {
    let text = Corpus.longText("word ")

    let reference = Probe.draw(
      Corpus.snapshot(text), in: Self.tallBox, longTextLength: Self.cutsNoText)
    let candidate = Probe.draw(
      Corpus.snapshot(text), in: Self.tallBox, longTextLength: Self.cutsEveryText,
      earlierBoxes: [Self.smallBox])

    #expect(candidate.pixels == reference.pixels)
  }
}

/// A megabyte host string costs one label what its box shows, not a megabyte of TextKit layout:
/// the units it lays out and draws are bounded whatever the text's length, unlike a wall clock.
@MainActor @Suite(.serialized) struct NativeLongTextWorkTests {
  /// One word, words, a precomposed accent, and Arabic and Hebrew letters, each a megabyte.
  nonisolated static let megabyteUnits = ["m", "word ", "\u{E9}", "ب", "א"]

  /// The box of Kotlin's `aMegabyteWordLaysOutInTime`.
  static let box = CGSize(width: 200, height: 200)

  /// A box as wide whose height is unbounded, as in a scroll.
  static let unboundedBox = CGSize(width: box.width, height: .infinity)

  /// The most a label lays out for ``box``: it shows under a thousand units, so the first or
  /// second prefix tried fills it, and Apple string drawing shapes 10,240 units at most.
  static let mostUnitsLaidOut = NativeVisibleTextPrefix.longTextLength

  /// Where a label shows the text: a box, or first a box of unbounded height that stops the text
  /// at its line cap and then the box.
  nonisolated enum Site: CaseIterable {
    case box
    case unboundedHeightWithALineCap
  }

  /// Ten minutes, as the suites that share the main actor allow: a whole megabyte takes longer.
  @Test(timeLimitWhereSupported(minutes: 10), arguments: megabyteUnits, Site.allCases)
  func aMegabyteHostStringLaysOutOnlyWhatItsBoxShows(_ unit: String, _ site: Site) {
    let megabyte = String(repeating: unit, count: NativeHostStrings.megabyteLength / unit.count)
    let text =
      switch site {
      case .box: NativeLongTextCorpus.snapshot(megabyte)
      case .unboundedHeightWithALineCap:
        NativeLongTextCorpus.snapshot(megabyte, limit: NativeLongTextCorpus.ellipsizedAtTwoLines)
      }
    let earlierBoxes = site == .box ? [] : [Self.unboundedBox]

    let drawn = NativeTextLabelProbe.draw(
      text, in: Self.box, longTextLength: NativeVisibleTextPrefix.longTextLength,
      earlierBoxes: earlierBoxes)

    #expect(drawn.shownUnits <= Self.mostUnitsLaidOut, "\(unit): \(drawn.shownUnits)")
  }
}

#if canImport(AppKit) && !canImport(UIKit)
  /// The AppKit label keeps each box's measurement, as the UIKit label does, until its text, font
  /// or line limit changes.
  @MainActor @Suite struct NativeMacTextMeasurementCacheTests {
    typealias Corpus = NativeLongTextCorpus
    typealias Probe = NativeTextLabelProbe

    static let box = CGSize(width: 100, height: 100)
    /// Ellipsized with no line cap: a clipped text ignores its cap, as on AndroidX.
    nonisolated static let ellipsized = Corpus.limits[1]
    nonisolated static let sentence = "The quick brown fox jumps over the lazy dog"
    nonisolated static let words = Corpus.snapshot(sentence, limit: ellipsized)
    nonisolated static let fewerWords = Corpus.snapshot("The quick brown fox", limit: ellipsized)
    nonisolated static let biggerWords = Corpus.snapshot(
      sentence, style: Corpus.styles[2], limit: ellipsized)
    /// ``words`` cut at two of the lines they take in ``box``.
    nonisolated static let wordsOnTwoLines = Corpus.snapshot(
      sentence, limit: Corpus.ellipsizedAtTwoLines)

    static func measured(_ text: NativeSwiftTextSnapshot, by label: Probe.Label) -> CGSize {
      label.measured(text, maxWidth: box.width, maxHeight: box.height)
    }

    @Test func aLabelMeasuredTwiceInOneBoxLaysItsTextOutOnce() {
      let label = Probe.makeLabel(
        Self.words, longTextLength: NativeVisibleTextPrefix.longTextLength)

      let first = Self.measured(Self.words, by: label)
      let second = Self.measured(Self.words, by: label)

      #expect(first == second)
      #expect(label.prefixLayoutCount == 1)
    }

    /// A new text, a new font or a new line limit measures as a fresh label does.
    @Test(arguments: [fewerWords, biggerWords, wordsOnTwoLines])
    func aChangedTextMeasuresAsAFreshLabel(_ changed: NativeSwiftTextSnapshot) {
      let production = NativeVisibleTextPrefix.longTextLength
      let label = Probe.makeLabel(Self.words, longTextLength: production)
      let before = Self.measured(Self.words, by: label)

      label.configure(changed, fontNames: [:], conformanceFontName: nil, textColor: .black)
      let after = Self.measured(changed, by: label)
      let fresh = Self.measured(changed, by: Probe.makeLabel(changed, longTextLength: production))

      #expect(after == fresh)
      #expect(after != before)
    }
  }
#endif
