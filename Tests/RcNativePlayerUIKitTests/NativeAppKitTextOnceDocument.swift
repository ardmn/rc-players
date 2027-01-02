#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// Words that break, shape or measure in their own way.
  enum TextOnceWords: String, CaseIterable, Sendable {
    case latin = "The quick brown fox jumps over the lazy dog near the river"
    case unbreakable = "Donaudampfschifffahrtselektrizitätenhauptbetriebswerk"
    case arabic = "الثعلب البني السريع يقفز فوق الكلب الكسول قرب النهر"
    case thai = "สุนัขจิ้งจอกสีน้ำตาลกระโดดข้ามสุนัขขี้เกียจใกล้แม่น้ำ"
    case chinese = "敏捷的棕色狐狸跳过了河边那只懒惰的狗然后继续向前跑"
    case emoji = "👩‍👩‍👧‍👦 family 🇦🇲 flag 👍🏽 thumb e\u{301}a\u{308} marks"
    case twoDirections = "Order 42 الثعلب البني for the fox السريع today"
    case lineBreaks = "First line\nsecond, a longer line\n\nlast"
    case tabsAndSpaces = "One\ttwo   three \t four   "
    case short = "Word"
    case empty = ""
    case onlyLineBreaks = "\n\n"
  }

  /// A change a press makes while the document plays.
  enum TextOnceChange: Hashable, Sendable {
    /// Of every line without words of its own.
    case words(String)
    case size(Float)
    case weight(Float)
    case family(String)
    case fixedWidth(Float)
    case opacity(Float)
    /// Only the counters beside the texts read it.
    case counter(Float)
  }

  /// A text and what stands after it, in a container of their own.
  struct TextOnceLine: Equatable, Sendable {
    enum Container: CaseIterable, Sendable {
      case row, column
      /// A column as wide as its text needs at least, or at most.
      case leastWidth, greatestWidth
      /// A row with the text in a box that only places it, which the player gives no view.
      case aligningBox
    }

    /// What the text may take.
    enum Room: CaseIterable, Sendable {
      case container
      /// `TextOnceValues.fixedWidth`.
      case fixed
    }

    enum Neighbour: Sendable {
      case box, counter
    }

    enum Marquee: Sendable {
      case none
      /// Waits longer than any test, so that two players show it alike at any moment.
      case waiting
      case moving
    }

    enum Writer: Sendable {
      case plain
      /// Takes the largest size that fits `TextOnceDocument.autosizeHeight`.
      case autosize
    }

    static let noLimit = Int(Int32.max)
    static let limits = [1, 2, 3, noLimit]  // lint-ok: R13 numbers of lines
    static let overflows = [
      NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.visible,
      NativeSwiftTextOverflow.ellipsis, NativeSwiftTextOverflow.startEllipsis,
      NativeSwiftTextOverflow.middleEllipsis,
    ]

    /// Nil for the words of the document.
    var ownWords: String?
    var limit = noLimit
    var overflow = NativeSwiftTextOverflow.clip
    var container = Container.row
    var room = Room.container
    var neighbour = Neighbour.box
    var writer = Writer.plain
    var marquee = Marquee.none
    /// The text has one of three equal shares of its row.
    var isInThird = false

    var hasDots: Bool {
      overflow != NativeSwiftTextOverflow.clip && overflow != NativeSwiftTextOverflow.visible
    }
  }

  /// What the presses of a document change.
  struct TextOnceValues: Sendable {
    static let systemFamily = "sans-serif"

    var words: String
    var size: Float = 16
    var weight = NativeSwiftTextSnapshot.normalWeight
    var family = systemFamily
    var fixedWidth: Float = 120
    var opacity: Float = 1
    var counter: Float = 1
  }

  /// Lines of texts below each other, and a button for each change.
  struct TextOnceDocument: Sendable {
    static let autosizeHeight: Float = 40
    static let neighbourSide: Float = 10

    var lines: [TextOnceLine]
    var measureVersion: Int
    var changes: [TextOnceChange]
    var values: TextOnceValues

    init(
      _ words: String, lines: [TextOnceLine],
      measureVersion: Int = NativeSwiftMeasureVersion.compositional, changes: [TextOnceChange] = []
    ) {
      values = TextOnceValues(words: words)
      self.lines = lines
      self.measureVersion = measureVersion
      self.changes = changes
    }

    /// Each overflow with each limit.
    static func everyOverflowAndLimit(
      _ words: String, container: TextOnceLine.Container = .row,
      room: TextOnceLine.Room = .container,
      neighbour: TextOnceLine.Neighbour = .box
    ) -> TextOnceDocument {
      TextOnceDocument(
        words,
        lines: TextOnceLine.overflows.flatMap { overflow in
          TextOnceLine.limits.map { limit in
            TextOnceLine(
              limit: limit, overflow: overflow, container: container, room: room,
              neighbour: neighbour)
          }
        })
    }

    /// Each overflow once and each limit, paired in another way for each of the words: all of them
    /// together have every pair.
    static func somePairsOfOverflowAndLimit(
      _ words: TextOnceWords, container: TextOnceLine.Container = .row
    ) throws -> TextOnceDocument {
      let wordsIndex = try #require(TextOnceWords.allCases.firstIndex(of: words))
      return TextOnceDocument(
        words.rawValue,
        lines: TextOnceLine.overflows.enumerated().map { index, overflow in
          TextOnceLine(
            limit: TextOnceLine.limits[(wordsIndex + index) % TextOnceLine.limits.count],
            overflow: overflow, container: container)
        })
    }

    /// The document that starts as this one is after a press of `change`.
    func applying(_ change: TextOnceChange) -> TextOnceDocument {
      var changed = self
      switch change {
      case .words(let words): changed.values.words = words
      case .size(let size): changed.values.size = size
      case .weight(let weight): changed.values.weight = weight
      case .family(let family): changed.values.family = family
      case .fixedWidth(let width): changed.values.fixedWidth = width
      case .opacity(let opacity): changed.values.opacity = opacity
      case .counter(let counter): changed.values.counter = counter
      }
      return changed
    }
  }

  /// The components of a document.
  enum TextOnceIDs {
    private static let firstContainer = 1_000
    private static let firstText = 2_000
    private static let firstNeighbour = 3_000
    private static let firstButton = 4_000
    private static let firstBox = 5_000
    private static let firstSpare = 6_000
    static func container(_ line: Int) -> Int { firstContainer + line }
    static func text(_ line: Int) -> Int { firstText + line }
    static func box(_ line: Int) -> Int { firstBox + line }
    static func neighbour(_ line: Int) -> Int { firstNeighbour + line }
    static func spare(_ line: Int) -> Int { firstSpare + line }
    static func button(_ change: Int) -> Int { firstButton + change }
    static let column = 10
  }
#endif
