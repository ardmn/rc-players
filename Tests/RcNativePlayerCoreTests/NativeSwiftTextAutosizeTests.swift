import Testing

@testable import RcNativePlayerCore

/// AndroidX's `CoreTextAutosizeTest` cases that reach the autosize search the Swift player ports
/// from `CoreText.computeWrapSize`.
@Suite struct NativeSwiftTextAutosizeTests {
  /// The search over a host's layout. Here, Ahem: each character one em, lines broken wherever
  /// they fill the width, each line one em tall.
  static func ahemFits(_ characters: Int, width: Float, height: Float) -> (Float) -> Bool {
    { size in
      let lines = (Float(characters) * size / width).rounded(.up)
      return max(lines, 1) * size < height
    }
  }

  // androidx-main 66ea9cc404a4 CoreTextAutosizeTest.kt testAutosizeMeasuresLayoutWithComputedFontSize
  @Test func anAutosizedTextGrowsPastItsBaseSizeInARoomyBox() {
    let text = "Autosize Paint Test"
    let baseFontSize: Float = 14
    let boxSide: Float = 200
    let autosize = NativeSwiftTextAutosize.resolved(minimum: 8, maximum: 100)

    let fitted = autosize.fontSize(
      fits: Self.ahemFits(text.count, width: boxSide, height: boxSide))

    #expect(fitted > baseFontSize)
  }
}
