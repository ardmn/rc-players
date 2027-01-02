#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  /// Texts whose block at one width says nothing about another width.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceScriptTests {
    struct Resize: CustomTestStringConvertible, Sendable {
      let testDescription: String
      let words: String
      var line = TextOnceLine()
      let from: CGFloat
      let to: CGFloat
    }

    private nonisolated static let cutAtTheEnd = TextOnceLine(
      limit: 1, overflow: NativeSwiftTextOverflow.ellipsis)

    private nonisolated static let resizes = [
      Resize(
        testDescription: "a mark between letters breaks a line its narrower block fits",
        words: "AB\u{34F}あ。", from: 46, to: 27),
      Resize(
        testDescription: "Burmese is broken by a dictionary",
        words: "မြန်မာဘာသာစကားသည်မြန်မာနိုင်ငံ၏ရုံးသုံးဘာသာစကားဖြစ်သည်", from: 185, to: 184),
      Resize(
        testDescription: "a cut text that TextKit reports as whole",
        words: "A字\u{200D}B", line: cutAtTheEnd, from: 35, to: 100),
      Resize(
        testDescription: "a cut emoji that TextKit reports as whole",
        words: "A😊\u{300} more", line: cutAtTheEnd, from: 48, to: 100),
    ]

    @Test(arguments: resizes)
    func aResizedTextIsAsInANewPlayer(resize: Resize) throws {
      let document = TextOnceDocument(resize.words, lines: [resize.line])
      let player = try TextOncePlayer(document, width: resize.from)
      let openedPlaces = try player.places()

      player.resize(width: resize.to)

      #expect(try player.places() != openedPlaces)
      try player.expectAsOpenedAnew()
    }
  }
#endif
