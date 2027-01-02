#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  /// A narrowing player is a new one in every script, whether or not its lines break by spaces.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceScriptTests {
    /// TextKit breaks it by a dictionary, and otherwise in a room that its wider block fits.
    private nonisolated static let burmese =
      "မြန်မာဘာသာစကားသည်မြန်မာနိုင်ငံ၏ရုံးသုံးဘာသာစကားဖြစ်သည်"

    @Test func aBurmeseTextKeepsItsLinesInItsBoxWhenDragged() throws {
      let document = TextOnceDocument(Self.burmese, lines: [TextOnceLine()])
      let openedWidth: CGFloat = 300
      let widthsAroundTheNewLine: [CGFloat] = [185, 184, 183]  // lint-ok: R13 a new line at 184
      let player = try TextOncePlayer(document, width: openedWidth)

      for width in widthsAroundTheNewLine {
        player.resize(width: width)

        let expected = try TextOncePlayer.opened(document, width: width) { try $0.places() }
        let misplaced = try player.misplacedLines(expected)
        #expect(misplaced == [], "width \(width)")
      }
    }

    /// A text for each script whose blocks are shared, and for those that TextKit breaks anew.
    private nonisolated static let scripts: [String: String] = [
      "Latin": TextOnceWords.latin.rawValue,
      "Greek": "Η γρήγορη καφέ αλεπού πηδά πάνω από τον τεμπέλη σκύλο",
      "Cyrillic": "Быстрая коричневая лиса перепрыгивает через ленивую собаку",
      "symbols": "a — “b” … €12 → 5 ✓ ★ ≤ ∞ ‰ end of the line",
      "kana": "いろはにほへとちりぬるをわかよたれそつねならむウヰノオクヤマ",
      "Han": TextOnceWords.chinese.rawValue,
      "Hangul": "다람쥐 헌 쳇바퀴에 타고파 훈민정음은 백성을 가르치는 바른 소리",
      "fullWidth": "ＡＢＣ　１２３。「テスト」、（全角）！？",
      "emoji": TextOnceWords.emoji.rawValue,
      "lineBreaks": TextOnceWords.lineBreaks.rawValue,
      "Burmese": burmese,
      "Javanese": "ꦲꦏ꧀ꦱꦫꦗꦮꦲꦶꦏꦸꦱꦶꦱ꧀ꦠꦼꦩ꧀ꦠꦸꦭꦶꦱꦤ꧀ꦏꦁꦢꦶꦒꦸꦤꦏꦏꦺꦲꦶꦁꦠꦤꦃꦗꦮ",
      "Mongolian": "ᠮᠣᠩᠭᠣᠯ ᠤᠯᠤᠰ ᠤᠨ ᠠᠯᠪᠠᠨ ᠶᠣᠰᠤᠨ ᠤ ᠬᠡᠯᠡ ᠪᠣᠯ ᠮᠣᠩᠭᠣᠯ ᠬᠡᠯᠡ ᠮᠥᠨ",
      "Tamil": "தமிழ்மொழிதென்னிந்தியாவிலும்இலங்கையிலும்பேசப்படும்மொழியாகும்",
      "Telugu": "తెలుగుభాషభారతదేశంలోమాట్లాడేద్రావిడభాషలలోఒకటి",
      "Thai": TextOnceWords.thai.rawValue,
      "Lao": "ພາສາລາວແມ່ນພາສາທາງການຂອງປະເທດລາວແລະປະຊາຊົນລາວ",
      "Khmer": "ភាសាខ្មែរជាភាសាផ្លូវការរបស់ប្រទេសកម្ពុជា",
    ]

    @Test(arguments: scripts.keys.sorted())
    func aNarrowingPlayerIsANewOneInEveryScript(script: String) throws {
      let words = try #require(Self.scripts[script])
      let document = TextOnceDocument(
        words, lines: [TextOnceLine(limit: 1), TextOnceLine()])
      let (widest, narrowest) = (300, 40)  // lint-ok: R13 from a few lines to many
      let player = try TextOncePlayer(document, width: CGFloat(widest))

      for width in stride(from: widest, through: narrowest, by: -1) {
        player.resize(width: CGFloat(width))

        let expected = try TextOncePlayer.opened(document, width: CGFloat(width)) {
          try $0.places()
        }
        let misplaced = try player.misplacedLines(expected)
        try #require(misplaced == [], "width \(width)")
      }
    }
  }
#endif
