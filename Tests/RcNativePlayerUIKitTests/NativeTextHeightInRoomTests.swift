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
    private static let overflows = [
      NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.visible,
      NativeSwiftTextOverflow.ellipsis, NativeSwiftTextOverflow.startEllipsis,
      NativeSwiftTextOverflow.middleEllipsis,
    ]
    static let all = ([latin, "HO"] + higherLines + lineBreaks).flatMap { words in
      overflows.flatMap { overflow in
        [1, 2, 3, Int.max].map {
          TextInRoom(words: words, overflow: overflow, maximumLines: $0)
        }
      }
    }
    static let width: CGFloat = 120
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
