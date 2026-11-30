import Testing

@testable import RcNativePlayerCore

/// AndroidX's `CoreTextAutosizeTest` cases this player's autosize search can take. Not ported:
/// `…DoesNotMutateBaseFontSize…`, which reads `CoreText`'s mutable fields, and the two
/// `…_calculatesCorrectPxAndTranslates`, whose translation the platform text engine does here.
@Suite struct NativeSwiftTextAutosizeTests {
  /// The search over a host's layout. Here, Ahem: each character one em, lines broken wherever
  /// they fill the width, each line one em tall.
  static func ahemFits(_ characters: Int, width: Float, height: Float) -> (Float) -> Bool {
    { size in
      let lines = (Float(characters) * size / width).rounded(.up)
      return max(lines, 1) * size < height
    }
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt (testAutosizeMeasuresLayoutWithComputedFontSize).
  @Test func anAutosizedTextGrowsPastItsBaseSizeInARoomyBox() {
    let text = "Autosize Paint Test"
    let baseFontSize: Float = 14
    let boxSide: Float = 200
    let autosize = NativeSwiftTextAutosize.resolved(minimum: 8, maximum: 100)

    let fitted = autosize.fontSize(
      fits: Self.ahemFits(text.count, width: boxSide, height: boxSide))

    #expect(fitted > baseFontSize)
  }

  /// The source test's alignment word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`.
  static let packedCenter = 1 << firstBitAboveAlignment | NativeSwiftTextAlignment.center.rawValue
  /// The alignment is a word's low 16 bits (CoreText.java:173 at 66ea9cc4); flags sit above.
  static let firstBitAboveAlignment = 16

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt (testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText).
  @Test func aCoreTextLaysOutWithItsAlignmentBelowThePackedFlags() throws {
    let packed: [TextStyleDocuments.Value] = [
      .integer(NativeSwiftTextProperty.textAlign, Self.packedCenter)
    ]
    let style: [TextStyleDocuments.Value] = [
      .integer(NativeSwiftTextProperty.componentID, TextStyleDocuments.serializedStyleID)
    ]

    let text = try TextStyleDocuments.text(
      styles: [style], styleID: TextStyleDocuments.serializedStyleID, own: packed)

    #expect(text.alignment == .center)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/operations/layout/managers/CoreTextAutosizeTest.kt (testCoreTextAndTextLayout_withPackedFlags_passesMaskedAlignmentToLayoutComplexText), its TextLayout half.
  @Test func aTextLayoutLaysOutWithItsAlignmentBelowThePackedFlags() throws {
    let writer = Writer()
    writer.header(width: TextStyleDocuments.documentSide, height: TextStyleDocuments.documentSide)
    writer.text(id: TextStyleDocuments.textID, Self.sourceText)
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(TextStyleDocuments.rootComponentID)
    writer.textLayout(
      id: Self.textLayoutComponentID, textID: TextStyleDocuments.textID,
      color: Self.colorIDOfTheSourceTest, sizeWord: Writer.literal(Self.sourceTextSize),
      alignmentAndFlags: Self.packedCenter)
    writer.u8(NativeSwiftWireOpcode.containerEnd)

    let snapshot = try NativeSwiftDocumentSession.open(data: writer.data).snapshot()

    #expect(snapshot.root.children.first?.text?.alignment == .center)
  }

  /// The source test's text, `TextLayout` component id and text size.
  static let sourceText = "Line 1\nLine 2"
  static let textLayoutComponentID = 105
  static let sourceTextSize: Float = 14
  /// The source test's colour word, `0xFF000000`: with the packed flag (dynamic colour) set, it is
  /// read as a colour id.
  static let colorIDOfTheSourceTest: UInt32 = 0xFF00_0000
}
