import Foundation
import Testing

@testable import RcNativePlayerCore

/// AndroidX's `TextStyle` tests: a `CoreText` takes its style chain as AndroidX's `CoreText` does,
/// on the fields the text snapshot carries (colour, size, weight, alignment, overflow, max lines).
@Suite struct NativeSwiftTextStyleTests {
  private typealias Property = NativeSwiftTextProperty
  private typealias Documents = TextStyleDocuments

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleSerialization).
  @Test func aTextStyleReadsEveryPropertyAndroidXWrites() throws {
    let style: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.serializedStyleID), Documents.color(Documents.red),
      .float(Property.fontSize, Documents.serializedFontSize),
      .float(Property.fontWeight, Documents.bold),
      .integer(Property.textAlign, NativeSwiftTextAlignment.center.rawValue),
      .integer(Property.overflow, NativeSwiftTextOverflow.ellipsis),
      .integer(Property.maxLines, Documents.serializedMaxLines),
      .float(Property.letterSpacing, Documents.serializedLetterSpacing),
      .float(Property.lineHeightAdd, Documents.serializedLineHeightAdd),
      .float(Property.lineHeightMultiplier, Documents.serializedLineHeightMultiplier),
      .integer(Property.breakStrategy, Documents.breakStrategyHighQuality),
      .integer(Property.hyphenationFrequency, Documents.hyphenationFrequencyFull),
      .integer(Property.justificationMode, Documents.justificationModeInterCharacter),
      .boolean(Property.underline, true),
    ]

    let text = try Documents.text(styles: [style], styleID: Documents.serializedStyleID)

    #expect(text.colorARGB == Documents.red)
    #expect(text.size == Documents.serializedFontSize)
    #expect(text.weight == Documents.bold)
    #expect(text.alignment == .center)
    #expect(text.overflow == NativeSwiftTextOverflow.ellipsis)
    #expect(text.maximumLines == Documents.serializedMaxLines)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleDefaults).
  @Test func aTextStyleWithDefaultsLeavesTheRestUnset() throws {
    let style: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.serializedStyleID), Documents.color(Documents.black),
      .float(Property.fontSize, Documents.defaultFontSize),
      .float(Property.fontWeight, Documents.defaultFontWeight),
    ]

    let text = try Documents.text(styles: [style], styleID: Documents.serializedStyleID)

    #expect(text.colorARGB == Documents.black)
    #expect(text.size == Documents.defaultFontSize)
    #expect(text.weight == Documents.defaultFontWeight)
    // No alignment in the style: the CoreText keeps its own, TEXT_ALIGN_LEFT.
    #expect(text.alignment == .left)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStyleInheritance).
  @Test func aChildStyleInheritsWhatItLeavesUnset() throws {
    let parent: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.parentStyleID), Documents.color(Documents.red),
      .float(Property.fontSize, Documents.serializedFontSize),
      .float(Property.fontWeight, Documents.bold), .boolean(Property.underline, true),
    ]
    let child: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.childStyleID), Documents.color(Documents.green),
      .integer(Property.textStyleID, Documents.parentStyleID),
    ]

    let text = try Documents.text(styles: [parent, child], styleID: Documents.childStyleID)

    #expect(text.colorARGB == Documents.green)
    #expect(text.size == Documents.serializedFontSize)
    #expect(text.weight == Documents.bold)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testCoreTextIntegration).
  @Test func aCoreTextLeftAtItsDefaultsTakesItsStyle() throws {
    let style: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.integrationStyleID),
      Documents.color(Documents.green), .float(Property.fontSize, Documents.integrationFontSize),
      .integer(Property.fontStyle, NativeSwiftFontStyle.italic),
      .float(Property.fontWeight, Documents.blackWeight),
      .integer(Property.textAlign, NativeSwiftTextAlignment.right.rawValue),
      .integer(Property.overflow, NativeSwiftTextOverflow.visible),
      .integer(Property.maxLines, Documents.integrationMaxLines),
      .float(Property.letterSpacing, Documents.integrationLetterSpacing),
      .float(Property.lineHeightAdd, Documents.integrationLineHeightAdd),
      .float(Property.lineHeightMultiplier, Documents.integrationLineHeightMultiplier),
      .integer(Property.breakStrategy, Documents.breakStrategyBalanced),
      .integer(Property.hyphenationFrequency, Documents.hyphenationFrequencyNormal),
      .integer(Property.justificationMode, Documents.justificationModeInterWord),
      .boolean(Property.underline, true), .boolean(Property.strikethrough, true),
      .boolean(Property.autosize, false),
    ]

    let text = try Documents.text(styles: [style], styleID: Documents.integrationStyleID)

    #expect(text.colorARGB == Documents.green)
    #expect(text.size == Documents.integrationFontSize)
    #expect(text.weight == Documents.blackWeight)
    #expect(text.alignment == .right)
    #expect(text.overflow == NativeSwiftTextOverflow.visible)
    #expect(text.maximumLines == Documents.integrationMaxLines)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleTest.kt (testTextStylePrecedence).
  @Test func aCoreTextsOwnValueWinsOverItsStyle() throws {
    let style: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.precedenceStyleID),
      Documents.color(Documents.green), .float(Property.fontSize, Documents.precedenceFontSize),
      .float(Property.fontWeight, Documents.blackWeight),
      .integer(Property.textAlign, NativeSwiftTextAlignment.center.rawValue),
      .integer(Property.overflow, NativeSwiftTextOverflow.ellipsis), .integer(Property.maxLines, 1),
    ]

    let text = try Documents.text(
      styles: [style], styleID: Documents.precedenceStyleID, own: [Documents.color(Documents.red)])

    #expect(text.colorARGB == Documents.red)
    #expect(text.size == Documents.precedenceFontSize)
    #expect(text.weight == Documents.blackWeight)
    #expect(text.overflow == NativeSwiftTextOverflow.ellipsis)
    #expect(text.maximumLines == 1)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testCoreTextFontSizeInheritance).
  @Test func aStylesExplicitDefaultSizeHidesItsParentsSize() throws {
    let grandparent = Documents.fullStyle(
      id: Documents.grandparentStyleID, fontSize: Documents.grandparentFontSize,
      fontWeight: Documents.normalWeight)
    let parent = Documents.fullStyle(
      id: Documents.parentStyleID, fontSize: Documents.defaultFontSize,
      fontWeight: Documents.defaultFontWeight, parentID: Documents.grandparentStyleID)

    let text = try Documents.text(styles: [grandparent, parent], styleID: Documents.parentStyleID)

    #expect(text.size == Documents.defaultFontSize)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testDeepInheritance).
  @Test func aStyleInheritsThroughEveryAncestor() throws {
    let grandparent: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.grandparentStyleID), Documents.color(Documents.red),
      .float(Property.fontSize, Documents.inheritedFontSize),
      .float(Property.fontWeight, Documents.normalWeight),
    ]
    let parent: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.parentStyleID), Documents.color(Documents.green),
      .integer(Property.textStyleID, Documents.grandparentStyleID),
    ]
    let child: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.childStyleID),
      .float(Property.fontSize, Documents.precedenceFontSize),
      .integer(Property.textStyleID, Documents.parentStyleID),
    ]

    let text = try Documents.text(
      styles: [grandparent, parent, child], styleID: Documents.childStyleID)

    #expect(text.size == Documents.precedenceFontSize)
    #expect(text.colorARGB == Documents.green)
    #expect(text.weight == Documents.normalWeight)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/TextStyleInheritanceTest.kt (testPrecedenceWithExplicitDefaults).
  @Test func aChildsExplicitDefaultValuesWinOverItsParent() throws {
    let parent = Documents.fullStyle(
      id: Documents.parentStyleID, fontSize: Documents.inheritedFontSize,
      fontWeight: Documents.bold, color: Documents.red, underline: true)
    let child: [TextStyleDocuments.Value] = [
      .integer(Property.componentID, Documents.childStyleID), Documents.color(Documents.black),
      .boolean(Property.underline, false), .integer(Property.textStyleID, Documents.parentStyleID),
    ]

    let text = try Documents.text(styles: [parent, child], styleID: Documents.childStyleID)

    #expect(text.colorARGB == Documents.black)
    #expect(text.size == Documents.inheritedFontSize)
    #expect(text.weight == Documents.bold)
  }
}

/// `TextStyle` and `CoreText` documents written as AndroidX writes them: a style carries the
/// properties its writer set, and a `CoreText` only the values that differ from its defaults.
enum TextStyleDocuments {
  typealias Property = NativeSwiftTextProperty

  /// One property of a `TextStyle` or `CoreText` parameter list.
  enum Value {
    case integer(Int, Int)
    case float(Int, Float)
    case boolean(Int, Bool)
  }

  /// AndroidX `TextStyle.DEFAULT_FONT_SIZE` and `DEFAULT_FONT_WEIGHT` (TextStyle.java:45-46).
  static let defaultFontSize: Float = 36
  static let defaultFontWeight: Float = 400
  /// AndroidX `CoreText`'s `BREAK_STRATEGY_*`, `HYPHENATION_FREQUENCY_*` and
  /// `JUSTIFICATION_MODE_*` values the source tests use.
  static let breakStrategyHighQuality = 1
  static let breakStrategyBalanced = 2
  static let hyphenationFrequencyNormal = 1
  static let hyphenationFrequencyFull = 2
  static let justificationModeInterWord = 1
  static let justificationModeInterCharacter = 2
  /// The source tests' style ids, ARGB colours, sizes, weights and spacings.
  static let serializedStyleID = 42
  static let grandparentStyleID = 1
  static let parentStyleID = 2
  static let childStyleID = 3
  static let integrationStyleID = 100
  static let precedenceStyleID = 101
  static let red: UInt32 = 0xFFFF_0000
  static let green: UInt32 = 0xFF00_FF00
  static let black: UInt32 = 0xFF00_0000
  static let normalWeight: Float = 400
  static let bold: Float = 700
  static let blackWeight: Float = 900
  static let serializedFontSize: Float = 24
  static let serializedMaxLines = 10
  static let serializedLetterSpacing: Float = 0.5
  static let serializedLineHeightAdd: Float = 2
  static let serializedLineHeightMultiplier: Float = 1.5
  static let integrationFontSize: Float = 32
  static let integrationMaxLines = 5
  static let integrationLetterSpacing: Float = 1.2
  static let integrationLineHeightAdd: Float = 4
  static let integrationLineHeightMultiplier: Float = 2
  static let precedenceFontSize: Float = 50
  static let inheritedFontSize: Float = 30
  static let grandparentFontSize: Float = 42

  static let documentSide = 100
  static let textID = 5
  static let rootComponentID = 1
  /// AndroidX's "none" for an id or a size bound.
  static let unset = -1

  /// A style setting every property, the rest at `CoreText`'s defaults, as
  /// TextStyleInheritanceTest's full constructor does.
  static func fullStyle(
    id: Int, fontSize: Float, fontWeight: Float, color argb: UInt32 = black,
    underline: Bool = false, parentID: Int? = nil
  ) -> [Value] {
    [
      .integer(Property.componentID, id), color(argb),
      .integer(Property.colorID, unset), .float(Property.fontSize, fontSize),
      .float(Property.minFontSize, Float(unset)), .float(Property.maxFontSize, Float(unset)),
      .integer(Property.fontStyle, NativeSwiftFontStyle.normal),
      .float(Property.fontWeight, fontWeight), .integer(Property.fontFamily, unset),
      .integer(Property.textAlign, NativeSwiftTextAlignment.left.rawValue),
      .integer(Property.overflow, NativeSwiftTextOverflow.clip),
      .integer(Property.maxLines, Int(Int32.max)), .float(Property.letterSpacing, 0),
      .float(Property.lineHeightAdd, 0), .float(Property.lineHeightMultiplier, 1),
      .integer(Property.breakStrategy, 0), .integer(Property.hyphenationFrequency, 0),
      .integer(Property.justificationMode, 0), .boolean(Property.underline, underline),
      .boolean(Property.strikethrough, false), .boolean(Property.autosize, false),
    ] + (parentID.map { [.integer(Property.textStyleID, $0)] } ?? [])
  }

  /// A style's or a `CoreText`'s colour property: `argb` as the wire's signed int.
  static func color(_ argb: UInt32) -> Value {
    .integer(Property.color, Int(Int32(bitPattern: argb)))
  }

  /// The text snapshot of a document declaring `styles` and one `CoreText` using `styleID`, with
  /// `own` as the text's non-default properties.
  static func text(styles: [[Value]], styleID: Int, own: [Value] = []) throws
    -> NativeSwiftTextSnapshot
  {
    let writer = Writer()
    writer.header(width: documentSide, height: documentSide)
    writer.text(id: textID, "TestString")
    for style in styles {
      writer.u8(NativeSwiftWireOpcode.textStyle)
      write(style, to: writer)
    }
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(rootComponentID)
    writer.u8(NativeSwiftWireOpcode.coreText).int(textID)
    write(own + [.integer(Property.textStyleID, styleID)], to: writer)
    writer.u8(NativeSwiftWireOpcode.containerEnd).u8(NativeSwiftWireOpcode.containerEnd)
    let snapshot = try NativeSwiftDocumentSession.open(data: writer.data).snapshot()
    func firstText(_ node: NativeSwiftNodeSnapshot) -> NativeSwiftTextSnapshot? {
      node.text ?? node.children.lazy.compactMap(firstText).first
    }
    return try #require(firstText(snapshot.root))
  }

  private static func write(_ properties: [Value], to writer: Writer) {
    writer.u16(properties.count)
    for property in properties {
      switch property {
      case .integer(let propertyID, let integer): writer.u8(propertyID).int(integer)
      case .float(let propertyID, let float): writer.u8(propertyID).float(float)
      case .boolean(let propertyID, let boolean): writer.u8(propertyID).u8(boolean ? 1 : 0)
      }
    }
  }
}
