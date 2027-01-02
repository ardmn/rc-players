import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// Every length of a theme, in every view laid out with it, at every place a theme can be set: the
/// document is the one the author's own lengths give.
@Suite struct RemoteThemeSpacingSpaceTests {
  enum Position: CaseIterable {
    case noTheme, keyPath, throughAppleTheme, wholeTheme, wholeBaseTheme
    case keyPathTwice, keyPathInsideTheme, throughAppleThemeInsideKeyPath
    case themeInsideKeyPath, systemThemeInsideKeyPath
    case besideAnotherField, besideAnotherFieldReversed, authorInsideTheme
    case besideUnthemedView, inSwitchBranch, inForEach, inScrollView, inPlainButtonLabel

    /// What holds the themed view in this position; an unthemed one stands beside it.
    var container: Container? {
      switch self {
      case .besideUnthemedView: .column
      case .inSwitchBranch: .switchBranch
      case .inForEach: .forEach
      case .inScrollView: .scrollView
      case .inPlainButtonLabel: .plainButtonLabel
      default: nil
      }
    }
  }

  enum Container: CaseIterable {
    case column, switchBranch, forEach, scrollView, plainButtonLabel

    @RemoteViewBuilder func holding(_ content: AnyRemoteView) -> some RemoteView {
      switch self {
      case .column: content
      case .switchBranch:
        RemoteSwitch(RemoteVariable("isThemed", default: true)) { isThemed in
          if isThemed { content } else { RemoteText("Hidden") }
        }
      case .forEach: RemoteForEach([0]) { _ in content }
      case .scrollView: RemoteScrollView { content }
      case .plainButtonLabel:
        RemoteButton(action: .host("open")) { content }.buttonStyle(.plain)
      }
    }
  }

  /// A view inside layers, the outermost first, and what holds it.
  struct Placed: Sendable {
    let reader: SpacingReader
    let layers: [SpacingLayer]
    var container = Container.column
    var isAuthored = false

    private static let authored = ExpectedSpacing(
      Dictionary(
        uniqueKeysWithValues: SpacingField.allCases.map { ($0, SpacingReader.authorsLength) }))

    var expectedSpacing: ExpectedSpacing {
      isAuthored ? Self.authored : layers.expectedSpacing
    }

    var view: some RemoteView {
      container.holding(
        isAuthored
          ? reader.authored(Self.authored).inside(layers) : reader.view.inside(layers))
    }

    /// The same colours, with the expected lengths written by an author.
    var viewWithAuthorsLengths: some RemoteView {
      container.holding(
        reader.authored(expectedSpacing).inside(layers.compactMap(\.colorsOnly)))
    }
  }

  struct Scene: CustomTestStringConvertible {
    let name: String
    let views: [Placed]

    var testDescription: String { name }
  }

  private static let farther = 7.0
  private static let ofAnotherField = 5.0

  private static func scene(
    _ reader: SpacingReader, _ field: SpacingField, _ position: Position, length: Double,
    system: SystemTheme
  ) -> Scene {
    let nearest = SpacingLayer.field(field, length)
    let fields = SpacingField.allCases
    let otherField = fields[((fields.firstIndex(of: field) ?? 0) + 1) % fields.count]
    let another = SpacingLayer.field(otherField, ofAnotherField)
    let layers: [SpacingLayer] =
      switch position {
      case .noTheme: []
      case .throughAppleTheme: [.fieldThroughAppleTheme(field, length)]
      case .wholeTheme: [.theme(system, ExpectedSpacing([field: length]))]
      case .wholeBaseTheme: [.baseTheme(ExpectedSpacing([field: length]))]
      case .keyPathTwice: [.field(field, farther), nearest]
      case .keyPathInsideTheme: [.theme(system, ExpectedSpacing([field: farther])), nearest]
      case .throughAppleThemeInsideKeyPath:
        [.field(field, farther), .fieldThroughAppleTheme(field, length)]
      case .themeInsideKeyPath:
        [.field(field, farther), .theme(system, ExpectedSpacing([field: length]))]
      case .systemThemeInsideKeyPath: [nearest, .theme(system, .systemDefault)]
      case .besideAnotherField: [another, nearest]
      case .besideAnotherFieldReversed: [nearest, another]
      default: [nearest]
      }
    let themed = Placed(
      reader: reader, layers: layers, container: position.container ?? .column,
      isAuthored: position == .authorInsideTheme)
    return Scene(
      name: "\(reader)-\(field.rawValue)-\(length)-\(position)-\(system)",
      views: position.container == nil ? [themed] : [themed, Placed(reader: reader, layers: [])])
  }

  /// Every reader of every field at every position with every value, the systems in turn.
  static let everyPosition: [Scene] = {
    let readings = SpacingReader.readingViews.flatMap { reader in
      reader.fields.flatMap { field in
        field.themeValues.map { (reader: reader, field: field, length: $0) }
      }
    }
    return readings.enumerated().flatMap { readingIndex, reading in
      Position.allCases.enumerated().compactMap { positionIndex, position in
        if position == .authorInsideTheme && !reading.reader.hasAuthorsParameter { return nil }
        let systems = SystemTheme.allCases
        return scene(
          reading.reader, reading.field, position, length: reading.length,
          system: systems[(readingIndex + positionIndex) % systems.count])
      }
    }
  }()

  /// Every field against every view, those that do not read it too.
  static let everyReader: [Scene] = SpacingReader.all.flatMap { reader in
    SpacingField.allCases.flatMap { field in
      field.themeValues.map {
        scene(reader, field, .keyPath, length: $0, system: .iOS18)
      }
    }
  }

  private static let seed: UInt64 = 20_261_229
  private static let randomSceneCount = 200
  private static let deepestPile = 6
  private static let mostViews = 4

  /// Several views side by side, each inside a pile of layers no list would name.
  static let randomScenes: [Scene] = {
    var generator = SeededGenerator(state: seed)
    return (0..<randomSceneCount).map { index in
      let readers =
        index.isMultiple(of: 2) ? SpacingReader.comparedByBytes : SpacingReader.comparedByBoxes
      let viewCount = Int.random(in: 2...mostViews, using: &generator)
      let views = (0..<viewCount).map { _ in randomView(of: readers, using: &generator) }
      let names = views.map { "\($0.reader) in \($0.container) inside \($0.layers)" }
      return Scene(name: "\(index): " + names.joined(separator: "; "), views: views)
    }
  }()

  private static func randomView(
    of readers: [SpacingReader], using generator: inout SeededGenerator
  ) -> Placed {
    let reader = readers.randomElement(using: &generator) ?? .row
    let depth = Int.random(in: 0...deepestPile, using: &generator)
    return Placed(
      reader: reader,
      layers: (0..<depth).map { _ in randomLayer(around: reader, using: &generator) },
      container: Container.allCases.randomElement(using: &generator) ?? .column)
  }

  private static func randomLayer(
    around reader: SpacingReader, using generator: inout SeededGenerator
  ) -> SpacingLayer {
    // Half of the layers set a field the view reads, so that values meet often.
    let fields = Bool.random(using: &generator) ? reader.fields : SpacingField.allCases
    let field = fields.randomElement(using: &generator) ?? .stackSpacing
    let length = field.themeValues.randomElement(using: &generator) ?? farther
    let system = SystemTheme.allCases.randomElement(using: &generator) ?? .iOS18
    let choices: [SpacingLayer] = [
      .field(field, length), .field(field, length), .fieldThroughAppleTheme(field, length),
      .theme(system, ExpectedSpacing([field: length])), .theme(system, .systemDefault),
      .baseTheme(ExpectedSpacing([field: length])),
    ]
    return choices.randomElement(using: &generator) ?? .field(field, length)
  }

  @Test(arguments: everyPosition)
  func aLengthIsTheNearestThemesUnderTheAuthors(scene: Scene) throws {
    try expectRules(scene)
  }

  @Test(arguments: everyReader)
  func aLengthChangesOnlyTheViewsThatReadIt(scene: Scene) throws {
    try expectRules(scene)
  }

  @Test(arguments: randomScenes)
  func anyPileOfThemesFollowsTheRules(scene: Scene) throws {
    try expectRules(scene)
  }

  @Test func everyLengthHasAReaderOfTheLibrary() {
    let read = SpacingReader.readingViews.flatMap { reader in
      if case .client = reader { [SpacingField]() } else { reader.fields }
    }

    #expect(Set(read) == Set(SpacingField.allCases))
  }

  private func expectRules(_ scene: Scene) throws {
    if scene.views.contains(where: \.reader.isComparedByBoxes) {
      try expectBoxes(scene.views)
    } else {
      try expectAuthorsBytes(scene.views)
    }
  }

  private func expectAuthorsBytes(_ views: [Placed]) throws {
    let themed = RemoteVStack { RemoteForEach(views.indices) { views[$0].view } }
    let authored = RemoteVStack {
      RemoteForEach(views.indices) { views[$0].viewWithAuthorsLengths }
    }

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(authored))
  }

  /// Each view's boxes in the order the views stand in.
  private func expectBoxes(_ views: [Placed]) throws {
    let root = try ThemeSession {
      RemoteVStack { RemoteForEach(views.indices) { views[$0].view } }
    }.root(in: .light)

    let nodes = views.count == 1 ? [root] : root.viewsSideBySide
    try #require(nodes.count == views.count)
    let drawn = zip(nodes, views).map { node, placed in
      SpacingBoxes(drawnBy: node, hasSymbol: placed.reader.fields.contains(.labelIconScale))
    }
    #expect(drawn == views.map { $0.reader.expectedBoxes($0.expectedSpacing) })
  }
}
