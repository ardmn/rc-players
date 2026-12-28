import Testing

@testable import RcCreation

private enum FadedColor: CaseIterable {
  case level, literal, systemPair, variable

  private static let blue: UInt32 = 0x336699

  /// A new colour at each call, faded by `opacities`.
  func color(fadedBy opacities: [Double]) -> RemoteColor {
    let whole: RemoteColor =
      switch self {
      case .level: .secondary
      case .literal: .hex(Self.blue)
      case .systemPair: .red
      case .variable: SetColor.variable.color
      }
    return opacities.reduce(whole) { $0.opacity($1) }
  }
}

/// A colour one of whose opacities is NaN is a usable value, and is invisible.
@Suite struct RemoteColorNaNOpacityTests {
  private static let halfOpacity = AuthoredStyle.halfOpacity
  private static let opacitiesWithNaN: [[Double]] = [
    [.nan],
    [.nan, halfOpacity, halfOpacity],
    [halfOpacity, .nan, halfOpacity],
    [halfOpacity, halfOpacity, .nan],
  ]

  @Test(arguments: FadedColor.allCases, opacitiesWithNaN)
  private func aColorWithANaNOpacityEqualsItself(faded: FadedColor, opacities: [Double]) {
    let color = faded.color(fadedBy: opacities)
    let sameColor = faded.color(fadedBy: opacities)

    #expect(color == sameColor)
    #expect(Set([color]).contains(sameColor))
  }

  @Test(arguments: FadedColor.allCases, opacitiesWithNaN)
  private func aColorWithANaNOpacityDrawsNothing(faded: FadedColor, opacities: [Double]) throws {
    let color = faded.color(fadedBy: opacities)

    let player = try LabelPlayer(
      labelDocument { RemoteText("Text").foregroundStyle(color) })

    let alphaShift: UInt32 = 24
    for appearance in LabelAppearance.allCases {
      #expect(try player.argb(in: appearance) >> alphaShift == 0, "\(appearance)")
    }
  }
}
