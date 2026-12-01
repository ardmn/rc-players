import Testing

@testable import RcNativePlayerCore

/// A `CoreText` alignment word may carry flags above its low 16 bits; AndroidX lays the text out
/// with the low half alone (`mTextAlign & 0xFFFF`, CoreText.java:173 at androidx 4cd983e9), as the
/// Kotlin player's `RcPackedTextAlignmentTest` checks.
struct NativeSwiftTextAlignmentTests {
  /// AndroidX `CoreTextAutosizeTest`'s word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`.
  static let packedCenter =
    (1 << NativeSwiftTextAlignment.flagsShift) | NativeSwiftTextAlignment.center.rawValue

  @Test func aPackedAlignmentWordAlignsAsItsLowHalf() {
    let alignment = NativeSwiftTextAlignment(wireValue: Self.packedCenter)

    #expect(alignment == .center)
  }

  @Test func aCoreTextDecodesTheAlignmentBelowThePackedFlags() throws {
    let textID = 1
    let writer = Writer()
    writer.header(width: 100, height: 100)
    writer.text(id: textID, "Line")
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    writer.u8(NativeSwiftWireOpcode.coreText).int(textID).u16(1)
    writer.u8(NativeSwiftTextProperty.textAlign).int(Self.packedCenter)
    writer.u8(NativeSwiftWireOpcode.containerEnd)
    writer.u8(NativeSwiftWireOpcode.containerEnd)

    let root = try NativeSwiftDocumentSession.open(data: writer.data).snapshot().root

    let texts = ([root] + root.children.flatMap { [$0] + $0.children }).compactMap(\.text)
    #expect(texts.map(\.alignment) == [.center])
  }
}
