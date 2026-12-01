import Testing

@testable import RcNativePlayerCore

/// A `CoreText` alignment word may carry flags above its low 16 bits; AndroidX lays the text out
/// with the low half alone (`mTextAlign & 0xFFFF`, CoreText.java:173 at androidx 4cd983e9), as the
/// Kotlin player's `RcPackedTextAlignmentTest` checks.
struct NativeSwiftTextAlignmentTests {
  /// AndroidX `CoreTextAutosizeTest`'s word: `(1 shl 16) or CoreText.TEXT_ALIGN_CENTER`.
  static let packedCenter = (1 << 16) | NativeSwiftTextAlignment.center.rawValue

  @Test func aPackedAlignmentWordAlignsAsItsLowHalf() {
    let alignment = NativeSwiftTextAlignment(wireValue: Self.packedCenter)

    #expect(alignment == .center)
  }

  @Test func anAlignmentOutsideTheAndroidXValuesAlignsToTheStart() {
    let firstValuePastEnd = NativeSwiftTextAlignment.end.rawValue + 1

    let alignment = NativeSwiftTextAlignment(wireValue: firstValuePastEnd)

    #expect(alignment == .start)
  }
}
