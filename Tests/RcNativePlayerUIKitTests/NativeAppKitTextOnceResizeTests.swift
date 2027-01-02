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
      /// The edges that are not where a new player has them, and how far they may be, in points.
      var knownEdges: Set<TextOnceMisplacedLine.Edge> = []
      var knownDistance: CGFloat = 0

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
      let (resized, new) = try looks(after: resize)

      let misplaced = zip(resized.places, new.places).filter { $0 != $1 }.map {
        TextOnceMisplacedLine(line: resize.line, place: $0, expected: $1)
      }
      #expect(misplaced.filter { !$0.hasKnownArabicDots } == [])
      #expect(resized.places.map(\.rows) == new.places.map(\.rows))
      #expect(resized.hasLetters)
      withKnownIssue("after one resize the dots leave the text a few points from a new player's") {
        #expect(misplaced == [])
      }
    }

    private nonisolated static let autosized: [Resize] = {
      typealias Edge = TextOnceMisplacedLine.Edge
      /// The end of the text, and all that stands after it.
      let textEnd: Set<Edge> = [
        Edge(part: .text, side: .right), Edge(part: .label, side: .right),
        Edge(part: .container, side: .right), Edge(part: .neighbour, side: .left),
        Edge(part: .neighbour, side: .right),
      ]
      let inRow = TextOnceLine(writer: .autosize)
      let inMarquee = TextOnceLine(writer: .autosize, marquee: .waiting)
      let inLeastWidth = TextOnceLine(container: .leastWidth, room: .fixed, writer: .autosize)
      return [
        Resize(
          words: .twoDirections, line: inMarquee, from: 33, to: 191, knownEdges: textEnd,
          knownDistance: 24),
        Resize(
          words: .short, line: inLeastWidth, from: 120, to: 76,
          measureVersion: NativeSwiftMeasureVersion.enforceConstraints,
          knownEdges: [Edge(part: .label, side: .bottom)], knownDistance: 1),
        Resize(words: .latin, line: inRow, from: 100, to: 2),
      ]
    }()

    @Test(arguments: autosized)
    func anAutosizedTextIsAfterAResizeAsInANewPlayer(resize: Resize) throws {
      let (resized, new) = try looks(after: resize)

      for (shown, wanted) in zip(resized.places, new.places) {
        let line = TextOnceMisplacedLine(line: resize.line, place: shown, expected: wanted)
        #expect(Set(line.misplacedEdges.keys).subtracting(resize.knownEdges) == [], "\(line)")
        #expect(line.distance <= resize.knownDistance, "\(line)")
      }
      #expect(resized.hasLetters)
      withKnownIssue("after one resize autosize chooses another size than a new player") {
        #expect(resized == new)
      }
    }

    private struct Look: Equatable {
      let places: [TextOncePlace]
      let pixels: [Data]
      /// Whether the text's own part, which has no background, is painted anywhere.
      let hasLetters: Bool

      @MainActor init(of player: TextOncePlayer) throws {
        places = try player.places()
        pixels = try player.pixels()
        hasLetters = try player.textPixels().contains { $0 != 0 }
      }
    }

    private func looks(after resize: Resize) throws -> (resized: Look, new: Look) {
      let document = TextOnceDocument(
        resize.words.rawValue, lines: [resize.line], measureVersion: resize.measureVersion)
      let player = try TextOncePlayer(document, width: resize.from)

      player.resize(width: resize.to)

      let new = try TextOncePlayer.opened(document, width: resize.to) { try Look(of: $0) }
      return (try Look(of: player), new)
    }
  }
#endif
