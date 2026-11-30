import Foundation

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

// Ported from rc-players' Kotlin `rcVisibleTextPrefix`
// (https://github.com/ardmn/rc-players/blob/e2c7fd48523464495149a09b33361c38e0fdbd5a/rc-player/compose/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/compose/RcLongText.kt),
// this project's own Apache 2.0 code, so a long host string costs what its box shows here too.

/// The part of a long text that a bounded box can show, so TextKit lays out and draws only that:
/// a megabyte took TextKit 1-2 s per label, a frame has 16 ms.
///
/// A text is cut only after a prefix's settled lines (all but its last
/// ``unsettledLines``, which break where the prefix ends) reach past the box or the line cap, so
/// the box shows the same lines, glyphs and truncation as with the whole text.
enum NativeVisibleTextPrefix {
  /// Text longer than this many UTF-16 units may be cut, the Kotlin `RC_LONG_TEXT_LENGTH`.
  static let longTextLength = 16_384

  /// The first prefix tried, in UTF-16 units.
  static let firstPrefixLength = 1_024

  /// How much longer each tried prefix is: at most log4(n) layouts, under 4/3 of the last one.
  static let prefixGrowth = 4

  /// The prefix's last lines, which the word it cuts may break differently than the whole text.
  static let unsettledLines = 2

  /// The UTF-16 length of `text` to lay out in a `width` x `height` box: the first tried prefix
  /// whose settled lines fill the box or pass `maximumLines`, else `text.length`.
  ///
  /// An unbounded `height` (pass `.infinity`, as for visible overflow) ends the search on the
  /// line cap only, so with no cap the whole text is laid out, since all of it shows. TextKit is
  /// near linear there (a megabyte in 0.6-1.5 s) except for one long Arabic word (50,000 letters
  /// took 20 s), which only a cut bounds.
  ///
  /// - Parameters:
  ///   - maximumLines: the line cap, 0 for none, as `NSTextContainer` takes it.
  ///   - lineBreakMode: the label's truncation; head and middle show the text's end, so are
  ///     never cut.
  ///   - longTextLength: the length a text must pass to be cut; tests pass 0.
  @MainActor static func length(
    of text: NSAttributedString, width: CGFloat, height: CGFloat, maximumLines: Int,
    lineBreakMode: NSLineBreakMode, longTextLength: Int = longTextLength
  ) -> Int {
    let whole = text.length
    let mayCut =
      whole > longTextLength && width.isFinite && width > 0
      && (height.isFinite || maximumLines > 0)
      && lineBreakMode != .byTruncatingHead && lineBreakMode != .byTruncatingMiddle
    guard mayCut else { return whole }
    let string = text.string as NSString
    let firstLetter = string.rangeOfCharacter(from: .letters).location
    var length = firstPrefixLength
    while length < whole {
      let cut = headLength(of: string, units: length)
      if cut >= whole { break }
      // Past the first letter, which sets the paragraph's natural direction.
      if firstLetter == NSNotFound || cut > firstLetter,
        Self.prefix(
          wrappedLines(of: text, length: cut, width: width), fills: height,
          maximumLines: maximumLines)
      {
        return cut
      }
      length *= prefixGrowth
    }
    return whole
  }

  /// The UTF-16 length of `string`'s first `units`, never inside a grapheme (a surrogate pair, a
  /// combining sequence, an emoji cluster): a little more where `units` would split one.
  static func headLength(of string: NSString, units: Int) -> Int {
    guard units > 0 else { return 0 }
    guard units < string.length else { return string.length }

    return NSMaxRange(string.rangeOfComposedCharacterSequence(at: units - 1))
  }

  /// The lines a prefix broke into, and whether any of them wraps.
  private struct PrefixLines {
    var bottoms: [CGFloat] = []
    var wraps = false
  }

  /// Whether a prefix with `lines` shows in the box what the whole text shows: it wraps (the
  /// whole text then has its width) and its settled lines pass the line cap or the box's bottom.
  private static func prefix(_ lines: PrefixLines, fills height: CGFloat, maximumLines: Int)
    -> Bool
  {
    let settled = lines.bottoms.count - unsettledLines
    guard settled > 0, lines.wraps else { return false }
    let passesTheCap = maximumLines > 0 && settled > maximumLines
    return passesTheCap || lines.bottoms[settled - 1] > height
  }

  /// `text`'s first `length` UTF-16 units laid out at `width` with no line cap, wrapping words
  /// even where the label keeps one line: that line then shows the start of a wider text.
  @MainActor private static func wrappedLines(
    of text: NSAttributedString, length: Int, width: CGFloat
  ) -> PrefixLines {
    let prefix = NSMutableAttributedString(
      attributedString: text.attributedSubstring(from: NSRange(location: 0, length: length)))
    let range = NSRange(location: 0, length: prefix.length)
    prefix.enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
      guard let style = value as? NSParagraphStyle, style.lineBreakMode != .byWordWrapping
      else { return }
      let wrapping = NSMutableParagraphStyle()
      wrapping.setParagraphStyle(style)
      wrapping.lineBreakMode = .byWordWrapping
      prefix.addAttribute(.paragraphStyle, value: wrapping, range: run)
    }
    let storage = NSTextStorage(attributedString: prefix)
    let manager = NSLayoutManager()
    let container = NSTextContainer(
      size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let characters = storage.string as NSString
    var lines = PrefixLines()
    manager.enumerateLineFragments(
      forGlyphRange: manager.glyphRange(for: container)
    ) { rect, _, _, glyphs, _ in
      let end = NSMaxRange(manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
      let endsItsParagraph =
        end >= characters.length || end == 0
        || CharacterSet.newlines.contains(
          Unicode.Scalar(characters.character(at: end - 1)) ?? " ")
      if !endsItsParagraph { lines.wraps = true }
      lines.bottoms.append(rect.maxY)
    }
    return lines
  }
}
