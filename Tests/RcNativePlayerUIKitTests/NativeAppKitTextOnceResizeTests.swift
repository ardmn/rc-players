#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  /// Single resizes after which the width before must not show.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceResizeTests {
    struct Resize: CustomTestStringConvertible, Sendable {
      let words: TextOnceWords
      let line: TextOnceLine
      let from: CGFloat
      let to: CGFloat
      var measureVersion = NativeSwiftMeasureVersion.compositional

      var testDescription: String { "\(words) from \(from) to \(to)" }
    }

    /// One point across the width at which the shown letters change.
    private nonisolated static let arabicWithDots: [Resize] = {
      let middle = TextOnceLine(limit: 3, overflow: NativeSwiftTextOverflow.middleEllipsis)
      let end = TextOnceLine(limit: 1, overflow: NativeSwiftTextOverflow.ellipsis)
      return [
        Resize(words: .arabic, line: middle, from: 38, to: 39),
        Resize(words: .arabic, line: middle, from: 112, to: 113),
        Resize(words: .arabic, line: end, from: 283, to: 282),
        Resize(words: .arabic, line: end, from: 162, to: 161),
      ]
    }()

    @Test(arguments: arabicWithDots)
    func anArabicTextWithDotsIsAfterAResizeAsInANewPlayer(resize: Resize) throws {
      withKnownIssue("after one resize the dots leave the text a few points from a new player's") {
        try expectAsOpenedAnew(after: resize)
      }
    }

    private nonisolated static let autosized: [Resize] = {
      let inRow = TextOnceLine(writer: .autosize)
      let inMarquee = TextOnceLine(writer: .autosize, marquee: .waiting)
      let inLeastWidth = TextOnceLine(container: .leastWidth, room: .fixed, writer: .autosize)
      return [
        Resize(words: .twoDirections, line: inMarquee, from: 33, to: 191),
        Resize(
          words: .short, line: inLeastWidth, from: 120, to: 76,
          measureVersion: NativeSwiftMeasureVersion.enforceConstraints),
        Resize(words: .latin, line: inRow, from: 100, to: 2),
      ]
    }()

    @Test(arguments: autosized)
    func anAutosizedTextIsAfterAResizeAsInANewPlayer(resize: Resize) throws {
      withKnownIssue("after one resize autosize places or draws the text unlike a new player") {
        try expectAsOpenedAnew(after: resize)
      }
    }

    private func expectAsOpenedAnew(after resize: Resize) throws {
      let document = TextOnceDocument(
        resize.words.rawValue, lines: [resize.line], measureVersion: resize.measureVersion)
      let player = try TextOncePlayer(document, width: resize.from)

      player.resize(width: resize.to)

      try player.expectAsOpenedAnew()
    }
  }
#endif
