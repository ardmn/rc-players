#if canImport(AppKit) || canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  #if canImport(UIKit)
    import UIKit
    private typealias AppleFontWeight = UIFont.Weight
  #else
    import AppKit
    private typealias AppleFontWeight = NSFont.Weight
  #endif

  /// The drawn font cannot show these: a static system face rounds a weight to a named one.
  @Suite struct NativeSystemFontWeightTests {
    private static let halfway: CGFloat = 0.5

    @Test(arguments: [
      (CGFloat(150), AppleFontWeight.ultraLight, AppleFontWeight.thin),
      (450, .regular, .medium),
      (650, .semibold, .bold),
      (850, .heavy, .black),
    ])
    private func aWeightHalfwayBetweenTwoNamesLiesHalfwayBetweenTheirRawValues(
      cssWeight: CGFloat, lighter: AppleFontWeight, heavier: AppleFontWeight
    ) {
      let expected = lighter.rawValue + (heavier.rawValue - lighter.rawValue) * Self.halfway

      #expect(NativeSystemFontWeight.rawValue(cssWeight: cssWeight) == expected)
    }

    @Test(arguments: [
      (CGFloat(1), AppleFontWeight.ultraLight),
      (50, .ultraLight),
      (950, .black),
      (1_000, .black),
    ])
    private func aWeightBeyondTheNamedOnesTakesTheNearestName(
      cssWeight: CGFloat, named: AppleFontWeight
    ) {
      #expect(NativeSystemFontWeight.rawValue(cssWeight: cssWeight) == named.rawValue)
    }

    @Test func aNaNWeightStaysNaN() {
      #expect(NativeSystemFontWeight.rawValue(cssWeight: .nan).isNaN)
    }
  }
#endif
