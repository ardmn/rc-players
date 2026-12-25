#if canImport(AppKit) || canImport(UIKit)
  import Foundation
  import Testing

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  #if canImport(UIKit)
    import UIKit
    private typealias AppleFontWeight = UIFont.Weight
  #else
    import AppKit
    private typealias AppleFontWeight = NSFont.Weight
  #endif

  private let betweenUltraLightAndThin: CGFloat = 150
  private let betweenRegularAndMedium: CGFloat = 450
  private let betweenSemiboldAndBold: CGFloat = 650
  private let betweenHeavyAndBlack: CGFloat = 850
  private let belowUltraLight: CGFloat = 50
  private let aboveBlack: CGFloat = 950
  /// The ends of what a document's weight can be once decoded.
  private let lightestDocumentWeight = CGFloat(NativeSwiftTextSnapshot.weightRange.lowerBound)
  private let heaviestDocumentWeight = CGFloat(NativeSwiftTextSnapshot.weightRange.upperBound)

  /// The drawn font cannot show these: a static system face rounds a weight to a named one.
  @Suite struct NativeSystemFontWeightTests {
    private static let halfway: CGFloat = 0.5

    @Test(arguments: [
      (betweenUltraLightAndThin, AppleFontWeight.ultraLight, AppleFontWeight.thin),
      (betweenRegularAndMedium, .regular, .medium),
      (betweenSemiboldAndBold, .semibold, .bold),
      (betweenHeavyAndBlack, .heavy, .black),
    ])
    private func aWeightHalfwayBetweenTwoNamesLiesHalfwayBetweenTheirRawValues(
      cssWeight: CGFloat, lighter: AppleFontWeight, heavier: AppleFontWeight
    ) {
      let expected = lighter.rawValue + (heavier.rawValue - lighter.rawValue) * Self.halfway

      #expect(NativeSystemFontWeight.rawValue(cssWeight: cssWeight) == expected)
    }

    @Test(arguments: [
      (lightestDocumentWeight, AppleFontWeight.ultraLight),
      (belowUltraLight, .ultraLight),
      (aboveBlack, .black),
      (heaviestDocumentWeight, .black),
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
