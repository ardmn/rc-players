#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  /// A text that was measured at other widths is where a player opened anew puts it.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceWidthTests {
    private nonisolated static let allWidths = (20...300).map { CGFloat($0) }
    /// Wide, narrow and repeated widths, for the tests with more kinds of documents.
    private nonisolated static let sampledWidths: [CGFloat] = [
      300, 181, 97, 60, 33, 20, 75, 240, 97,  // lint-ok: R13 arbitrary widths, one repeated
    ]

    /// With or without the store a resized player places some Arabic texts with dots this far off.
    private static let knownDistanceOfArabicDots: CGFloat = 3

    /// The widths in the order a window takes them.
    enum Order: CaseIterable {
      case narrowToWide, wideToNarrow, mixed

      var widths: [CGFloat] {
        switch self {
        case .narrowToWide: return allWidths
        case .wideToNarrow: return allWidths.reversed()
        case .mixed:
          let fixedSeed: UInt64 = 1
          var random = SplitMix64(seed: fixedSeed)
          return random.shuffled(allWidths)
        }
      }
    }

    @Test(arguments: TextOnceWords.allCases)
    func aTextIsPlacedAtEveryWidthAsInANewPlayer(words: TextOnceWords) throws {
      let document = try TextOnceDocument.somePairsOfOverflowAndLimit(words)
      let expected = try Dictionary(
        uniqueKeysWithValues: Self.allWidths.map { width in
          (width, try TextOncePlayer.opened(document, width: width) { try $0.places() })
        })
      let players = try Order.allCases.map { order in
        (order, try TextOncePlayer(document, width: order.widths[0]))
      }

      let misplaced = try players.flatMap { order, player in
        try order.widths.flatMap { width in
          player.resize(width: width)
          return try player.misplacedLines(#require(expected[width])).map {
            (line: $0, moment: "\(order), width \(width): \($0)")
          }
        }
      }

      let (known, others) = Self.partition(misplaced) {
        words == .arabic && $0.line.line.hasDots
          && $0.line.distance <= Self.knownDistanceOfArabicDots
      }
      #expect(others.map(\.moment) == [])
      withKnownIssue("the Arabic text with dots is placed a few points from a new player's") {
        #expect(known.map(\.moment) == [])
      } when: {
        words == .arabic
      }
    }

    private static func partition<Element>(
      _ elements: [Element], _ isFirst: (Element) -> Bool
    ) -> ([Element], [Element]) {
      (elements.filter(isFirst), elements.filter { !isFirst($0) })
    }

    /// A tab at the end reaches its next stop only where the room does.
    @Test func aTextEndingInATabIsPlacedAtEveryWiderWidthAsInANewPlayer() throws {
      let document = TextOnceDocument.everyOverflowAndLimit("abc\t")
      let narrowest = 20
      let widest = 60
      let player = try TextOncePlayer(document, width: CGFloat(narrowest))

      for width in narrowest...widest {
        player.resize(width: CGFloat(width))

        try player.expectAsOpenedAnew("width \(width)")
      }
    }

    /// Texts a narrower or wider room breaks otherwise than their block suggests: tabs, both
    /// directions in one unbroken word, and a soft hyphen among Arabic letters.
    private nonisolated static let textsThatAreNotPlain = [
      "\u{3000}السريع   \t kار éä   \t ", "\t", "שלוםالسريعالثعلبa", softHyphenAmongArabic,
    ]
    private static let widthsWhereMiddleDotsDiffer: ClosedRange<CGFloat> = 161...163
    private nonisolated static let softHyphenAmongArabic =
      "x y الثعلب البني soft\u{AD}hyphen The quick brown fox jumps"

    @Test(
      arguments: textsThatAreNotPlain,
      [TextOnceLine.Container.row, TextOnceLine.Container.greatestWidth])
    func aTextThatIsNotPlainIsPlacedAtEveryNarrowerAndWiderWidthAsInANewPlayer(
      words: String, container: TextOnceLine.Container
    ) throws {
      let document = TextOnceDocument.everyOverflowAndLimit(words, container: container)
      let narrowest = 20
      let widest = 230
      let widths = (narrowest...widest).map { CGFloat($0) }
      let expected = try Dictionary(
        uniqueKeysWithValues: widths.map { width in
          (width, try TextOncePlayer.opened(document, width: width) { try $0.places() })
        })
      let player = try TextOncePlayer(document, width: CGFloat(widest))

      let misplaced = try (widths.reversed() + widths).flatMap { width in
        player.resize(width: width)
        return try player.misplacedLines(#require(expected[width])).map {
          (line: $0, width: width, moment: "width \(width): \($0)")
        }
      }

      // A resized player keeps the text's width from the wider room.
      let hasKnownIssue = words == Self.softHyphenAmongArabic && container == .row
      let (known, others) = Self.partition(misplaced) {
        hasKnownIssue && $0.line.line.overflow == NativeSwiftTextOverflow.middleEllipsis
          && Self.widthsWhereMiddleDotsDiffer.contains($0.width)
      }
      #expect(others.map(\.moment) == [])
      withKnownIssue("middle dots on two lines differ from a new player's with no store") {
        #expect(known.map(\.moment) == [])
      } when: {
        hasKnownIssue
      }
    }

    /// A third of a room has a fraction of a point, where TextKit gives other last digits.
    @Test(arguments: [false, true])
    func aCutTextAtAFractionOfAPointIsPlacedAsInANewPlayer(isInThird: Bool) throws {
      let document = TextOnceDocument(
        TextOnceWords.latin.rawValue, lines: [TextOnceLine(limit: 1, isInThird: isInThird)])
      let shares: CGFloat = 3
      let narrowToWide = 61...600
      // In a third the row is the room; alone the text is.
      let widths = narrowToWide.map { isInThird ? CGFloat($0) : CGFloat($0) / shares }
      let player = try TextOncePlayer(document, width: widths[0])

      for width in widths {
        player.resize(width: width)

        let expected = try TextOncePlayer.opened(document, width: width) { try $0.places() }
        let misplaced = try player.misplacedLines(expected)
        try #require(misplaced == [], "width \(width)")
      }
    }

    /// A marquee's text is laid out apart from the sizes a view keeps.
    @Test func aMarqueesTextHasNoHeightWhereItHasNoRoom() throws {
      let document = TextOnceDocument(
        TextOnceWords.latin.rawValue, lines: [TextOnceLine(limit: 1, marquee: .waiting)])
      let none: CGFloat = 0

      let places = try TextOncePlayer.opened(document, width: none) { try $0.places() }

      #expect(try #require(places.first?.label).height == 0)
    }

    /// Without this, players that draw nothing would pass the comparisons.
    @Test(arguments: TextOnceWords.allCases.filter { $0 != .empty && $0 != .onlyLineBreaks })
    func aTextWithWordsHasALabelAndPixels(words: TextOnceWords) throws {
      let document = TextOnceDocument(words.rawValue, lines: [TextOnceLine()])

      let (places, letters) = try TextOncePlayer.opened(
        document, width: TextOncePlayer.widestWidth
      ) { (try $0.places(), try $0.textPixels()) }

      #expect(places.allSatisfy { ($0.label?.width ?? 0) > 0 })
      // The text's place paints nothing of its own.
      #expect(letters.contains { $0 != 0 })
    }

    @Test(arguments: TextOnceWords.allCases, TextOnceLine.overflows)
    func aResizedTextLooksAsInANewPlayer(words: TextOnceWords, overflow: Int) throws {
      let document = TextOnceDocument(
        words.rawValue,
        lines: TextOnceLine.limits.map { TextOnceLine(limit: $0, overflow: overflow) })
      let player = try TextOncePlayer(document, width: Self.sampledWidths[0])

      for width in Self.sampledWidths {
        player.resize(width: width)

        try player.expectAsOpenedAnew("width \(width)")
      }
    }

    @Test(
      arguments: TextOnceLine.Container.allCases,
      [NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional])
    func aResizedTextIsAsInANewPlayerInEveryContainer(
      container: TextOnceLine.Container, measureVersion: Int
    ) throws {
      for words in TextOnceWords.allCases {
        var document = try TextOnceDocument.somePairsOfOverflowAndLimit(words, container: container)
        document.measureVersion = measureVersion
        let player = try TextOncePlayer(document, width: Self.sampledWidths[0])

        for width in Self.sampledWidths {
          player.resize(width: width)

          try player.expectAsOpenedAnew("\(words), width \(width)")
        }
      }
    }

    @Test func aTextWithoutWidthAndBackIsAsInANewPlayer() throws {
      let wide: CGFloat = 200
      let none: CGFloat = 0
      for words in TextOnceWords.allCases {
        let document = TextOnceDocument.everyOverflowAndLimit(words.rawValue)
        let player = try TextOncePlayer(document, width: wide)

        for width in [none, wide] {
          player.resize(width: width)

          try player.expectAsOpenedAnew("\(words), width \(width)")
        }
      }
    }

    /// More widths than the player has to remember.
    @Test func aTextThatReturnsToFortyWidthsIsPlacedAsInANewPlayer() throws {
      let document = TextOnceDocument.everyOverflowAndLimit(TextOnceWords.latin.rawValue)
      let first: CGFloat = 40
      let step: CGFloat = 5
      let count = 40
      let widths = (0..<count).map { first + CGFloat($0) * step }
      let player = try TextOncePlayer(document, width: first)
      for width in widths { player.resize(width: width) }

      let misplaced = try widths.flatMap { width in
        player.resize(width: width)
        let expected = try TextOncePlayer.opened(document, width: width) { try $0.places() }
        return try player.misplacedLines(expected).map { "width \(width): \($0)" }
      }

      #expect(misplaced == [])
    }

    /// What the document plays instead of a plain text.
    enum AutosizeOrMarquee: CaseIterable {
      case autosize, marquee
    }

    @Test(arguments: AutosizeOrMarquee.allCases, TextOnceLine.Room.allCases)
    func aResizedAutosizeOrMarqueeIsAsInANewPlayer(
      played: AutosizeOrMarquee, room: TextOnceLine.Room
    ) throws {
      let document = TextOnceDocument(
        TextOnceWords.latin.rawValue,
        lines: TextOnceWords.allCases.map { words in
          TextOnceLine(
            ownWords: words.rawValue, limit: played == .marquee ? 1 : TextOnceLine.noLimit,
            room: room, writer: played == .autosize ? .autosize : .plain,
            marquee: played == .marquee ? .waiting : .none)
        })
      let player = try TextOncePlayer(document, width: Self.sampledWidths[0])

      for width in Self.sampledWidths {
        player.resize(width: width)

        try player.expectAsOpenedAnew("width \(width)")
      }
    }
  }
#endif
