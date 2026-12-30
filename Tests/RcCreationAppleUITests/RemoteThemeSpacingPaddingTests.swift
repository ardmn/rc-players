import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
import Testing

/// `padding()` takes the `defaultPadding` where it is written, on the edges it is given.
@Suite struct RemoteThemeSpacingPaddingTests {
  private static let themesPadding = 24.5
  private static let outerPadding = 3.0
  private static let systemPadding: RemoteFloat = 16
  private static let authorsPadding: RemoteFloat = 11

  /// Every set of the four edges, the empty one too.
  static let edgeSets: [RemoteEdgeSet] = (0...RemoteEdgeSet.all.rawValue).map(
    RemoteEdgeSet.init(rawValue:))

  private func expectSameDocument(
    _ themed: some RemoteView, _ authored: some RemoteView,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    #expect(
      try SpacingDocument.bytes(themed) == SpacingDocument.bytes(authored),
      sourceLocation: sourceLocation)
  }

  @Test(arguments: edgeSets)
  func eachEdgeTakesTheThemesPadding(edges: RemoteEdgeSet) throws {
    let square = SpacingReader.square()
    let authored = square.padding(edges, RemoteFloat(Self.themesPadding))

    try expectSameDocument(
      square.padding(edges).environment(
        \.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)), authored)
    try expectSameDocument(
      square.padding(edges, nil).environment(
        \.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)),
      authored)
  }

  @Test(arguments: edgeSets)
  func eachEdgeWithoutAThemeIs16Points(edges: RemoteEdgeSet) throws {
    let square = SpacingReader.square()

    try expectSameDocument(square.padding(edges), square.padding(edges, Self.systemPadding))
  }

  @Test func aThemeInsideThePaddingDoesNotReachIt() throws {
    let square = SpacingReader.square()

    try expectSameDocument(
      square.environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)).padding(),
      square.padding(Self.systemPadding))
  }

  @Test func eachPaddingTakesTheThemeAroundIt() throws {
    let square = SpacingReader.square()

    try expectSameDocument(
      square.padding()
        .environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding))
        .padding(.horizontal)
        .environment(\.baseTheme.defaultPadding, RemoteFloat(Self.outerPadding)),
      square.padding(RemoteFloat(Self.themesPadding))
        .padding(.horizontal, RemoteFloat(Self.outerPadding)))
  }

  @Test func theAuthorsLengthWinsInsideAndOutsideATheme() throws {
    let square = SpacingReader.square()
    let authored = square.padding(Self.authorsPadding)

    try expectSameDocument(
      authored.environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)), authored)
    try expectSameDocument(
      square.environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding))
        .padding(Self.authorsPadding), authored)
    // The same theme without an author.
    try expectSameDocument(
      square.padding().environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)),
      square.padding(RemoteFloat(Self.themesPadding)))
  }

  @Test func anAuthorsZeroIsNotTheThemes() throws {
    let unpadded = SpacingReader.square().padding(0)

    try expectSameDocument(
      unpadded.environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)), unpadded)
  }

  @Test func aThemesZeroIsAnAuthorsZeroInARow() throws {
    let square = SpacingReader.square()
    let themed = RemoteHStack {
      square
      square.padding()
      RemoteHStack { RemoteSpacer() }.padding(.leading)
      square
    }
    let authored = RemoteHStack {
      square
      square.padding(0)
      RemoteHStack { RemoteSpacer() }.padding(.leading, 0)
      square
    }

    try expectSameDocument(themed.environment(\.baseTheme.defaultPadding, 0), authored)
  }

  @Test func aThemesPaddingInARowIsTheAuthors() throws {
    let square = SpacingReader.square()
    let themed = RemoteHStack {
      square.padding()
      RemoteSpacer().padding(.horizontal)
      square.padding(.trailing)
    }
    let padding = RemoteFloat(Self.themesPadding)
    let authored = RemoteHStack {
      square.padding(padding)
      RemoteSpacer().padding(.horizontal, padding)
      square.padding(.trailing, padding)
    }

    try expectSameDocument(
      themed.environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)), authored)
  }

  @Test func thePaddingKeepsItsPlaceAmongTheModifiers() throws {
    let square = SpacingReader.square()
    let padding = RemoteFloat(Self.themesPadding)

    try expectSameDocument(
      square.padding().background(.red).padding(.top).offset(x: 4)
        .environment(\.baseTheme.defaultPadding, RemoteFloat(Self.themesPadding)),
      square.padding(padding).background(.red).padding(.top, padding).offset(x: 4))
  }
}
