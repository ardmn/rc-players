import RcCreation
import RcCreationAppleUI
import Testing

private let documentSide = 200.0

/// Every gauge style there is.
enum GaugeStyle: CaseIterable {
  case accessoryCircular, accessoryCircularCapacity, linearCapacity

  var remote: RemoteGaugeStyle {
    switch self {
    case .accessoryCircular: .accessoryCircular
    case .accessoryCircularCapacity: .accessoryCircularCapacity
    case .linearCapacity: .linearCapacity
    }
  }
}

enum TintLevel: CaseIterable {
  case primary, secondary, tertiary, quaternary

  var color: RemoteColor {
    switch self {
    case .primary: .primary
    case .secondary: .secondary
    case .tertiary: .tertiary
    case .quaternary: .quaternary
    }
  }
}

/// The opacities an author sets on the tint.
enum TintOpacities: CaseIterable {
  case none, half, double, fourfold
  /// 0.2 in `Double`, in which main multiplies, and 0 in `Float`.
  case hugeThenTiny

  private static let factorsByWayOfTheLargestDouble = [1e308, 2, 1e-300, 1e-9]

  var factors: [Double] {
    switch self {
    case .none: []
    case .half: [0.5]
    case .double: [2]
    case .fourfold: [4]
    case .hugeThenTiny: Self.factorsByWayOfTheLargestDouble
    }
  }

  func faded(_ color: RemoteColor) -> RemoteColor { factors.reduce(color) { $0.opacity($1) } }
}

private struct TintedGauge: Hashable, Sendable, CustomTestStringConvertible {
  let style: GaugeStyle
  let level: TintLevel
  let opacities: TintOpacities

  static let all = GaugeStyle.allCases.flatMap { style in
    TintLevel.allCases.flatMap { level in
      TintOpacities.allCases.map { TintedGauge(style: style, level: level, opacities: $0) }
    }
  }

  private static let halfway: RemoteFloat = 0.5

  var testDescription: String { "\(style) in \(level), opacities \(opacities)" }

  var document: RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide) {
      RemoteGauge(value: Self.halfway).gaugeStyle(style.remote).tint(opacities.faded(level.color))
    }
  }
}

/// A gauge alone in its document, with no labels, tinted with a level where no colour is set: the
/// bytes are main's, black in the light and white in the dark at the level's share, until its rings
/// and tracks are SwiftUI's.
@Suite struct RemoteGaugeLevelTintTests {
  @Test(arguments: TintedGauge.all)
  private func aGaugeAloneTintedWithALevelEncodesAsOnMain(gauge: TintedGauge) throws {
    let digest = try fnv1aDigest(of: gauge.document.encode())

    let mainDigest = Self.mainDigests[gauge.style]?[gauge.level]?[gauge.opacities]
    #expect(digest == mainDigest)
  }

  /// Printed by main's own encoder at 6757163a7.
  private static let mainDigests: [GaugeStyle: [TintLevel: [TintOpacities: String]]] = [
    .accessoryCircular: [
      .primary: [
        .none: "25332e5b08108981",
        .half: "4e78809b4db6cb71",
        .double: "25332e5b08108981",
        .fourfold: "25332e5b08108981",
        .hugeThenTiny: "25332e5b08108981",
      ],
      .secondary: [
        .none: "0d2b9c16fd886da1",
        .half: "9f1110943e26c2c1",
        .double: "25332e5b08108981",
        .fourfold: "25332e5b08108981",
        .hugeThenTiny: "255b74136ce9dc41",
      ],
      .tertiary: [
        .none: "9f1110943e26c2c1",
        .half: "ac899b5558d748d1",
        .double: "0d2b9c16fd886da1",
        .fourfold: "25332e5b08108981",
        .hugeThenTiny: "b77a1fe8e7e345a1",
      ],
      .quaternary: [
        .none: "4e00be1b379f9351",
        .half: "67373b48634fd1c1",
        .double: "2f7658d9dd385b31",
        .fourfold: "f7d022a613071ff1",
        .hugeThenTiny: "21e712b68fec3201",
      ],
    ],
    .accessoryCircularCapacity: [
      .primary: [
        .none: "8511f73be5624af1",
        .half: "9f255aa5cc5c1c21",
        .double: "8511f73be5624af1",
        .fourfold: "8511f73be5624af1",
        .hugeThenTiny: "8511f73be5624af1",
      ],
      .secondary: [
        .none: "de5306b8d375e611",
        .half: "a05ad08ee989ae31",
        .double: "8511f73be5624af1",
        .fourfold: "8511f73be5624af1",
        .hugeThenTiny: "aae6ac0418ca81b1",
      ],
      .tertiary: [
        .none: "a05ad08ee989ae31",
        .half: "f4a643d5034c6b01",
        .double: "de5306b8d375e611",
        .fourfold: "8511f73be5624af1",
        .hugeThenTiny: "88a18a8abdd0be11",
      ],
      .quaternary: [
        .none: "3b909e2d80a85d81",
        .half: "6880fb430eb2bd31",
        .double: "b1c5485699f569e1",
        .fourfold: "ae842185e2f7e8a1",
        .hugeThenTiny: "3335945533c1c971",
      ],
    ],
    .linearCapacity: [
      .primary: [
        .none: "37d81cc9ebcc2b4b",
        .half: "4faa6f1e276061db",
        .double: "37d81cc9ebcc2b4b",
        .fourfold: "37d81cc9ebcc2b4b",
        .hugeThenTiny: "37d81cc9ebcc2b4b",
      ],
      .secondary: [
        .none: "5a3999880f9c472b",
        .half: "28a270c58b3a506b",
        .double: "37d81cc9ebcc2b4b",
        .fourfold: "37d81cc9ebcc2b4b",
        .hugeThenTiny: "21c5b96f592c6ccb",
      ],
      .tertiary: [
        .none: "28a270c58b3a506b",
        .half: "df4ff28eb317067b",
        .double: "5a3999880f9c472b",
        .fourfold: "37d81cc9ebcc2b4b",
        .hugeThenTiny: "3eabc888f432c3cb",
      ],
      .quaternary: [
        .none: "2464b61cda9de0fb",
        .half: "89c2fb417e39dc4b",
        .double: "a22040634c54f03b",
        .fourfold: "f614d5523166e8fb",
        .hugeThenTiny: "ae36cccc044ec72b",
      ],
    ],
  ]
}
