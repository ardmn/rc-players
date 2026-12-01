import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// The texts, boxes, styles and line limits of the Kotlin `RcLongTextTest` corpus, as text
/// snapshots a label shows.
enum NativeLongTextCorpus {
  /// A text's length in UTF-16 units: past the third prefix tried (1,024 x 4 x 4 = 16,384), so
  /// the search can run every step it takes before reaching the whole text.
  static let longTextUnits = 20_000

  /// `unit` repeated to about ``longTextUnits``.
  static func longText(_ unit: String) -> String {
    String(repeating: unit, count: longTextUnits / unit.utf16.count)
  }

  /// Words of a last line wider than the widest box at the smallest style.
  static let longLineWords = 400

  static let opaqueBlackARGB: UInt32 = 0xff00_0000

  static let unlimitedLines = Int.max

  /// The texts, by name: Kotlin's, with its fallback-font texts in every setting.
  static let texts: [(name: String, wholeText: String)] = [
    ("one word", longText("x")),
    ("words", longText("word ")),
    ("mixed", longText("Abc 123, déf-ghi; ")),
    ("lines", longText("line\n")),
    ("cjk", longText("漢字かな")),
    ("emoji", longText("😀👍🏽")),
    ("combining", longText("e\u{301}")),
    ("digits", longText("1234567890")),
    // A prefix of the short lines is narrower than the box, the whole text is not.
    (
      "short lines, then a long one",
      longText("ab\n") + String(repeating: "x ", count: longLineWords)
    ),
    ("arabic word", longText("ب")),
    ("arabic words", longText("كتاب ")),
    ("hebrew word", longText("א")),
    ("hebrew words", longText("שלום ")),
    ("both directions", longText("abc אבג 123 ")),
  ]

  /// Narrower than a word, square, and wider than tall.
  static let boxes = [
    CGSize(width: 37, height: 300), CGSize(width: 200, height: 200),
    CGSize(width: 400, height: 50),
  ]

  struct Style {
    let name: String
    let size: Float
    let alignment: NativeSwiftTextAlignment
  }

  /// Kotlin's styles but its line height and unspecified size, which a text snapshot has not.
  static let styles = [
    Style(name: "14 start", size: 14, alignment: .start),
    Style(name: "9 centred", size: 9, alignment: .center),
    Style(name: "20 justified", size: 20, alignment: .justify),
    Style(name: "12 end", size: 12, alignment: .end),
  ]

  struct LineLimit {
    let overflow: Int
    let maximumLines: Int
  }

  /// Unlimited and limited lines, each clipped and ellipsized.
  static let limits = [
    LineLimit(overflow: NativeSwiftTextOverflow.clip, maximumLines: unlimitedLines),
    LineLimit(overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: unlimitedLines),
    LineLimit(overflow: NativeSwiftTextOverflow.clip, maximumLines: 3),
    LineLimit(overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: 2),
  ]

  /// One box, style and line limit a text is shown in.
  struct Setting: CustomTestStringConvertible {
    let box: CGSize
    let style: Style
    let limit: LineLimit

    var testDescription: String {
      "\(box.width)x\(box.height), \(style.name), overflow \(limit.overflow), "
        + "\(limit.maximumLines) lines"
    }
  }

  /// Every box, style and line limit: 3 x 4 x 4 settings.
  static let settings: [Setting] = boxes.flatMap { box in
    styles.flatMap { style in
      limits.map { limit in Setting(box: box, style: style, limit: limit) }
    }
  }

  /// One text in one setting.
  struct Case: CustomTestStringConvertible {
    let textName: String
    let wholeText: String
    let setting: Setting

    var style: Style { setting.style }
    var limit: LineLimit { setting.limit }
    var box: CGSize { setting.box }
    var testDescription: String { "\(textName) in \(setting.testDescription)" }

    init(text: (name: String, wholeText: String), setting: Setting) {
      textName = text.name
      wholeText = text.wholeText
      self.setting = setting
    }
  }

  /// Every text in every setting: 14 x 48 cases.
  static let cases: [Case] = texts.flatMap { text in
    settings.map { setting in Case(text: text, setting: setting) }
  }

  /// The line cap that stops a text in a box of unbounded height.
  static let ellipsizedAtTwoLines = limits[3]

  static let defaultStyle = styles[0]
  static let unlimited = limits[0]

  static func snapshot(
    _ wholeText: String, style: Style = defaultStyle, limit: LineLimit = unlimited
  ) -> NativeSwiftTextSnapshot {
    NativeSwiftTextSnapshot(
      value: wholeText, colorARGB: opaqueBlackARGB, size: style.size,
      style: NativeSwiftFontStyle.normal, weight: NativeSwiftTextSnapshot.normalWeight,
      familyID: NativeTestWire.defaultFontFamilyID, alignment: style.alignment,
      overflow: limit.overflow,
      maximumLines: limit.maximumLines)
  }
}

/// What a platform's text label drew in a box.
struct NativeDrawnText: Equatable {
  /// The box's pixels.
  let pixels: Data
  /// The UTF-16 length of the text the label laid out.
  let shownUnits: Int
  /// The text the label gives VoiceOver.
  let accessibilityText: String?
}
