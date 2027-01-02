import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// Every value of a theme, in every view that draws with it, at every place a theme can be set:
/// what the native player draws in light and in dark is what the rules give over literal numbers.
@Suite struct RemoteThemeSpaceTests {
  enum Position: CaseIterable {
    case noTheme, keyPath, wholeTheme, keyPathTwice, keyPathInsideTheme, themeInsideKeyPath
    case besideAnotherField, besideAnotherFieldReversed, throughAppleTheme
    case authorInsideTheme, authorOutsideTheme, noTintInsideTint
    case besideUnthemedView, inSwitchBranch, inForEach, inScrollView, inPlainButtonLabel
    case disabled, insideVibrant, primaryOutsideTheme
  }

  struct Scene: CustomTestStringConvertible {
    let reader: ThemeReader
    let position: Position
    let field: ThemeField
    let system: SystemTheme

    var testDescription: String { "\(field.rawValue)-\(reader)-\(position)-\(system)" }

    /// Whether the position means anything for this field and reader.
    var isPossible: Bool {
      switch position {
      case .throughAppleTheme: ThemeField.baseFields.contains(field)
      case .authorInsideTheme, .authorOutsideTheme: reader.authorsStyle != nil
      case .noTintInsideTint: reader.authorsStyle == .tint
      case .primaryOutsideTheme: reader.authorsStyle == .foregroundStyle
      default: true
      }
    }

    private var otherField: ThemeField {
      let fields = ThemeField.allCases
      let index = fields.firstIndex(of: field) ?? 0
      return fields[(index + 1) % fields.count]
    }

    private var author: ThemeLayer {
      reader.authorsStyle == .tint
        ? .tint(ThemeLayer.authorsColor) : .foregroundStyle(ThemeLayer.authorsColor)
    }

    /// What stands around the reader, the outermost first.
    var layers: [ThemeLayer] {
      let theme = ThemeLayer.theme(system)
      let nearest = ThemeLayer.field(field, .nearest)
      let another = ThemeLayer.field(otherField, .ofAnotherField)
      return switch position {
      case .noTheme: []
      case .keyPath: [nearest]
      case .wholeTheme: [theme]
      case .keyPathTwice: [.field(field, .farther), nearest]
      case .themeInsideKeyPath: [nearest, theme]
      case .besideAnotherField: [another, nearest]
      case .besideAnotherFieldReversed: [nearest, another]
      case .throughAppleTheme: [theme, .fieldThroughAppleTheme(field, .nearest)]
      case .authorInsideTheme: [theme, nearest, author]
      case .authorOutsideTheme: [author, theme, nearest]
      case .noTintInsideTint: [theme, nearest, author, .noTint]
      case .disabled: [theme, nearest, .disabled]
      case .insideVibrant: [.theme(.vibrant), theme]
      case .primaryOutsideTheme: [.primaryForegroundStyle, theme, nearest]
      case .keyPathInsideTheme, .besideUnthemedView, .inSwitchBranch, .inForEach, .inScrollView,
        .inPlainButtonLabel:
        [theme, nearest]
      }
    }

    /// Whether the same reader stands beside, where no theme may reach it.
    var hasUnthemedNeighbour: Bool {
      switch position {
      case .besideUnthemedView, .inSwitchBranch, .inForEach, .inScrollView, .inPlainButtonLabel:
        true
      default: false
      }
    }

    @RemoteViewBuilder var content: some RemoteView {
      let themed = reader.view.inside(layers)
      RemoteVStack {
        switch position {
        case .inSwitchBranch:
          RemoteSwitch(RemoteVariable("isThemed", default: true)) { isThemed in
            if isThemed { themed } else { RemoteText("Hidden") }
          }
        case .inForEach: RemoteForEach([0]) { _ in themed }
        case .inScrollView: RemoteScrollView { themed }
        case .inPlainButtonLabel:
          RemoteButton(action: .host("open")) { themed }.buttonStyle(.plain)
        default: themed
        }
        if hasUnthemedNeighbour { reader.view }
      }
    }
  }

  /// Every field in each of its readers at every position, the themes in turn: every pair of values.
  static let everyPosition: [Scene] = {
    let readings = ThemeReader.all.flatMap { reader in
      reader.fields.map { (reader: reader, field: $0) }
    }
    return readings.enumerated().flatMap { readingIndex, reading in
      Position.allCases.enumerated().map { positionIndex, position in
        let systems = SystemTheme.allCases
        return Scene(
          reader: reading.reader, position: position, field: reading.field,
          system: systems[(readingIndex + positionIndex) % systems.count])
      }
    }.filter(\.isPossible)
  }()

  /// Every field against every reader: one that does not draw with it stays as it was, and a
  /// disabled one draws with other values than an enabled one.
  static let everyReader: [Scene] = ThemeReader.all.flatMap { reader in
    ThemeField.allCases.flatMap { field in
      [Position.keyPath, .disabled].map { position in
        Scene(reader: reader, position: position, field: field, system: .iOS27)
      }
    }
  }

  /// A reader inside a pile of layers no list would name.
  struct RandomScene: CustomTestStringConvertible {
    let reader: ThemeReader
    let layers: [ThemeLayer]

    var testDescription: String { "\(reader) inside \(layers)" }
  }

  private static let seed: UInt64 = 20_261_229
  private static let randomSceneCount = 200
  private static let deepestPile = 6

  static let randomScenes: [RandomScene] = {
    var generator = SeededGenerator(state: seed)
    return (0..<randomSceneCount).map { _ in
      let reader = ThemeReader.all.randomElement(using: &generator) ?? .text
      let depth = Int.random(in: 1...deepestPile, using: &generator)
      return RandomScene(
        reader: reader,
        layers: (0..<depth).map { _ in randomLayer(around: reader, using: &generator) })
    }
  }()

  private static func randomLayer(
    around reader: ThemeReader, using generator: inout SeededGenerator
  ) -> ThemeLayer {
    let field = reader.fields.randomElement(using: &generator) ?? .label
    let newValue = Bool.random(using: &generator) ? ThemeFieldValue.nearest : .farther
    var choices: [ThemeLayer] = SystemTheme.allCases.map(ThemeLayer.theme)
    choices += [.field(field, newValue), .fieldThroughAppleTheme(field, newValue)]
    choices += [.secondaryAsLabel, .disabled]
    switch reader.authorsStyle {
    case .tint: choices += [.tint(ThemeLayer.authorsColor), .noTint]
    case .foregroundStyle:
      choices += [.foregroundStyle(ThemeLayer.authorsColor), .primaryForegroundStyle]
    case nil: break
    }
    return choices.randomElement(using: &generator) ?? .disabled
  }

  @Test(arguments: everyPosition)
  func aValueIsDrawnFromTheNearestThemeUnderTheAuthor(scene: Scene) throws {
    try expectRules(scene)
  }

  @Test(arguments: everyReader)
  func aValueChangesOnlyTheViewsThatDrawWithIt(scene: Scene) throws {
    try expectRules(scene)
  }

  @Test(arguments: randomScenes)
  func anyPileOfThemesFollowsTheRules(scene: RandomScene) throws {
    let session = try ThemeSession { scene.reader.view.inside(scene.layers) }

    try expect(scene.reader, inside: [scene.layers], drawnBy: session)
  }

  @Test func theSpaceNamesEveryValueOfTheThemes() {
    let baseNames = ThemeWalk.values(of: RemoteBaseTheme.iOS18).map(\.name)
    let names = ThemeWalk.values(of: RemoteAppleTheme.iOS18).map(\.name)

    #expect(baseNames.sorted() == ThemeField.baseFields.map(\.rawValue).sorted())
    #expect(names.sorted() == ThemeField.allCases.map(\.rawValue).sorted())
  }

  @Test func everyValueHasAReaderOfTheLibraryOrStandsOnlyInAWidget() {
    let isClientsOwn = { (reader: ThemeReader) in
      if case .client = reader { true } else { false }
    }
    let read = Set(ThemeReader.all.filter { !isClientsOwn($0) }.flatMap(\.fields))

    // A widget's background is behind the content, where no view can set a theme.
    #expect(Set(ThemeField.allCases).subtracting(read) == [.widgetBackground])
  }

  private func expectRules(_ scene: Scene) throws {
    let session = try ThemeSession { scene.content }

    try expect(
      scene.reader, inside: [scene.layers] + (scene.hasUnthemedNeighbour ? [[]] : []),
      drawnBy: session)
  }

  /// Expects `reader` drawn once inside each of `piles`, in their order, and nothing else.
  private func expect(
    _ reader: ThemeReader, inside piles: [[ThemeLayer]], drawnBy session: ThemeSession
  ) throws {
    for appearance in ThemeAppearance.allCases {
      let expected = piles.map { ThemePainting.expected(reader, inside: $0, in: appearance) }
      let lineColors = Set(expected.flatMap(\.lines).map(\.argb))

      let root = try session.root(in: appearance)
      let views = piles.count == 1 ? [root] : root.viewsSideBySide
      let drawn = views.map {
        ThemePainting.drawn(by: $0, of: reader, lineColors: lineColors)
      }

      #expect(drawn == expected, "\(appearance)")
    }
  }
}

/// SplitMix64, so the random scenes are the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15  // lint-ok: SplitMix64
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9  // lint-ok: SplitMix64
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB  // lint-ok: SplitMix64
    return mixed ^ (mixed >> 31)  // lint-ok: SplitMix64
  }
}
