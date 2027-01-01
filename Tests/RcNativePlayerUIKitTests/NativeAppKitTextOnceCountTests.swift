#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// A text is laid out again only when its words, its font or its room change
  /// (AndroidX 81a15b38f0c7, `TextLayout.java:182-191`, `:506-595`).
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceCountTests {
    private nonisolated static let words = TextOnceWords.latin.rawValue
    private static let width = 180
    private static let widerWidth = 260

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

    @Test(arguments: Scene.all)
    func anOpenedTextIsLaidOutOnce(scene: Scene) throws {
      let document = scene.document()

      let layouts = try TextLayoutCounter.layouts(of: Self.words) {
        _ = try TextOncePlayer(document, width: Self.width)
      }

      #expect(layouts == 1)
    }

    @Test(arguments: TextOnceLine.overflows, TextOnceLine.limits)
    func aTextOfAnyOverflowAndLimitIsLaidOutOnce(overflow: Int, limit: Int) throws {
      let document = TextOnceDocument(
        Self.words, lines: [TextOnceLine(limit: limit, overflow: overflow, room: .fixed)])

      let layouts = try TextLayoutCounter.layouts(of: Self.words) {
        _ = try TextOncePlayer(document, width: Self.width)
      }

      #expect(layouts == 1)
    }

    @Test(arguments: TextOnceLine.Container.allCases)
    func aTextOfFixedWidthIsNotLaidOutWhenTheWindowIsResized(
      container: TextOnceLine.Container
    ) throws {
      let scene = Scene(container: container, room: .fixed)
      let player = try TextOncePlayer(scene.document(), width: Self.width)

      let layouts = try TextLayoutCounter.layouts(of: Self.words) {
        player.resize(width: Self.widerWidth)
      }

      #expect(layouts == 0)
    }

    @Test(arguments: TextOnceLine.Container.allCases)
    func aTextOnOneLineIsNotLaidOutInMoreRoom(container: TextOnceLine.Container) throws {
      let short = TextOnceWords.short.rawValue
      let scene = Scene(container: container, room: .container)
      let player = try TextOncePlayer(scene.document(words: short), width: Self.width)

      let layouts = try TextLayoutCounter.layouts(of: short) {
        player.resize(width: Self.widerWidth)
      }

      withKnownIssue("a wider room than a text was measured in lays it out once more") {
        #expect(layouts == 0)
      } when: {
        container == .row || container == .column
      }
    }

    @Test(arguments: TextOnceLine.Container.allCases)
    func aTextIsNotLaidOutAgainAtAWidthItHadBefore(container: TextOnceLine.Container) throws {
      let scene = Scene(container: container, room: .container)
      let player = try TextOncePlayer(scene.document(), width: Self.width)
      player.resize(width: Self.widerWidth)

      let layouts = try TextLayoutCounter.layouts(of: Self.words) {
        player.resize(width: Self.width)
      }

      #expect(layouts == 0)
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

      let layouts = try TextLayoutCounter.layouts(of: Self.words) { try player.press(0) }

      #expect(layouts == 0)
    }

    @Test(arguments: Scene.all)
    func aTextIsNotLaidOutWhenAnotherTextGetsNewWords(scene: Scene) throws {
      let newWords = TextOnceWords.arabic.rawValue
      var document = scene.document(
        words: TextOnceWords.chinese.rawValue, changes: [.words(newWords)])
      document.lines.append(
        TextOnceLine(ownWords: Self.words, container: scene.container, room: scene.room))
      let player = try TextOncePlayer(document, width: Self.width)

      let layouts = try TextLayoutCounter.layouts(of: Self.words) { try player.press(0) }

      #expect(layouts == 0)
    }

    private nonisolated static let largeSize: Float = 20
    private nonisolated static let boldWeight: Float = 700
    private nonisolated static let narrowWidth: Float = 70

    /// A change of the words, the font or the room, and the words the text has then.
    @Test(
      arguments: [
        .words(TextOnceWords.arabic.rawValue), .size(largeSize), .weight(boldWeight),
        .fixedWidth(narrowWidth),
      ] as [TextOnceChange])
    func aChangedTextIsLaidOutOnce(change: TextOnceChange) throws {
      let scene = Scene(container: .row, room: .fixed)
      let player = try TextOncePlayer(scene.document(changes: [change]), width: Self.width)
      let changedWords = player.document.applying(change).values.words

      let layouts = try TextLayoutCounter.layouts(of: changedWords) { try player.press(0) }

      #expect(layouts == 1)
    }

    /// The frames of a capture move the marquee; the text above it stands still.
    @Test func aTextIsNotLaidOutWhileAMarqueeMoves() throws {
      var document = Scene(container: .row, room: .fixed).document()
      document.lines.append(
        TextOnceLine(
          ownWords: TextOnceWords.unbreakable.rawValue, limit: 1, room: .fixed, marquee: .moving))
      let oneFrame = 1
      let manyFrames = 10
      func layouts(frames: Int) throws -> Int {
        try TextLayoutCounter.layouts(of: Self.words) {
          defer { CATransaction.flush() }
          _ = try NativeAppKitWindowController.measureEvidence(
            data: document.wireData, fixture: "marquee", iterations: 1, frames: frames,
            executionLimits: .init())
        }
      }

      let layoutsOfOneFrame = try layouts(frames: oneFrame)
      let layoutsOfManyFrames = try layouts(frames: manyFrames)

      #expect(layoutsOfManyFrames == layoutsOfOneFrame)
    }
  }
#endif
