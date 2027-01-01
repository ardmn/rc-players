#if canImport(UIKit)
  import RcNativePlayerCore
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A label is as high as its text, and no higher than its component, also where the lines below
  /// the component are not laid out.
  @MainActor @Suite struct NativeTextHeightInRoomTests {
    @Test(arguments: TextInRoom.all)
    func aLabelIsAsHighAsItsTextInTheRoom(text: TextInRoom) {
      let whole = text.wholeHeight()

      for height in TextInRoom.heights {
        #expect(text.label().heightPlaced(in: height) == min(whole, height), "room \(height)")
      }
    }

    @Test(arguments: TextInRoom.all)
    func aLabelFollowsItsRoom(text: TextInRoom) {
      let whole = text.wholeHeight()
      let label = text.label()

      for height in TextInRoom.heights.reversed() + TextInRoom.heights {
        #expect(label.heightPlaced(in: height) == min(whole, height), "room \(height)")
      }
    }

    @Test(arguments: TextInRoom.long)
    func aTextMuchLongerThanItsRoomIsNotLaidOutWhole(text: TextInRoom) throws {
      let label = text.label()

      let height = label.heightPlaced(in: TextInRoom.lowRoom)
      let isLaidOutWhole = label.textLayout != nil
      let letterCount = try #require(label.startLayout).letterCount

      #expect(height == TextInRoom.lowRoom)
      #expect(!isLaidOutWhole)
      #expect(2 * letterCount <= text.words.utf16.count)
      #expect(label.heightPlaced(in: TextInRoom.highRoom) == text.wholeHeight())
    }

    /// A room that changes its height alone, as in an animation, costs no layout of the text.
    @Test(arguments: TextInRoom.long)
    func aLowerRoomLaysOutNothing(text: TextInRoom) throws {
      let label = text.label()
      _ = label.heightPlaced(in: TextInRoom.lowRoom)
      let start = try #require(label.startLayout)
      let layouts = LayoutCount()
      start.manager.delegate = layouts

      for height in stride(from: TextInRoom.lowRoom - 1, to: 0, by: -1) {
        #expect(label.heightPlaced(in: height) == height)
      }

      #expect(layouts.count == 0)
      #expect(label.startLayout === start)
      #expect(label.textLayout == nil)
    }

    /// A room that grows past the laid out start needs the whole text, and that only once.
    @Test(arguments: TextInRoom.long)
    func aGrowingRoomLaysOutTheWholeTextOnce(text: TextInRoom) throws {
      let whole = text.wholeHeight()
      let label = text.label()
      _ = label.heightPlaced(in: TextInRoom.lowRoom)
      let start = try #require(label.startLayout)

      for height in stride(from: TextInRoom.lowRoom, through: TextInRoom.highRoom, by: 40) {
        #expect(label.heightPlaced(in: height) == min(whole, height))
      }

      #expect(label.startLayout === start)
      #expect(label.textLayout != nil)
    }

    @Test func aChangedTextHasItsNewHeightInTheSameRoom() {
      let room: CGFloat = 400
      let short = TextInRoom(
        words: "HO", overflow: NativeSwiftTextOverflow.clip, maximumLines: .max)
      let long = TextInRoom(
        words: TextInRoom.latin, overflow: NativeSwiftTextOverflow.clip, maximumLines: .max)
      let label = short.label()
      let heightBefore = label.heightPlaced(in: room)

      label.update(command: long.command, fontNames: [:])

      let height = label.heightPlaced(in: room)
      #expect(height == long.label().heightPlaced(in: room))
      #expect(height > heightBefore)
    }

    @Test(arguments: TextInRoom.long)
    func aLongTextThatBecomesShortIsAsHighAsTheShortOne(long: TextInRoom) {
      let short = TextInRoom(
        words: "HO", overflow: NativeSwiftTextOverflow.clip, maximumLines: .max)
      let label = long.label()
      _ = label.heightPlaced(in: TextInRoom.lowRoom)

      label.update(command: short.command, fontNames: [:])

      let height = label.heightPlaced(in: TextInRoom.lowRoom)
      #expect(height == short.wholeHeight())
      #expect(height < TextInRoom.lowRoom)
    }
  }

  private final class LayoutCount: NSObject, NSLayoutManagerDelegate {
    private(set) var count = 0

    func layoutManager(
      _ layoutManager: NSLayoutManager, didCompleteLayoutFor textContainer: NSTextContainer?,
      atEnd layoutFinishedFlag: Bool
    ) { count += 1 }
  }

  struct TextInRoom: CustomTestStringConvertible {
    static let latin =
      "The quick brown fox jumps over the lazy dog and keeps running past the fence"
    /// Lines of other fonts, higher than those of the label's own.
    private static let higherLines = [
      "ภาษาไทยที่มีวรรณยุกต์ ภาษาไทยที่มีวรรณยุกต์", "မြန်မာဘာသာ မြန်မာဘာသာ မြန်မာဘာသာ",
      "HO 👩‍👩‍👧 HO 👩‍👩‍👧 HO 👩‍👩‍👧 HO 👩‍👩‍👧", "HOHO HOHO နိုင်ငံ့ြွှို",
    ]
    private static let lineBreaks = ["HO\nHO\nHO\n", "HO\n", "\n\n\n", "HO\n\n\nHO"]
    /// Narrow letters fill fewer lines than others; the last one is a single word without a break.
    private static let longWords = [
      String(repeating: latin + " ", count: 8), String(repeating: "ill ", count: 150),
      String(repeating: "HO\n", count: 200), String(repeating: "👩‍👩‍👧 HO ", count: 60),
      String(repeating: "မြန်မာဘာသာ ", count: 50), String(repeating: "שלום עולם ", count: 60),
      String(repeating: "W", count: 500),
    ]
    /// Each flag is fourteen UTF-16 units and one glyph: many letters that fill few lines.
    private static let fewGlyphs = String(
      repeating: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}", count: 58)
    private static let overflows = [
      NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.visible,
      NativeSwiftTextOverflow.ellipsis, NativeSwiftTextOverflow.startEllipsis,
      NativeSwiftTextOverflow.middleEllipsis,
    ]
    static let all = variants(
      of: [latin, "HO"] + higherLines + lineBreaks + longWords + [fewGlyphs])
    /// Without a limit: three lines do not fill `lowRoom`.
    static let long = variants(of: longWords).filter { $0.maximumLines > 3 }

    private static func variants(of texts: [String]) -> [TextInRoom] {
      texts.flatMap { words in
        overflows.flatMap { overflow in
          [1, 2, 3, Int.max].map {
            TextInRoom(words: words, overflow: overflow, maximumLines: $0)
          }
        }
      }
    }

    static let width: CGFloat = 120
    static let lowRoom: CGFloat = 60
    /// Higher than any of these texts.
    static let highRoom: CGFloat = 20_000
    /// From less than a line to more than every line, by a third of a line of 19 points.
    static let heights = stride(from: CGFloat(5), through: 250, by: 6.5).map { $0 }

    var words: String
    var overflow: Int
    var maximumLines: Int

    var testDescription: String { "\(words.debugDescription) \(overflow) \(maximumLines)" }

    var command: NativeDrawCommand {
      NativeDrawCommand(
        text: NativeSwiftTextSnapshot(
          value: words, colorARGB: 0xff00_0000, size: 16, style: 0, weight: 400, familyID: -1,
          alignment: .left, overflow: overflow, maximumLines: maximumLines))
    }

    /// Every line laid out, in a label that has been placed: before, it does not know its dots yet.
    @MainActor func wholeHeight() -> CGFloat {
      let label = label()
      _ = label.heightPlaced(in: 1)
      return label.preferredSize(maximumWidth: Self.width).height
    }

    @MainActor func label() -> NativeTextLabel {
      let label = NativeTextLabel(
        componentID: 1, commandIndex: 0, command: command, fontNames: [:])
      label.apply(documentScale: 1, layoutDensityScale: 1)
      return label
    }
  }

  extension NativeTextLabel {
    fileprivate func heightPlaced(in height: CGFloat) -> CGFloat {
      layoutInComponent(
        bounds: CGRect(x: 0, y: 0, width: TextInRoom.width, height: height), documentScale: 1,
        layoutDensityScale: 1, layoutDirection: .leftToRight)
      return frame.height
    }
  }
#endif
