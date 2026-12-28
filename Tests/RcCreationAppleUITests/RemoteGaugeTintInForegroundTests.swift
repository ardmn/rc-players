import RcCreation
import RcCreationAppleUI
import Testing

private let documentSide = 200.0

/// The foregrounds set around a gauge, the outermost first.
private enum ForegroundsAround: CaseIterable {
  case level
  case invisibleLevel, halfLevel, doubleLevel
  case sameLevelTwice, twoLevels
  case setColor

  private static let setRGB: UInt32 = 0x336699

  var colors: [RemoteColor] {
    switch self {
    case .level: [.secondary]
    case .invisibleLevel: [.secondary.opacity(0)]
    case .halfLevel: [.secondary.opacity(0.5)]
    case .doubleLevel: [.secondary.opacity(2)]
    case .sameLevelTwice: [.secondary, .secondary]
    case .twoLevels: [.secondary, .tertiary]
    case .setColor: [.hex(Self.setRGB)]
    }
  }
}

/// Where the gauge takes its tint from.
private enum TintSource: CaseIterable {
  case authoredLevel
  /// The foreground an environment reader gets.
  case foregroundRead
}

private struct GaugeInForegrounds: Hashable, Sendable, CustomTestStringConvertible {
  let style: GaugeStyle
  let source: TintSource
  let around: ForegroundsAround

  static let all = GaugeStyle.allCases.flatMap { style in
    TintSource.allCases.flatMap { source in
      ForegroundsAround.allCases.map {
        GaugeInForegrounds(style: style, source: source, around: $0)
      }
    }
  }

  private static let halfway: RemoteFloat = 0.5

  var testDescription: String { "\(style) tinted by \(source) inside \(around)" }

  /// The bytes of a document for every tint, as one digest.
  func digest() throws -> String {
    try fnv1aDigest(of: gauges.map { try document($0).encode() }.joined())
  }

  /// The gauge in every opacity, and in every level if the author names it.
  private var gauges: [AnyRemoteView] {
    TintOpacities.allCases.flatMap { opacities in
      switch source {
      case .authoredLevel:
        TintLevel.allCases.map { AnyRemoteView(gauge(tint: opacities.faded($0.color))) }
      case .foregroundRead:
        [
          AnyRemoteView(
            RemoteEnvironmentReader { environment in
              gauge(tint: opacities.faded(environment.foregroundStyle))
            })
        ]
      }
    }
  }

  private func gauge(tint: RemoteColor) -> some RemoteView {
    RemoteGauge(value: Self.halfway).gaugeStyle(style.remote).tint(tint)
  }

  private func document(_ gauge: AnyRemoteView) -> RemoteDocument {
    RemoteDocument(width: documentSide, height: documentSide) {
      around.colors.reversed().reduce(gauge) { content, color in
        AnyRemoteView(RemoteHStack { content }.foregroundStyle(color))
      }
    }
  }
}

/// A gauge alone in its document, with no labels, tinted with a level: the bytes are main's inside
/// each of ``ForegroundsAround``. A foreground of the track's own colour would share its declaration.
@Suite struct RemoteGaugeTintInForegroundTests {
  @Test(arguments: GaugeInForegrounds.all)
  private func aGaugeAloneInsideForegroundsEncodesAsOnMain(gauge: GaugeInForegrounds) throws {
    let digest = try gauge.digest()

    let mainDigest = Self.mainDigests[gauge.style]?[gauge.source]?[gauge.around]
    #expect(digest == mainDigest)
  }

  /// Printed by main's own encoder at 6757163a7.
  private static let mainDigests: [GaugeStyle: [TintSource: [ForegroundsAround: String]]] = [
    .accessoryCircular: [
      .authoredLevel: [
        .level: "7ef78b0f9661cc45",
        .invisibleLevel: "1578fa17a6c29bd5",
        .halfLevel: "b7fbca1115580115",
        .doubleLevel: "37df37e27e245365",
        .sameLevelTwice: "546b717bb86d1a85",
        .twoLevels: "04dc9810bdccc645",
        .setColor: "f30b0bb395b2729e",
      ],
      .foregroundRead: [
        .level: "f0e9c04b20749a0f",
        .invisibleLevel: "8f4aab4368d6275f",
        .halfLevel: "8bdf15acb1fc28ff",
        .doubleLevel: "832f920d115c66cf",
        .sameLevelTwice: "6117e15b8b286bb5",
        .twoLevels: "7c3b702011dc6265",
        .setColor: "f98b3122836d353b",
      ],
    ],
    .accessoryCircularCapacity: [
      .authoredLevel: [
        .level: "abbd392aa8f2ef95",
        .invisibleLevel: "b2d8673c607225a5",
        .halfLevel: "7f0d03b945784ca5",
        .doubleLevel: "240a73ebc9cda4f5",
        .sameLevelTwice: "9f847862626ed3c5",
        .twoLevels: "94f79ceb07af7b05",
        .setColor: "46fe0d91bed9f2da",
      ],
      .foregroundRead: [
        .level: "1c4bd2bd91784dc7",
        .invisibleLevel: "0c1a9c39ca942ed7",
        .halfLevel: "78efc3788127da37",
        .doubleLevel: "fcbe8e9d8f148607",
        .sameLevelTwice: "f9715b922397d625",
        .twoLevels: "ef7606fe0190c755",
        .setColor: "52eec55839b10b5f",
      ],
    ],
    .linearCapacity: [
      .authoredLevel: [
        .level: "a3fd183a00913eb5",
        .invisibleLevel: "5b831d41e45ccee5",
        .halfLevel: "b67a5412415953e5",
        .doubleLevel: "8a240c273d7120b5",
        .sameLevelTwice: "e34502636debcb35",
        .twoLevels: "c35084fa04a5f015",
        .setColor: "07b191544bda8edc",
      ],
      .foregroundRead: [
        .level: "536db9482cd7aa49",
        .invisibleLevel: "6b26ebb9dfa053d9",
        .halfLevel: "6aaf2e0cab4b39f9",
        .doubleLevel: "5bdb239e95cabf29",
        .sameLevelTwice: "3def475f7f3c37c7",
        .twoLevels: "6d38870476c808d7",
        .setColor: "ba4a288c8bbeb54f",
      ],
    ],
  ]
}
