import Testing

@testable import RcCreation

/// A random nest of styles around one view, each style set in a random way.
struct LabelScene: Sendable, CustomTestStringConvertible {
  private static let sceneCount: UInt64 = 300
  private static let maxStylesAround = 4

  private static let stylesUpToFullOpacity =
    AuthoredStyle.levels + AuthoredStyle.halfLevels + AuthoredStyle.restoredLevels
    + AuthoredStyle.setColors
  private static let allStyles = stylesUpToFullOpacity + AuthoredStyle.doubleLevels

  static let all = (0..<sceneCount).map(LabelScene.init(seed:))

  let usage: ColorUsage
  /// The styles around the view, the outermost first.
  private let around: [(style: AuthoredStyle, setter: StyleSetter)]
  private let own: AuthoredStyle
  /// `nil` where the colour is handed to the view, so nothing sets a foreground.
  private let ownSetter: StyleSetter?

  private init(seed: UInt64) {
    var generator = SeededGenerator(state: seed)
    func pick<Choice>(_ choices: [Choice]) -> Choice {
      choices[Int.random(in: choices.indices, using: &generator)]
    }
    usage = pick(ColorUsage.allCases)
    ownSetter = usage.drawsInTheForeground ? pick(StyleSetter.allCases) : nil
    let stylesAround = Int.random(in: 0...Self.maxStylesAround, using: &generator)
    let styles = usage == .icon ? Self.stylesUpToFullOpacity : Self.allStyles
    own = pick(styles)
    around = (0..<stylesAround).map { _ in
      (style: pick(styles), setter: pick(StyleSetter.allCases))
    }
  }

  var testDescription: String {
    let outer = around.map { "\($0.style) by \($0.setter)" }
    let setter = ownSetter.map { " by \($0)" } ?? ""
    return "\(own)\(setter) as \(usage), inside \(outer)"
  }

  var document: RemoteDocument {
    let painted = AnyRemoteView(labelSubject(own, as: usage, setBy: ownSetter ?? .foregroundStyle))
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
