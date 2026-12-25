#if canImport(AppKit) || canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  @Suite struct NativeSystemFontWeightTests {
    @Test(arguments: namedWeightsOfCSSWeights)
    private func aCSSWeightTakesTheNameOfItsNearestHundredWithHalvesUp(
      cssWeight: Float, named: SystemFontWeight
    ) {
      #expect(NativeSystemFontWeight.nearest(cssWeight: CGFloat(cssWeight)) == named)
    }
  }
#endif
