import Testing

@testable import RcCreation

/// SplitMix64 (https://prng.di.unimi.it/splitmix64.c), so a failing seed gives the same scene again.
private struct SplitMix64: RandomNumberGenerator {
  private static let increment: UInt64 = 0x9E37_79B9_7F4A_7C15
  private static let firstMultiplier: UInt64 = 0xBF58_476D_1CE4_E5B9
  private static let secondMultiplier: UInt64 = 0x94D0_49BB_1331_11EB
  private static let firstShift: UInt64 = 30
  private static let secondShift: UInt64 = 27
  private static let lastShift: UInt64 = 31

  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= Self.increment
    var mixed = state
    mixed = (mixed ^ (mixed >> Self.firstShift)) &* Self.firstMultiplier
    mixed = (mixed ^ (mixed >> Self.secondShift)) &* Self.secondMultiplier
    return mixed ^ (mixed >> Self.lastShift)
  }
}

/// A random nest of styles around one view, each style set in a random way.
struct LabelScene: Sendable, CustomTestStringConvertible {
  private static let sceneCount: UInt64 = 300
  private static let maxStylesAround = 4

  static let all = (0..<sceneCount).map(LabelScene.init(seed:))

  let usage: ColorUsage
  /// The styles around the view, the outermost first.
  private let around: [(style: AuthoredStyle, setter: StyleSetter)]
  private let own: AuthoredStyle
  private let ownSetter: StyleSetter

  private init(seed: UInt64) {
    var generator = SplitMix64(seed: seed)
    func pick<Choice>(_ choices: [Choice]) -> Choice {
      choices[Int.random(in: choices.indices, using: &generator)]
    }
    usage = pick(ColorUsage.allCases)
    ownSetter = pick(StyleSetter.allCases)
    let stylesAround = Int.random(in: 0...Self.maxStylesAround, using: &generator)
    own = pick(AuthoredStyle.all)
    around = (0..<stylesAround).map { _ in
      (style: pick(AuthoredStyle.all), setter: pick(StyleSetter.allCases))
    }
  }

  var testDescription: String {
    let outer = around.map { "\($0.style) by \($0.setter)" }
    return "\(own) by \(ownSetter) as \(usage), inside \(outer)"
  }

  var document: RemoteDocument {
    let painted = AnyRemoteView(labelSubject(own, as: usage, setBy: ownSetter))
    return labelDocument {
      around.reversed().reduce(painted) { content, outer in
        content.styled(outer.style, setBy: outer.setter)
      }
    }
  }

  var expectedColors: AppearanceColors {
    LabelLevelRules.drawnColors(of: around.map(\.style) + [own])
  }
}
