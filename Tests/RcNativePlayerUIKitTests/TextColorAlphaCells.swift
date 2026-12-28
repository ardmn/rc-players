#if canImport(UIKit)
  import Foundation
  import Testing

  /// The operations that show a text.
  enum AlphaTextOperation: CaseIterable, CustomTestStringConvertible {
    case textLayout, coreText, styledCoreText, autosizeCoreText

    var testDescription: String {
      switch self {
      case .textLayout: "TextLayout"
      case .coreText: "CoreText"
      case .styledCoreText: "CoreText coloured by its TextStyle"
      case .autosizeCoreText: "CoreText autosize"
      }
    }
  }

  /// Where a text's colour comes from.
  enum AlphaColorSource: CaseIterable, CustomTestStringConvertible {
    case literal, constantID, lightThemeID, darkThemeID, expressionID, hostNamedID

    var testDescription: String {
      switch self {
      case .literal: "a literal"
      case .constantID: "a constant's id"
      case .lightThemeID: "a theme pair's id, in light"
      case .darkThemeID: "a theme pair's id, in dark"
      case .expressionID: "an expression's id"
      case .hostNamedID: "the id of a colour the host sets"
      }
    }
  }

  /// A 32-bit ARGB colour as the wire holds it.
  struct WireColor: Hashable, CustomTestStringConvertible {
    let argb: UInt32

    static let opaqueBlack = WireColor(argb: 0xFF00_0000)
    /// The bit each channel of `0xAARRGGBB` starts at.
    private static let blueShift = 0
    private static let greenShift = blueShift + UInt8.bitWidth
    private static let redShift = greenShift + UInt8.bitWidth
    private static let alphaShift = redShift + UInt8.bitWidth
    private static let withoutAlpha: UInt32 = (1 << alphaShift) - 1
    /// Three different channels, so a swapped or lost one shows.
    static let opaqueSlateBlue = WireColor(argb: 0xFF33_6699)

    /// Nothing, the smallest step, 30 %, half and full.
    static let testedAlphas: [UInt8] = [0x00, 0x01, thirtyPercent, half, 0xFF]
    static let thirtyPercent: UInt8 = 0x4D
    static let half: UInt8 = 0x80
    /// Every tested alpha of one colour, `00RRGGBB` included, and the all-zero word.
    static let tested =
      testedAlphas.map { opaqueSlateBlue.withAlpha($0) } + [opaqueBlack.withAlpha(0)]

    /// Red, green, blue and alpha, in 0...1.
    var channels: [CGFloat] {
      [Self.redShift, Self.greenShift, Self.blueShift, Self.alphaShift].map { shift in
        CGFloat(UInt8(truncatingIfNeeded: argb >> shift)) / CGFloat(UInt8.max)
      }
    }
    var wireWord: Int { Int(Int32(bitPattern: argb)) }
    var testDescription: String {
      let digits = String(argb, radix: 16, uppercase: true)
      return String(repeating: "0", count: 8 - digits.count) + digits
    }

    func withAlpha(_ alpha: UInt8) -> WireColor {
      WireColor(argb: argb & Self.withoutAlpha | UInt32(alpha) << Self.alphaShift)
    }
  }

  /// One text operation, colour source and colour.
  struct TextAlphaCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let source: AlphaColorSource
    let color: WireColor

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      AlphaColorSource.allCases.flatMap { source in
        WireColor.tested.map { TextAlphaCell(operation: operation, source: source, color: $0) }
      }
    }

    var testDescription: String {
      "\(color.testDescription) from \(source.testDescription), \(operation.testDescription)"
    }
  }

  /// What a text shows.
  enum TextContent: CaseIterable, CustomTestStringConvertible {
    case letters, emoji, lettersAndEmoji
    /// A letter with two strokes (U+0336), each a glyph of its own. The system's font decides how
    /// many of the three lie on one pixel: two on iOS 26.4, three on iOS 27.2.
    case twiceStruckLetter
    /// U+2588, all ink, so that its middle is far from any edge.
    case filledBlock

    /// The texts whose glyphs do not overlap, so that each pixel fades by the alpha.
    static let withoutOverlap: [TextContent] = [.letters, .emoji, .lettersAndEmoji]

    var text: String {
      switch self {
      case .letters: "HI"
      case .emoji: "😀"
      case .lettersAndEmoji: "HI😀"
      case .twiceStruckLetter: "O\u{336}\u{336}"
      case .filledBlock: "\u{2588}"
      }
    }
    var hasAColorGlyph: Bool { self == .emoji || self == .lettersAndEmoji }
    var testDescription: String { text }
  }

  /// What surrounds the text.
  enum TextSurroundings {
    case nothing
    case halfAlphaLayer
    case yellowBackground
    /// The text leaves through a function that draws it into a bitmap, then draws the bitmap
    /// below the text's own place.
    case offscreenTargetWhileLeaving

    static let withTheTextInItsPlace: [TextSurroundings] = [
      .nothing, .halfAlphaLayer, .yellowBackground,
    ]
  }

  /// One picture of a black text.
  struct TextPictureCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let content: TextContent
    let surroundings: TextSurroundings
    let alpha: UInt8

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      TextContent.withoutOverlap.flatMap { content in
        TextSurroundings.withTheTextInItsPlace.flatMap { surroundings in
          WireColor.testedAlphas.map {
            TextPictureCell(
              operation: operation, content: content, surroundings: surroundings, alpha: $0)
          }
        }
      }
    }

    var testDescription: String {
      "\(content.testDescription) at \(alpha), \(surroundings), \(operation.testDescription)"
    }
  }

  /// One black text drawn through a bitmap.
  struct TextBitmapCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let content: TextContent
    let alpha: UInt8

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      [TextContent.filledBlock, .emoji].flatMap { content in
        WireColor.testedAlphas.map {
          TextBitmapCell(operation: operation, content: content, alpha: $0)
        }
      }
    }

    var testDescription: String {
      "\(content.testDescription) at \(alpha), \(operation.testDescription)"
    }
  }

  /// One text whose alpha the host changes.
  struct TextPlayCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let source: AlphaColorSource
    let content: TextContent

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      [AlphaColorSource.hostNamedID, .expressionID].flatMap { source in
        TextContent.withoutOverlap.map {
          TextPlayCell(operation: operation, source: source, content: $0)
        }
      }
    }

    var testDescription: String {
      "\(content.testDescription) from \(source.testDescription), \(operation.testDescription)"
    }
  }

  /// One text VoiceOver should find.
  struct AccessibleTextCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let content: TextContent
    let alpha: UInt8

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      [TextContent.letters, .lettersAndEmoji].flatMap { content in
        WireColor.testedAlphas.map {
          AccessibleTextCell(operation: operation, content: content, alpha: $0)
        }
      }
    }

    var testDescription: String {
      "\(content.testDescription) at \(alpha), \(operation.testDescription)"
    }
  }

  /// A text and its colour at one moment of play.
  struct ShownText: Hashable, CustomStringConvertible {
    let content: TextContent
    let color: WireColor

    /// Two texts, one with a colour glyph, in two colours, at nothing, 30 % and full.
    static let all = [TextContent.letters, .lettersAndEmoji].flatMap { content in
      [WireColor.opaqueBlack, .opaqueSlateBlue].flatMap { opaqueColor in
        [UInt8.min, WireColor.thirtyPercent, .max].map {
          ShownText(content: content, color: opaqueColor.withAlpha($0))
        }
      }
    }
    /// The same two texts in black, at nothing, half and full.
    static let allInBlack = [TextContent.letters, .lettersAndEmoji].flatMap { content in
      [UInt8.min, WireColor.half, .max].map {
        ShownText(content: content, color: .opaqueBlack.withAlpha($0))
      }
    }

    var description: String { "\(content.text) in \(color.testDescription)" }
  }

  /// A change of the text, its colour, its alpha, or several of them, in one frame.
  struct TextChangeCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let previous: ShownText
    let next: ShownText

    static let all = changes(among: ShownText.all)
    static let allInBlack = changes(among: ShownText.allInBlack)

    var testDescription: String { "\(previous) to \(next), \(operation.testDescription)" }

    /// Every ordered pair of two different `states`, for every operation.
    private static func changes(among states: [ShownText]) -> [TextChangeCell] {
      AlphaTextOperation.allCases.flatMap { operation in
        states.flatMap { previous in
          states.filter { $0 != previous }.map {
            TextChangeCell(operation: operation, previous: previous, next: $0)
          }
        }
      }
    }
  }
#endif
