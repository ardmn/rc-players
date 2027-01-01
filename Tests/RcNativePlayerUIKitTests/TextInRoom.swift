#if canImport(UIKit)
  import RcNativePlayerCore
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A text of a width of 120 points, for rooms of many heights.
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
    static let fewGlyphs = String(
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
    static let longWithDots = long.filter(\.isCutWithDots)
    static let longOnOneLineWithDots = variants(of: longWords)
      .filter { $0.maximumLines == 1 && $0.isCutWithDots }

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
    static let otherWidth: CGFloat = 100
    static let lowRoom: CGFloat = 60
    /// Lower than one line.
    static let lowestRoom: CGFloat = 1
    /// Higher than any of these texts.
    static let highRoom: CGFloat = 20_000
    /// From less than a line to more than every line, by a third of a line of 19 points.
    static let heights = stride(from: CGFloat(5), through: 250, by: 6.5).map { $0 }

    var words: String
    var overflow: Int
    var maximumLines: Int

    var isCutWithDots: Bool {
      overflow != NativeSwiftTextOverflow.clip && overflow != NativeSwiftTextOverflow.visible
    }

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
      _ = label.heightPlaced(in: Self.lowestRoom)
      return label.preferredSize(maximumWidth: Self.width).height
    }

    /// A label that was placed with a short text before.
    @MainActor func changedLabel() -> NativeTextLabel {
      let label = TextInRoom(words: "HO", overflow: overflow, maximumLines: maximumLines).label()
      _ = label.heightPlaced(in: Self.lowestRoom)
      label.update(command: command, fontNames: [:])
      return label
    }

    @MainActor func label() -> NativeTextLabel {
      let label = NativeTextLabel(
        componentID: 1, commandIndex: 0, command: command, fontNames: [:])
      label.apply(documentScale: 1, layoutDensityScale: 1)
      return label
    }
  }

  extension NativeTextLabel {
    func heightPlaced(
      in height: CGFloat, width: CGFloat = TextInRoom.width
    ) -> CGFloat {
      layoutInComponent(
        bounds: CGRect(x: 0, y: 0, width: width, height: height), documentScale: 1,
        layoutDensityScale: 1, layoutDirection: .leftToRight)
      return frame.height
    }
  }
#endif
