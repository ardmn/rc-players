import Foundation
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// One text in two Unicode forms: equal by canonical equivalence (Swift's `==`), different by code
/// units (Kotlin's `String.equals`). The UIKit and overlay suites read the same pair from
/// `RcNativePlayerTestDocuments`, which this core-only (Linux) suite cannot depend on.
enum UnicodeForms {
  /// U+00E9.
  static let composedEAcute = "\u{E9}"
  /// U+0065 U+0301.
  static let decomposedEAcute = "e\u{301}"
}

/// Kotlin's `String.equals` and `Float.equals`, which every "unchanged?" check of the native player
/// must agree with.
@Suite struct NativeSwiftKotlinEqualityTests {
  private typealias Equality = NativeSwiftKotlinEquality

  @Test func textInAnotherUnicodeFormIsDifferent() {
    #expect(UnicodeForms.composedEAcute == UnicodeForms.decomposedEAcute, "Swift's own rule")

    #expect(!Equality.sameCodeUnits(UnicodeForms.composedEAcute, UnicodeForms.decomposedEAcute))
    #expect(Equality.sameCodeUnits(UnicodeForms.decomposedEAcute, "e\u{301}"))
    #expect(!Equality.sameCodeUnits("ab", "ac"))
  }

  #if canImport(ObjectiveC)
    @Test func bridgedTextComparesByCodeUnitsToo() {
      let bridgedComposed = NSString(string: UnicodeForms.composedEAcute) as String
      let bridgedDecomposed = NSString(string: UnicodeForms.decomposedEAcute) as String

      #expect(!Equality.sameCodeUnits(bridgedComposed, UnicodeForms.decomposedEAcute))
      #expect(!Equality.sameCodeUnits(bridgedComposed, bridgedDecomposed))
      #expect(Equality.sameCodeUnits(bridgedDecomposed, UnicodeForms.decomposedEAcute))
    }
  #endif

  @Test func absentTextEqualsOnlyAbsentText() {
    #expect(Equality.sameCodeUnits(nil as String?, nil))
    #expect(!Equality.sameCodeUnits(nil, ""))
    #expect(!Equality.sameCodeUnits("", nil))
  }

  @Test func floatsCompareByBitsWithEveryNaNEqual() {
    #expect(!Equality.sameBitsOrBothNaN(Float(0), -0.0))
    #expect(Equality.sameBitsOrBothNaN(Float.nan, -.nan))
    #expect(Equality.sameBitsOrBothNaN([Float.nan, 1], [.nan, 1]))
    #expect(!Equality.sameBitsOrBothNaN([Float(0)], [0, 0]))
    #expect(!Equality.sameBitsOrBothNaN(Float?.none, 0))
  }

  /// The macOS canvas redraws only when its draw commands compare unequal, so a text command whose
  /// text changed only its Unicode form must compare unequal, or the old form stays on screen.
  @Test func aDrawCommandWithTextInAnotherUnicodeFormIsDifferent() {
    let composed = drawText(UnicodeForms.composedEAcute)
    let decomposed = drawText(UnicodeForms.decomposedEAcute)

    #expect(composed != decomposed)
    #expect(decomposed == drawText(UnicodeForms.decomposedEAcute))
  }

  private func drawText(_ text: String) -> NativeSwiftDrawCommandSnapshot {
    NativeSwiftDrawCommandSnapshot(
      kind: NativeSwiftDrawKind.text, values: [0, 0], colorARGB: 0, alpha: 1, strokeWidth: 0,
      isStroke: false, strokeCap: .butt, strokeJoin: .miter, blendMode: .sourceOver, path: [],
      pathWinding: .nonZero, image: nil, textureImageID: nil, textureTileModeX: 0,
      textureTileModeY: 0, shaderMatrix: nil, filterQuality: nil, usesComponentGeometry: false,
      gradient: nil, text: text, textSize: 1, textFlags: 0, unsetValueIndices: [],
      offscreenTarget: nil)
  }
}
