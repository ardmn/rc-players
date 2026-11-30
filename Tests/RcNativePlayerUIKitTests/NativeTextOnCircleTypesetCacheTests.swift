import CoreText
import Foundation
import Testing

@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// A canvas typesets a circle's string once and reuses it while the string, font, size and paint
/// are unchanged, so an animated circle does not typeset on every redraw.
@MainActor @Suite struct NativeTextOnCircleTypesetCacheTests {
  private typealias Cache = NativeTextOnCircle.TypesetStringCache

  /// Any label size; `largerLabelSize` differs from it only to change the string's font.
  private static let labelSize: CGFloat = 18
  private static let largerLabelSize = labelSize + 1

  /// A label as a canvas would build it: `text` in the system font at `size` points.
  private static func label(_ text: String, size: CGFloat = labelSize) -> NSAttributedString {
    NSAttributedString(
      string: text,
      attributes: [.font: CTFontCreateUIFontForLanguage(.system, size, nil) as Any])
  }

  @Test func anUnchangedStringIsTypesetOnceAcrossRedraws() {
    let cache = Cache()

    for _ in 0..<3 {
      cache.beginPass()
      _ = cache.typeset(Self.label("REMOTE COMPOSE"))
    }

    #expect(cache.typesetCount == 1)
  }

  @Test func aChangedStringSizeColourOrDirectionIsTypesetAgain() {
    let cache = Cache()
    let recoloured = NSMutableAttributedString(attributedString: Self.label("REMOTE COMPOSE"))
    recoloured.addAttribute(
      NSAttributedString.Key(kCTForegroundColorAttributeName as String),
      value: CGColor(red: 1, green: 0, blue: 0, alpha: 1),
      range: NSRange(location: 0, length: recoloured.length))

    let rightToLeft = NSMutableAttributedString(attributedString: Self.label("REMOTE COMPOSE"))
    let paragraph = NSMutableParagraphStyle()
    paragraph.baseWritingDirection = .rightToLeft
    rightToLeft.addAttribute(
      .paragraphStyle, value: paragraph, range: NSRange(location: 0, length: rightToLeft.length))

    let differentStrings = [
      Self.label("REMOTE COMPOSE"), Self.label("REMOTE COMPOSE", size: Self.largerLabelSize),
      Self.label("12:45"), recoloured, rightToLeft,
    ]

    for string in differentStrings {
      cache.beginPass()
      _ = cache.typeset(string)
    }

    #expect(cache.typesetCount == differentStrings.count)
  }

  /// Two circles on one canvas each keep their string; one left out of a whole pass is dropped.
  @Test func aStringLeftOutOfAPassIsDropped() {
    let cache = Cache()
    let dial = Self.label("REMOTE COMPOSE")
    let clock = Self.label("12:45")

    cache.beginPass()
    _ = cache.typeset(dial)
    _ = cache.typeset(clock)
    cache.beginPass()
    _ = cache.typeset(dial)
    cache.beginPass()
    _ = cache.typeset(dial)
    _ = cache.typeset(clock)

    #expect(cache.typesetCount == 3, "the clock was kept after a pass that did not draw it")
  }

  /// The reused string is the one typeset first: same glyphs and advances.
  @Test func theReusedStringHasTheTypesetGlyphs() {
    let cache = Cache()
    cache.beginPass()
    let first = cache.typeset(Self.label("REMOTE COMPOSE"))
    cache.beginPass()

    let reused = cache.typeset(Self.label("REMOTE COMPOSE"))

    #expect(reused.line === first.line)
    #expect(reused.advances == first.advances)
    #expect(first.glyphs.count == "REMOTE COMPOSE".count)
  }
}
