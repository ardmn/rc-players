#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  @MainActor struct NativeMacTextSizesTests {
    private nonisolated static let roomWidth: CGFloat = 200
    private static let textWidth: CGFloat = 150
    private static let words = "words"
    private static let font = NSFont.systemFont(ofSize: 12)

    private let sizes = NativeMacTextSizes()

    /// The widths that had to be laid out to answer `widths`, one after another.
    private func laidOut(
      _ widths: [CGFloat], words: String = words, font: NSFont = font
    ) -> [CGFloat] {
      widths.filter { width in
        var isLaidOut = false
        let size = sizes.size(of: words, font: font, within: width) {
          isLaidOut = true
          return Self.block(within: width)
        }
        #expect(size == Self.block(within: width))
        return isLaidOut
      }
    }

    /// Another block for each width.
    private static func block(within width: CGFloat) -> CGSize { CGSize(width: width, height: 14) }

    @Test func theWidthsOfALayoutAreLaidOutOnce() {
      let widths = [.greatestFiniteMagnitude, Self.roomWidth, Self.textWidth]

      #expect(laidOut(widths) == widths)
      #expect(laidOut(widths + widths.reversed()) == [])
    }

    @Test func aFourthWidthTakesThePlaceOfTheOneAskedForLongestAgo() {
      let naturalWidth = CGFloat.greatestFiniteMagnitude
      let newRoomWidth: CGFloat = 100
      _ = laidOut([naturalWidth, Self.roomWidth, Self.textWidth])

      #expect(laidOut([naturalWidth, newRoomWidth]) == [newRoomWidth])

      #expect(laidOut([newRoomWidth, naturalWidth, Self.textWidth]) == [])
      #expect(laidOut([Self.roomWidth]) == [Self.roomWidth])
    }

    @Test(arguments: [roomWidth.nextDown, roomWidth.nextUp])
    func aBlockAnswersNoOtherWidth(otherWidth: CGFloat) {
      _ = laidOut([Self.roomWidth])

      #expect(laidOut([otherWidth]) == [otherWidth])
    }

    @Test func otherWordsAndAnotherFontAreLaidOut() {
      let widths = [Self.roomWidth, Self.textWidth]
      let largerFont = NSFont.systemFont(ofSize: 20)
      _ = laidOut(widths)

      #expect(laidOut(widths, words: "other") == widths)
      #expect(laidOut(widths, words: "other", font: largerFont) == widths)
      #expect(laidOut(widths) == widths)
    }
  }
#endif
