#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  import RcCreationFoundation
  import Testing

  /// Where the AppKit player draws what a theme's lengths place, in points of the picture.
  @MainActor @Suite struct RemoteThemeSpacingPixelTests {
    /// Zero, a whole number and one with a fraction, none of them a system's length.
    nonisolated static let lengths = [0, wholeLength, fractionalLength]
    nonisolated static let iconSizes = [wholeLength, fractionalLength, largeIconSize]
    private nonisolated static let wholeLength = 13.0
    private nonisolated static let fractionalLength = 24.5
    private nonisolated static let largeIconSize = 50.0
    private static let systemStackSpacing = 8.0
    private static let systemPadding = 16.0
    private static let systemIconSize = 20.0

    private static let squareSide = 30.0

    private func square(_ paint: Paint) -> some RemoteView {
      paint.remote.frame(
        width: RemoteFloat(Self.squareSide), height: RemoteFloat(Self.squareSide))
    }

    // MARK: Rows

    private func gap(
      between first: Paint, and second: Paint, in picture: ScenePicture
    ) throws -> Double {
      let leading = try #require(picture.bounds(of: first))
      let trailing = try #require(picture.bounds(of: second))
      return trailing.minX - leading.maxX
    }

    @Test func aRowWithoutAThemeLeavesTheSystemsGap() throws {
      let row = RemoteHStack {
        square(.red)
        square(.green)
      }

      let picture = try remotePicture { row }

      #expect(try gap(between: .red, and: .green, in: picture) == Self.systemStackSpacing)
    }

    @Test(arguments: lengths)
    func aRowLeavesTheThemesGap(stackSpacing: Double) throws {
      let row = RemoteHStack {
        square(.red)
        square(.green)
      }

      let picture = try remotePicture {
        row.environment(\.baseTheme.stackSpacing, RemoteFloat(stackSpacing))
      }

      #expect(try gap(between: .red, and: .green, in: picture) == stackSpacing)
    }

    @Test(arguments: lengths)
    func aRowOfThreeLeavesTheThemesGapTwice(stackSpacing: Double) throws {
      let row = RemoteHStack {
        square(.red)
        square(.green)
        square(.blue)
      }

      let picture = try remotePicture {
        row.environment(\.baseTheme.stackSpacing, RemoteFloat(stackSpacing))
      }

      #expect(try gap(between: .red, and: .green, in: picture) == stackSpacing)
      #expect(try gap(between: .green, and: .blue, in: picture) == stackSpacing)
    }

    // MARK: Padding and icons

    /// A stack, as a colour of its own would also fill the padding around it.
    private var paddedSquare: some RemoteView {
      RemoteZStack { square(.red) }.padding().background(Paint.blue.remote)
    }

    private func expectInsets(
      of inner: Paint, in outer: Paint, _ inset: CGFloat, _ picture: ScenePicture
    ) throws {
      let content = try #require(picture.bounds(of: inner))
      let background = try #require(picture.bounds(of: outer))

      #expect(content.minX - background.minX == inset)
      #expect(content.minY - background.minY == inset)
      #expect(background.maxX - content.maxX == inset)
      #expect(background.maxY - content.maxY == inset)
    }

    @Test func paddingWithoutAThemeIsTheSystems() throws {
      let picture = try remotePicture { paddedSquare }

      try expectInsets(of: .red, in: .blue, Self.systemPadding, picture)
    }

    /// A padding of 0 leaves nothing of the background to see.
    @Test(arguments: lengths.filter { $0 > 0 })
    func paddingIsTheThemesOnEveryEdge(defaultPadding: Double) throws {
      let picture = try remotePicture {
        paddedSquare.environment(\.baseTheme.defaultPadding, RemoteFloat(defaultPadding))
      }

      try expectInsets(of: .red, in: .blue, defaultPadding, picture)
    }

    @Test func aThemesPaddingOfZeroCoversTheWholeBackground() throws {
      let picture = try remotePicture { paddedSquare.environment(\.baseTheme.defaultPadding, 0) }

      #expect(
        picture.bounds(of: .red)?.size == CGSize(width: Self.squareSide, height: Self.squareSide))
      #expect(picture.bounds(of: .blue) == nil)
    }

    private func iconBox(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> CGSize? {
      try remotePicture(content).bounds(of: .blue)?.size
    }

    @Test func anIconWithoutAThemeHasTheSystemsSide() throws {
      let box = try iconBox { RemoteIcon(.heartFill).background(Paint.blue.remote) }

      #expect(box == CGSize(width: Self.systemIconSize, height: Self.systemIconSize))
    }

    @Test(arguments: iconSizes)
    func anIconHasTheThemesSide(iconSize: Double) throws {
      let icon = RemoteIcon(.heartFill).background(Paint.blue.remote)

      let box = try iconBox { icon.environment(\.baseTheme.iconSize, RemoteFloat(iconSize)) }

      #expect(box == CGSize(width: iconSize, height: iconSize))
    }
  }
#endif
