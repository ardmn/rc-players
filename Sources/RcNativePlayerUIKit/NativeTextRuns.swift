import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

// Ported from rc-players' Kotlin `rcTextChunks` and `rcLaidOutAfterContext`
// (https://github.com/ardmn/rc-players/blob/0dcd1e19c10f520b4855c92e6e1ba2003d88b33e/rc-player/compose/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/compose/RcLongText.kt#L408-L502),
// this project's own Apache 2.0 code. TextKit 2 lays a paragraph out whole even in a viewport, so
// one long paragraph is cut into runs here.

/// A run of a long text's whole lines, laid out after a few lines before it and drawn alone.
///
/// Immutable: a tile of ``NativeTextRunsLayer`` draws it on a background thread.
struct NativeTextRun: @unchecked Sendable {
  /// The run's context lines, then its own lines and the unsettled ones after them.
  let laidOutText: NSAttributedString
  /// The run's own lines in `laidOutText`.
  let shownCharacters: NSRange
  /// Where `laidOutText`'s layout puts the run's first line's top.
  let laidOutTop: CGFloat
  /// Where the run's first line's top is in the whole text.
  let top: CGFloat
  /// Where the next run's first line's top is; for the last run, the whole text's bottom.
  let bottom: CGFloat
  /// The tallest of the run's lines, the furthest its ink may reach into a neighbour.
  let tallestLine: CGFloat
  /// The widest of the run's lines' used widths.
  let widestLine: CGFloat
  /// Whether a line of the run breaks inside a paragraph rather than at its end.
  let wraps: Bool
  /// The UTF-16 offset in the whole text past the run's last line.
  let end: Int
}

/// Lays a long text out in ``NativeTextRun``s: pure functions of the text, its width and where
/// the previous run ended, so a background task can call them.
enum NativeTextRunLayout {
  /// The UTF-16 units each run is first laid out from, beyond its context.
  static let runLength = 1_024

  /// The lines before a run its layout starts from, so the run's first character is shaped
  /// with its neighbours (Arabic joining), as the whole text shapes it.
  static let contextLines = 3

  /// The text and width every run is laid out at.
  struct Input: @unchecked Sendable {
    /// An immutable copy of the whole text.
    let text: NSAttributedString
    /// `text`'s characters, bridged once.
    let string: NSString
    let width: CGFloat

    init(text: NSAttributedString, width: CGFloat) {
      self.text = text.copy() as? NSAttributedString ?? NSAttributedString(attributedString: text)
      string = self.text.string as NSString
      self.width = width
    }
  }

  /// Where the next run starts.
  struct Position: Sendable {
    /// The starts of up to ``contextLines`` lines before the run, in UTF-16 units.
    var contextLineStarts: [Int]
    /// The start of the run's first line.
    var runStart: Int
    /// The run's first line's top in the whole text; nil for the first run, which keeps its own.
    var top: CGFloat?
    /// The paragraph the first of `contextLineStarts`, or `runStart`, is in.
    var paragraph: Paragraph

    /// Where the first run of `input` starts.
    static func textStart(of input: Input) -> Position {
      Position(
        contextLineStarts: [], runStart: 0, top: nil,
        paragraph: Paragraph(start: 0, direction: direction(ofParagraphAt: 0, in: input.string)))
    }
  }

  /// A paragraph's start, and the direction its first letter gives it: a run laid out from inside
  /// it keeps that direction rather than taking its own first letter's.
  struct Paragraph: Sendable {
    let start: Int
    let direction: NSWritingDirection
  }

  /// The characters that end a paragraph, as TextKit breaks paragraphs.
  private static let paragraphSeparators = CharacterSet(charactersIn: "\n\r\u{85}\u{2029}")

  /// Runs laid out from one position, and where the next run starts, nil after the last.
  struct Batch: @unchecked Sendable {
    var runs: [NativeTextRun] = []
    var next: Position?
  }

  /// The runs of `input` from `position` until one ends below `bottom` or the text ends.
  static func runs(of input: Input, from position: Position, until bottom: CGFloat) -> Batch {
    var batch = Batch(next: position)
    while let next = batch.next {
      let laidOut = run(of: input, from: next)
      batch.runs.append(laidOut.run)
      batch.next = laidOut.next
      // A cancelled background task stops at the run it is laying out.
      if laidOut.run.bottom >= bottom || Task.isCancelled { break }
    }
    return batch
  }

  /// One run from `position`, laid out from ``runLength`` units on, more where those settle no
  /// line: its last ``NativeVisibleTextPrefix/unsettledLines`` lines may break differently once
  /// the text goes on, so the next run starts with them.
  private static func run(of input: Input, from position: Position) -> (
    run: NativeTextRun, next: Position?
  ) {
    let whole = input.string
    var length = runLength
    while true {
      let end = NativeVisibleTextPrefix.headLength(of: whole, units: position.runStart + length)
      let isLast = end >= whole.length
      let laidOut = laidOutAfterContext(input, position: position, end: end)
      let lines = laidOut.lines
      let firstShown = laidOut.firstShownLine
      let endShown = isLast ? lines.count : lines.count - NativeVisibleTextPrefix.unsettledLines
      guard endShown > firstShown else {
        length *= NativeVisibleTextPrefix.prefixGrowth
        continue
      }
      let shown = lines[firstShown..<endShown]
      let laidOutTop = lines[firstShown].usedRect.minY
      let top = position.top ?? laidOutTop
      let shownEnd = isLast ? whole.length : laidOut.start + lines[endShown].characters.location
      // The last run ends where the whole text's used rectangle does, trailing line break included.
      let laidOutBottom = isLast ? laidOut.usedBottom : lines[endShown].usedRect.minY
      let run = NativeTextRun(
        laidOutText: laidOut.text,
        shownCharacters: NSRange(
          location: shown.first?.characters.location ?? 0,
          length: shownEnd - laidOut.start - (shown.first?.characters.location ?? 0)),
        laidOutTop: laidOutTop, top: top, bottom: top + laidOutBottom - laidOutTop,
        tallestLine: shown.map(\.usedRect.height).max() ?? 0,
        widestLine: shown.map(\.usedRect.width).max() ?? 0,
        wraps: shown.contains { $0.wraps }, end: shownEnd)
      let next =
        isLast
        ? nil
        : Position(
          contextLineStarts: lines[max(firstShown, endShown - contextLines)..<endShown].map {
            laidOut.start + $0.characters.location
          },
          runStart: shownEnd, top: run.bottom,
          paragraph: paragraph(
            containing: laidOut.start
              + lines[max(firstShown, endShown - contextLines)].characters.location,
            searchingFrom: laidOut.start, in: laidOut.paragraph, of: whole))
      return (run: run, next: next)
    }
  }

  /// A run's laid-out text, from `start` in the whole text, whose line `firstShownLine` starts
  /// the run.
  private struct ContextLayout {
    let text: NSAttributedString
    let start: Int
    /// The paragraph `start` is in.
    let paragraph: Paragraph
    let lines: [NativeTextRunStack.Line]
    let usedBottom: CGFloat
    let firstShownLine: Int
  }

  /// The text from `position.runStart` to `end`, laid out after as many context lines as keep
  /// its first line where the whole text starts it.
  private static func laidOutAfterContext(_ input: Input, position: Position, end: Int)
    -> ContextLayout
  {
    let lineStarts = position.contextLineStarts + [position.runStart]
    let whole = input.string
    for contextLineCount in stride(from: lineStarts.count - 1, through: 0, by: -1) {
      let start = lineStarts[lineStarts.count - 1 - contextLineCount]
      let paragraph = paragraph(
        containing: start, searchingFrom: lineStarts[0], in: position.paragraph, of: whole)
      let text = directed(
        input.text.attributedSubstring(from: NSRange(location: start, length: end - start)),
        inParagraph: paragraph, from: start)
      let stack = NativeTextRunStack(text: text, width: input.width)
      let lines = stack.lines()
      let keepsTheBreaks =
        contextLineCount < lines.count
        && (0...contextLineCount).allSatisfy { line in
          start + lines[line].characters.location
            == lineStarts[lineStarts.count - 1 - contextLineCount + line]
        }
      if keepsTheBreaks || contextLineCount == 0 {
        return ContextLayout(
          text: text, start: start, paragraph: paragraph, lines: lines,
          usedBottom: stack.manager.usedRect(for: stack.container).maxY,
          firstShownLine: contextLineCount)
      }
    }
    preconditionFailure("a layout without context lines is always kept")
  }

  /// The paragraph `index` is in: `known`, the one `searchStart` is in, or one that starts after
  /// a separator between them. Only that span is searched, so each run costs its own length.
  private static func paragraph(
    containing index: Int, searchingFrom searchStart: Int, in known: Paragraph,
    of whole: NSString
  ) -> Paragraph {
    let separator = whole.rangeOfCharacter(
      from: paragraphSeparators, options: .backwards,
      range: NSRange(location: searchStart, length: index - searchStart))
    guard separator.location != NSNotFound else { return known }

    let start = NSMaxRange(separator)
    return Paragraph(start: start, direction: direction(ofParagraphAt: start, in: whole))
  }

  /// The direction of the paragraph at `start`: its first letter's, natural with no letter.
  private static func direction(ofParagraphAt start: Int, in whole: NSString) -> NSWritingDirection
  {
    let rest = NSRange(location: start, length: whole.length - start)
    let separator = whole.rangeOfCharacter(from: paragraphSeparators, range: rest)
    let end = separator.location == NSNotFound ? whole.length : separator.location
    let letter = whole.rangeOfCharacter(
      from: .letters, range: NSRange(location: start, length: end - start))
    guard letter.location != NSNotFound else { return .natural }

    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: whole.substring(with: whole.rangeOfComposedCharacterSequence(at: letter.location))
      ))
    let glyphRuns = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    let isRightToLeft = glyphRuns.contains { CTRunGetStatus($0).contains(.rightToLeft) }
    return isRightToLeft ? .rightToLeft : .leftToRight
  }

  /// `text`, which starts at `start` in `paragraph`, with that paragraph's direction where it
  /// starts inside it.
  private static func directed(
    _ text: NSAttributedString, inParagraph paragraph: Paragraph, from start: Int
  ) -> NSAttributedString {
    guard start > paragraph.start, paragraph.direction != .natural else { return text }

    let string = text.string as NSString
    let separator = string.rangeOfCharacter(from: paragraphSeparators)
    let firstParagraph = NSRange(
      location: 0,
      length: separator.location == NSNotFound ? string.length : NSMaxRange(separator))
    let directed = NSMutableAttributedString(attributedString: text)
    directed.enumerateAttribute(.paragraphStyle, in: firstParagraph) { value, range, _ in
      let style = value as? NSParagraphStyle ?? .default
      guard style.baseWritingDirection == .natural else { return }
      let withDirection = NSMutableParagraphStyle()
      withDirection.setParagraphStyle(style)
      withDirection.baseWritingDirection = paragraph.direction
      directed.addAttribute(.paragraphStyle, value: withDirection, range: range)
    }
    // Immutable: tiles read it from background threads.
    return directed.copy() as? NSAttributedString ?? NSAttributedString(attributedString: directed)
  }

}

/// A TextKit 1 stack for one run's text at one width, made by the thread that uses it: Apple
/// allows a layout manager on any thread, one thread at a time
/// (<https://developer.apple.com/documentation/uikit/nslayoutmanager>).
struct NativeTextRunStack {
  let storage: NSTextStorage
  let manager: NSLayoutManager
  let container: NSTextContainer

  init(text: NSAttributedString, width: CGFloat) {
    storage = NSTextStorage(attributedString: Self.wrapping(text))
    manager = NSLayoutManager()
    container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
  }

  /// One laid-out line of the stack's text.
  struct Line {
    /// The line's characters in the stack's text.
    let characters: NSRange
    /// The line fragment's rectangle, its line height included.
    let rect: CGRect
    /// The part of `rect` the line's glyphs use.
    let usedRect: CGRect
    /// Whether the line breaks inside its paragraph rather than at a line break, as Kotlin's
    /// `endsAtLineBreak` tells.
    let wraps: Bool
  }

  /// The text's lines, top to bottom.
  func lines() -> [Line] {
    let characters = storage.string as NSString
    var lines: [Line] = []
    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) {
      rect, usedRect, _, glyphs, _ in
      let range = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
      let end = NSMaxRange(range)
      let endsAtLineBreak =
        end >= characters.length || end == 0
        || CharacterSet.newlines.contains(Unicode.Scalar(characters.character(at: end - 1)) ?? " ")
      lines.append(Line(characters: range, rect: rect, usedRect: usedRect, wraps: !endsAtLineBreak))
    }
    return lines
  }

  /// `text` with every paragraph wrapping words: with no line cap each line shows whole.
  private static func wrapping(_ text: NSAttributedString) -> NSAttributedString {
    let wrapped = NSMutableAttributedString(attributedString: text)
    wrapped.enumerateAttribute(
      .paragraphStyle, in: NSRange(location: 0, length: wrapped.length)
    ) { value, range, _ in
      guard let style = value as? NSParagraphStyle, style.lineBreakMode != .byWordWrapping
      else { return }
      let wrapping = NSMutableParagraphStyle()
      wrapping.setParagraphStyle(style)
      wrapping.lineBreakMode = .byWordWrapping
      wrapped.addAttribute(.paragraphStyle, value: wrapping, range: range)
    }
    return wrapped
  }

  /// Draws `run`'s own lines into the current graphics context, at their place in the whole text.
  static func draw(_ run: NativeTextRun, width: CGFloat) {
    let stack = NativeTextRunStack(text: run.laidOutText, width: width)
    let glyphs = stack.manager.glyphRange(
      forCharacterRange: run.shownCharacters, actualCharacterRange: nil)
    stack.manager.drawGlyphs(
      forGlyphRange: glyphs, at: CGPoint(x: 0, y: run.top - run.laidOutTop))
  }
}

/// How long a long text's runs may be laid out on the main actor before the rest moves to the
/// background. Each run starts where the last one ended, whichever batch holds it, so the budget
/// changes when the height is exact, never the runs or their pixels.
enum NativeTextRunsLayoutBudget: Sendable {
  /// Half a 60 Hz frame (16.7 ms): the other half is left for the rest of the frame's layout and
  /// drawing.
  static let halfFrame = Self.time(seconds: 0.008)

  /// Another batch while the time this turn's texts spent, and the next batch's predicted share,
  /// fit in it.
  case time(seconds: TimeInterval)
  /// Only the first screen on the main actor.
  case firstScreen
  /// Every run on the main actor.
  case wholeText

  /// Whether another batch of `NativeTextRuns.batchExtent` may be laid out on the main actor:
  /// the `elapsedSeconds` this text's runs `laidOutHeight` tall took predict the batch's, and
  /// `spentBeforeSeconds` is what other texts spent this run-loop turn.
  func allowsAnotherBatch(
    elapsedSeconds: TimeInterval, laidOutHeight: CGFloat, spentBeforeSeconds: TimeInterval
  ) -> Bool {
    switch self {
    case .firstScreen: false
    case .wholeText: true
    case .time(let budgetSeconds):
      laidOutHeight > 0
        && spentBeforeSeconds + elapsedSeconds * (1 + NativeTextRuns.batchExtent / laidOutHeight)
          <= budgetSeconds
    }
  }
}

/// The main actor's time spent laying out long texts' runs in this run-loop turn, so the texts of
/// one layout pass (several labels, several widths each) share one budget.
@MainActor enum NativeTextRunsLayoutTime {
  /// Seconds spent since the turn began.
  private(set) static var spentSeconds: TimeInterval = 0
  private static var resetIsQueued = false

  /// Adds `seconds` to this turn's time; the next turn starts from zero.
  static func record(_ seconds: TimeInterval) {
    spentSeconds += seconds
    guard !resetIsQueued else { return }
    resetIsQueued = true
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        spentSeconds = 0
        resetIsQueued = false
      }
    }
  }
}

/// How a long text's height is known, chosen by what its layout costs.
enum NativeTextRunsHeightStrategy: Sendable {
  /// Every run was laid out within the budget: the height is exact on the first frame.
  case exact
  /// The budget ran out: the height is estimated from the runs laid out so far, then exact once
  /// the background layout ends.
  case estimatedThenRefined
}

/// A long text whose every line shows, in ``NativeTextRun``s at one width: as many batches laid
/// out on the main actor as its ``NativeTextRunsLayoutBudget`` allows, the rest in the background,
/// its size estimated until then.
@MainActor final class NativeTextRuns {
  /// How far down the runs laid out on the main actor reach, in points: past a phone or laptop
  /// screen; a taller display shows the rest after the first background batch.
  static let synchronousExtent: CGFloat = 2_048

  /// How far down each batch of the background task reaches before handing its runs over.
  nonisolated static let batchExtent: CGFloat = 8_192

  let width: CGFloat
  /// Whether `cancel()` stopped the background layout.
  private(set) var isCancelled = false
  /// The runs laid out so far, top to bottom.
  private(set) var runs: [NativeTextRun] = []
  /// Whether `runs` hold the whole text.
  private(set) var isComplete = false
  /// The whole text's height: exact once complete, estimated from the first runs before.
  private(set) var height: CGFloat = 0
  /// Whether the height was exact on the first frame or is refined once the background ends.
  private(set) var heightStrategy = NativeTextRunsHeightStrategy.estimatedThenRefined
  /// Whether a line laid out so far breaks inside its paragraph.
  private(set) var wraps = false
  /// The widest line laid out so far.
  private(set) var widestLine: CGFloat = 0
  /// Called after runs are added, with the band of the text they cover.
  var onRunsAdded: ((ClosedRange<CGFloat>) -> Void)?
  /// Called once the last run is laid out and `size` is exact.
  var onComplete: (() -> Void)?

  /// Read by `deinit`, which runs once nothing else can touch it.
  nonisolated(unsafe) private var layoutTask: Task<Void, Never>?
  /// The callers of `completion()` still waiting, by the order they came in.
  private var completionWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
  private var nextWaiter = 0

  init(text: NSAttributedString, width: CGFloat, budget: NativeTextRunsLayoutBudget) {
    let started = ProcessInfo.processInfo.systemUptime
    self.width = width
    let input = NativeTextRunLayout.Input(text: text, width: width)
    let first = NativeTextRunLayout.runs(
      of: input, from: .textStart(of: input), until: Self.synchronousExtent)
    append(first)
    var next = first.next
    let spentBeforeSeconds = NativeTextRunsLayoutTime.spentSeconds
    while let position = next,
      budget.allowsAnotherBatch(
        elapsedSeconds: ProcessInfo.processInfo.systemUptime - started,
        laidOutHeight: laidOutHeight, spentBeforeSeconds: spentBeforeSeconds)
    {
      let batch = Self.batch(of: input, from: position)
      append(batch)
      next = batch.next
    }
    NativeTextRunsLayoutTime.record(ProcessInfo.processInfo.systemUptime - started)
    heightStrategy = isComplete ? .exact : .estimatedThenRefined
    height = isComplete ? laidOutHeight : estimatedHeight(wholeLength: input.text.length)
    guard let next else { return }
    layoutTask = Task.detached(priority: .userInitiated) { [weak self] in
      var position = next
      while !Task.isCancelled {
        let batch = Self.batch(of: input, from: position)
        guard await self?.append(batch) == true, let following = batch.next else { return }
        position = following
      }
    }
  }

  /// The runs after `position`, down to `batchExtent` below it.
  nonisolated private static func batch(
    of input: NativeTextRunLayout.Input, from position: NativeTextRunLayout.Position
  ) -> NativeTextRunLayout.Batch {
    NativeTextRunLayout.runs(of: input, from: position, until: (position.top ?? 0) + batchExtent)
  }

  deinit {
    layoutTask?.cancel()
  }

  /// The size the text takes in a box `width` wide, as Kotlin's `RcBasicText` sizes it: as wide
  /// as the box once a line wraps, as its widest line otherwise.
  var size: CGSize {
    CGSize(width: wraps ? width : min(widestLine.rounded(.up), width), height: height.rounded(.up))
  }

  /// Stops the background layout and returns from every `completion()`; the runs laid out so far
  /// stay.
  func cancel() {
    isCancelled = true
    layoutTask?.cancel()
    completionWaiters.values.forEach { $0.resume() }
    completionWaiters.removeAll()
  }

  /// Returns once the last run is laid out, `cancel()` is called, or the calling task is
  /// cancelled.
  func completion() async {
    if isComplete || isCancelled { return }
    let waiter = nextWaiter
    nextWaiter += 1
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        if Task.isCancelled {
          continuation.resume()
        } else {
          completionWaiters[waiter] = continuation
        }
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.completionWaiters.removeValue(forKey: waiter)?.resume()
      }
    }
  }

  /// Adds `batch`'s runs; returns false once the text needs no more.
  @discardableResult private func append(_ batch: NativeTextRunLayout.Batch) -> Bool {
    guard !isComplete, !isCancelled, let first = batch.runs.first, let last = batch.runs.last
    else {
      return false
    }
    runs += batch.runs
    wraps = wraps || batch.runs.contains { $0.wraps }
    widestLine = max(widestLine, batch.runs.map(\.widestLine).max() ?? 0)
    isComplete = batch.next == nil
    if layoutTask != nil {
      onRunsAdded?(first.top...last.bottom)
    }
    if isComplete, layoutTask != nil {
      height = laidOutHeight
      onComplete?()
      completionWaiters.values.forEach { $0.resume() }
      completionWaiters.removeAll()
    }
    return !isComplete
  }

  /// The runs' height, the whole text's once every run is laid out.
  private var laidOutHeight: CGFloat { runs.last?.bottom ?? 0 }

  /// The whole text's height if its remaining units lay out as tall per unit as the runs so far.
  private func estimatedHeight(wholeLength: Int) -> CGFloat {
    let laidOutUnits = runs.last?.end ?? 0
    guard laidOutUnits > 0 else { return laidOutHeight }

    let heightPerUnit = laidOutHeight / CGFloat(laidOutUnits)
    return laidOutHeight + heightPerUnit * CGFloat(wholeLength - laidOutUnits)
  }
}
