import CoreText
import Foundation
import Testing

@testable import RcNativePlayerUIKit

/// A canvas typesets a circle's string once and reuses it while the string, font, size and paint
/// are unchanged, so an animated circle does not typeset on every redraw.
@Suite struct NativeTextOnCircleTypesetCacheTests {
  private typealias Cache = NativeTextOnCircle.TypesetStringCache

  /// A label as a canvas would build it: `text` in the system font at `size` points.
  private static func label(_ text: String, size: CGFloat = 18) -> NSAttributedString {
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

  @Test func aChangedStringOrSizeIsTypesetAgain() {
    let cache = Cache()

    cache.beginPass()
    _ = cache.typeset(Self.label("REMOTE COMPOSE"))
    cache.beginPass()
    _ = cache.typeset(Self.label("REMOTE COMPOSE", size: 24))
    cache.beginPass()
    _ = cache.typeset(Self.label("12:45"))

    #expect(cache.typesetCount == 3)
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
