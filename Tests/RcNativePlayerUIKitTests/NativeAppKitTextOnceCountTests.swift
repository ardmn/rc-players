#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// A text is laid out again only when its words, its font or its room change
  /// (AndroidX 81a15b38f0c7, `TextLayout.java:182-191`, `:506-595`).
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceCountTests {
    private nonisolated static let words = TextOnceWords.latin.rawValue
    private static let width: CGFloat = 180
    private static let widerWidth: CGFloat = 260

    /// A line of `words` in each container.
    struct Scene: CustomTestStringConvertible, Sendable {
      let container: TextOnceLine.Container
      let room: TextOnceLine.Room

      var testDescription: String { "\(container), \(room) width" }

      static let all = TextOnceLine.Container.allCases.flatMap { container in
        TextOnceLine.Room.allCases.map { Scene(container: container, room: $0) }
      }

      func document(
        words: String = TextOnceWords.latin.rawValue,
        neighbour: TextOnceLine.Neighbour = .box, changes: [TextOnceChange] = []
      ) -> TextOnceDocument {
        TextOnceDocument(
          words, lines: [TextOnceLine(container: container, room: room, neighbour: neighbour)],
          changes: changes)
      }
    }

    /// The new layout asks for the text again, and both its part and its label show what was kept.
    @Test(arguments: TextOnceLine.Container.allCases)
    func aTextOfFixedWidthIsNotLaidOutWhenTheWindowIsResized(
      container: TextOnceLine.Container
    ) throws {
      let scene = Scene(container: container, room: .fixed)
      let player = try TextOncePlayer(scene.document(), width: Self.width)
      let opened = try #require(try player.places().first)
      let sizes = try CountedTextSizes.standing(in: player)

      player.resize(width: Self.widerWidth)

      let resized = try #require(try player.places().first)
      #expect(resized.text.height == opened.text.height + CountedTextSizes.addedHeight)
      let openedLabel = try #require(opened.label)
      #expect(resized.label?.height == openedLabel.height + CountedTextSizes.addedHeight)
      #expect(sizes.laidOutWidths == [])
      #expect(try sizes.stands(in: player))
    }

    @Test func aTextWithoutRoomKeepsNothing() throws {
      let document = Scene(container: .row, room: .container).document()

      let player = try TextOncePlayer(document, width: 0)

      #expect(try player.textView().textSizes == nil)
    }

    /// The natural width and the width of the room, and the text's own for its label.
    @Test func aTextAsWideAsItsWordsIsLaidOutOnceInEachWidthItIsAskedIn() throws {
      let document = Scene(container: .leastWidth, room: .container).document()
      let player = try TextOncePlayer(document, width: Self.width)
      let sizes = CountedTextSizes()
      try player.textView().textSizes = sizes

      player.resize(width: Self.widerWidth)

      #expect(sizes.laidOutWidths.contains(.greatestFiniteMagnitude))
      #expect(Set(sizes.laidOutWidths).count == sizes.laidOutWidths.count)
    }

    /// A change the text does not read, or reads only for its colour.
    enum Elsewhere: CaseIterable {
      case pressThatChangesNothingShown, counterBesideTheText, colorOfTheText

      var neighbour: TextOnceLine.Neighbour { self == .counterBesideTheText ? .counter : .box }
      var change: TextOnceChange { self == .colorOfTheText ? .opacity(0.5) : .counter(2) }
    }

    @Test(arguments: Scene.all, Elsewhere.allCases)
    func aTextIsNotLaidOutWhenSomethingElseChanges(scene: Scene, elsewhere: Elsewhere) throws {
      let document = scene.document(neighbour: elsewhere.neighbour, changes: [elsewhere.change])
      let player = try TextOncePlayer(document, width: Self.width)
      let sizes = try CountedTextSizes.standing(in: player)

      try player.press(0)

      #expect(sizes.laidOutWidths == [])
      #expect(try sizes.stands(in: player))
    }

    @Test(arguments: Scene.all)
    func aTextIsNotLaidOutWhenAnotherTextGetsNewWords(scene: Scene) throws {
      let newWords = TextOnceWords.arabic.rawValue
      var document = scene.document(
        words: TextOnceWords.chinese.rawValue, changes: [.words(newWords)])
      document.lines.append(
        TextOnceLine(ownWords: Self.words, container: scene.container, room: scene.room))
      let player = try TextOncePlayer(document, width: Self.width)
      let sizes = try CountedTextSizes.standing(in: player, line: 1)

      try player.press(0)

      #expect(sizes.laidOutWidths == [])
      #expect(try sizes.stands(in: player, line: 1))
    }

    private nonisolated static let largeSize: Float = 20
    private nonisolated static let boldWeight: Float = 700
    private nonisolated static let narrowWidth: Float = 70

    /// A change of the words, the font or the room.
    @Test(
      arguments: [
        .words(TextOnceWords.arabic.rawValue), .size(largeSize), .weight(boldWeight),
        .fixedWidth(narrowWidth),
      ] as [TextOnceChange])
    func aChangedTextIsLaidOutOnce(change: TextOnceChange) throws {
      let scene = Scene(container: .row, room: .fixed)
      let player = try TextOncePlayer(scene.document(changes: [change]), width: Self.width)
      let sizes = try CountedTextSizes.standing(in: player)

      try player.press(0)

      #expect(sizes.laidOutWidths.count == 1)
      #expect(try sizes.stands(in: player))
    }
  }
#endif
