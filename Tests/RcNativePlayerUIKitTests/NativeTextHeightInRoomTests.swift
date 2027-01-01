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
        let changed = text.changedLabel()
        #expect(changed.heightPlaced(in: height) == min(whole, height), "changed, room \(height)")
      }
    }

    @Test(arguments: TextInRoom.all, [false, true])
    func aLabelFollowsItsRoom(text: TextInRoom, isChanged: Bool) {
      let whole = text.wholeHeight()
      let label = isChanged ? text.changedLabel() : text.label()

      for height in TextInRoom.heights.reversed() + TextInRoom.heights {
        #expect(label.heightPlaced(in: height) == min(whole, height), "room \(height)")
      }
    }

    /// The frame in which its room grows then lays out nothing.
    @Test(arguments: TextInRoom.long)
    func anOpenedTextIsLaidOutWholeOnce(text: TextInRoom) throws {
      let whole = text.wholeHeight()
      let label = text.label()
      _ = label.heightPlaced(in: TextInRoom.lowRoom)
      let wholeLayout = try #require(label.textLayout)
      let layouts = LayoutCount()
      wholeLayout.manager.delegate = layouts

      let height = label.heightPlaced(in: TextInRoom.highRoom)

      #expect(height == whole)
      #expect(layouts.count == 0)
      #expect(label.textLayout === wholeLayout)
      #expect(label.startLayout == nil)
    }

    @Test(arguments: TextInRoom.long.filter { !$0.isCutWithDots })
    func aChangedTextWithoutDotsIsLaidOutWhole(text: TextInRoom) {
      let label = text.changedLabel()

      _ = label.heightPlaced(in: TextInRoom.lowRoom)

      #expect(label.textLayout != nil)
      #expect(label.startLayout == nil)
    }

    /// The frame in which its room grows then lays out nothing.
    @Test(arguments: TextInRoom.longOnOneLineWithDots)
    func aChangedTextOnOneLineIsLaidOutWholeOnce(text: TextInRoom) throws {
      let label = text.changedLabel()
      _ = label.heightPlaced(in: TextInRoom.lowestRoom)
      let layouts = LayoutCount()
      try #require(label.textLayout).manager.delegate = layouts

      let height = label.heightPlaced(in: TextInRoom.highRoom)

      #expect(height == text.wholeHeight())
      #expect(layouts.count == 0)
      #expect(label.startLayout == nil)
    }

    /// Without a width nothing was laid out, so the text has not changed since.
    @Test(arguments: TextInRoom.longWithDots)
    func aTextFirstPlacedWithoutAWidthIsLaidOutWhole(text: TextInRoom) {
      let label = text.label()
      _ = label.heightPlaced(in: TextInRoom.lowRoom, width: 0)

      _ = label.heightPlaced(in: TextInRoom.lowRoom)

      #expect(label.textLayout != nil)
      #expect(label.startLayout == nil)
    }

    /// Its component asked for the size of the text, and gave it a narrower place.
    @Test(arguments: TextInRoom.longWithDots)
    func aTextMeasuredWholeNeedsNoStart(text: TextInRoom) {
      let label = text.changedLabel()
      _ = label.preferredSize(maximumWidth: TextInRoom.width)

      let height = label.heightPlaced(in: TextInRoom.lowRoom, width: TextInRoom.otherWidth)

      #expect(height == TextInRoom.lowRoom)
      #expect(label.startLayout == nil)
    }

    @Test(arguments: TextInRoom.longWithDots)
    func aChangedTextMuchLongerThanItsRoomIsNotLaidOutWhole(text: TextInRoom) throws {
      let label = text.changedLabel()

      let height = label.heightPlaced(in: TextInRoom.lowRoom)
      let isLaidOutWhole = label.textLayout != nil
      let letterCount = try #require(label.startLayout).letterCount

      #expect(height == TextInRoom.lowRoom)
      #expect(!isLaidOutWhole)
      #expect(2 * letterCount <= text.words.utf16.count)
      #expect(label.heightPlaced(in: TextInRoom.highRoom) == text.wholeHeight())
    }

    /// A room that changes its height alone, as in an animation, costs no layout of the text.
    @Test(arguments: TextInRoom.longWithDots)
    func aLowerRoomLaysOutNothing(text: TextInRoom) throws {
      let label = text.changedLabel()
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
    @Test(arguments: TextInRoom.longWithDots)
    func aGrowingRoomLaysOutTheWholeTextOnce(text: TextInRoom) throws {
      let whole = text.wholeHeight()
      let label = text.changedLabel()
      _ = label.heightPlaced(in: TextInRoom.lowRoom)
      try #require(label.startLayout != nil)

      let step: CGFloat = 40
      var height = TextInRoom.lowRoom
      while label.textLayout == nil, height < TextInRoom.highRoom {
        height += step
        #expect(label.heightPlaced(in: height) == min(whole, height))
      }
      let wholeLayout = try #require(label.textLayout)
      let layouts = LayoutCount()
      wholeLayout.manager.delegate = layouts

      for height in stride(from: height, through: TextInRoom.highRoom, by: step) {
        #expect(label.heightPlaced(in: height) == min(whole, height))
      }

      #expect(layouts.count == 0)
      #expect(label.textLayout === wholeLayout)
      #expect(label.startLayout == nil)
    }

    /// Two widths in turn, as of a phone that is turned to and fro.
    @Test(arguments: TextInRoom.longWithDots)
    func aWidthSeenBeforeLaysOutNothing(text: TextInRoom) throws {
      let label = text.changedLabel()
      let widths = [TextInRoom.width, TextInRoom.otherWidth]
      _ = label.heightPlaced(in: TextInRoom.lowRoom, width: widths[0])
      // The narrower width is filled by fewer letters.
      let start = try #require(label.startLayout)
      let heights = widths.map { label.heightPlaced(in: TextInRoom.lowRoom, width: $0) }
      let layouts = LayoutCount()
      start.manager.delegate = layouts

      let again = widths.map { label.heightPlaced(in: TextInRoom.lowRoom, width: $0) }

      #expect(again == heights)
      #expect(layouts.count == 0)
      #expect(label.startLayout === start)
    }

    /// The cache is full, and one of its widths gets the whole text for a higher room.
    @Test(arguments: [false, true])
    func aWidthMeasuredAnewForgetsNoOther(wasLowBefore: Bool) throws {
      let text = TextInRoom(
        words: String(repeating: "W", count: 500), overflow: NativeSwiftTextOverflow.ellipsis,
        maximumLines: .max)
      let label = text.changedLabel()
      let widths = (0..<NativeTextLabel.measurementCacheLimit)
        .map { TextInRoom.width - CGFloat($0) }
      let last = try #require(widths.last)
      for width in wasLowBefore ? widths : widths.dropLast() {
        _ = label.heightPlaced(in: TextInRoom.lowRoom, width: width)
      }
      _ = label.heightPlaced(in: .greatestFiniteMagnitude, width: last)
      let layouts = LayoutCount()
      try #require(label.textLayout).manager.delegate = layouts

      for width in widths { _ = label.heightPlaced(in: TextInRoom.lowRoom, width: width) }

      #expect(layouts.count == 0)
      #expect(label.startLayout == nil)
    }

    /// A letter is never cut from its marks, and all of this text is one letter.
    @Test(arguments: [TextInRoom.lowestRoom, TextInRoom.lowRoom])
    func aTextOfOneLetterWithManyMarksIsMeasuredOnce(room: CGFloat) {
      let marked = TextInRoom(
        words: "W" + String(repeating: "\u{301}", count: 600),
        overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: .max)
      let label = marked.changedLabel()

      let height = label.heightPlaced(in: room)

      #expect(height == min(marked.wholeHeight(), room))
      #expect(label.startLayout == nil)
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

    /// The old text fills the room, and the new one, as long as it, does not.
    @Test func aLongTextThatBecomesAnotherLongOneIsAsHighAsThat() {
      let manyLines = TextInRoom(
        words: String(repeating: "HO\n", count: 400), overflow: NativeSwiftTextOverflow.ellipsis,
        maximumLines: .max)
      let other = TextInRoom(
        words: TextInRoom.fewGlyphs, overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: .max)
      let label = manyLines.changedLabel()
      let room = other.wholeHeight() + 1
      _ = label.heightPlaced(in: room)
      let hadStart = label.startLayout != nil

      label.update(command: other.command, fontNames: [:])

      #expect(hadStart)
      #expect(label.heightPlaced(in: room) == other.wholeHeight())
    }

    @Test(arguments: TextInRoom.long)
    func aLongTextThatBecomesShortIsAsHighAsTheShortOne(long: TextInRoom) {
      let short = TextInRoom(
        words: "HO", overflow: NativeSwiftTextOverflow.clip, maximumLines: .max)
      let label = long.changedLabel()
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
#endif
