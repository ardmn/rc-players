import RcCreation
import RcCreationAppleUI
import RcCreationFoundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// Whose `stackSpacing` a row and a spacer take, and where a row's gap stands.
@Suite struct RemoteThemeSpacingRowTests {
  private static let themesSpacing = 24.5
  private static let outerSpacing = 3.0
  fileprivate static let systemSpacing = 8.0
  private static let authorsSpacing = 11.0

  private typealias Reader = SpacingReader

  private func distances(
    displayScale: Double = 1, @RemoteViewBuilder in content: () -> some RemoteView
  ) throws -> [Double] {
    let session = try ThemeSession(
      RemoteDocument(
        width: ThemeSession.documentWidth, height: ThemeSession.documentHeight,
        displayScale: displayScale, content: content))
    return SpacingBoxes(drawnBy: try session.root(in: .light), hasSymbol: false).distances
  }

  @Test func aValueOnOneChildLeavesTheRowsGap() throws {
    let distances = try distances {
      RemoteHStack {
        Reader.square().environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
        Reader.square()
        Reader.square().environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
      }
    }

    #expect(distances == [Self.systemSpacing, Self.systemSpacing])
  }

  @Test func aValueOnOneChildLeavesTheGapOfTheThemeAroundTheRow() throws {
    let distances = try distances {
      RemoteHStack {
        Reader.square().environment(\.baseTheme.stackSpacing, RemoteFloat(Self.outerSpacing))
        Reader.square()
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(distances == [Self.themesSpacing])
  }

  @Test func aThemeWithoutASpacingWritesNoGap() throws {
    let themed = RemoteHStack {
      Reader.square()
      Reader.square()
    }
    .environment(\.baseTheme.stackSpacing, 0)
    let authored = RemoteHStack(spacing: 0) {
      Reader.square()
      Reader.square()
    }

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(authored))
  }

  @Test func aRowWithoutASpacingLeavesTheGapOfTheRowAroundIt() throws {
    let distances = try distances {
      RemoteHStack {
        Reader.square()
        RemoteHStack {
          Reader.square()
          Reader.square()
        }
        .environment(\.baseTheme.stackSpacing, 0)
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(distances == [Self.themesSpacing, 0])
  }

  /// 8 points at this scale are more pixels than a `Float` holds.
  @Test func aRowWithNothingToSpaceEncodesAtAnyScale() throws {
    let (hugeScale, tinyLength) = (1e38, 1e-38)
    let document = RemoteDocument(
      width: tinyLength, height: tinyLength, displayScale: hugeScale
    ) {
      RemoteHStack {}
    }

    #expect(throws: Never.self) { try document.encode() }
  }

  @Test func aRowInsideARowTakesItsOwnTheme() throws {
    let distances = try distances {
      RemoteHStack {
        Reader.square()
        RemoteHStack {
          Reader.square()
          Reader.square()
        }
        .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.outerSpacing))
    }

    #expect(distances == [Self.outerSpacing, Self.themesSpacing])
  }

  @Test func aRowKeepsTheGapOfTheViewsAfterAPlainButtonThatMayBeAbsent() throws {
    let distances = try distances {
      RemoteHStack {
        Member.buttonShownWhilePlaying.view
        Reader.square()
        Reader.square()
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(distances.last == Self.themesSpacing)
  }

  @Test func aSpacerTakesTheValueSetOnItself() throws {
    let themed = RemoteHStack(spacing: 0) {
      Reader.square()
      RemoteSpacer().environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
      Reader.square()
    }
    .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.outerSpacing))
    let authored = RemoteHStack(spacing: 0) {
      Reader.square()
      RemoteSpacer(minLength: Self.themesSpacing)
        .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.outerSpacing))
      Reader.square()
    }

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(authored))
  }

  @Test func aSpacersNilMinimumIsTheThemes() throws {
    let themed = RemoteVStack { RemoteSpacer(minLength: nil) }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    let authored = RemoteVStack { RemoteSpacer(minLength: Self.themesSpacing) }

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(authored))
  }

  @Test func theAuthorsSpacingWinsOverAThemeInsideTheRow() throws {
    let distances = try distances {
      RemoteVStack {
        RemoteHStack(spacing: Self.authorsSpacing) {
          Reader.square().environment(\.baseTheme.stackSpacing, RemoteFloat(Self.outerSpacing))
          Reader.square()
        }
        RemoteHStack {
          Reader.square()
          Reader.square()
        }
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(distances == [Self.authorsSpacing, Self.themesSpacing])
  }

  @Test(arguments: [RemoteHorizontalDistribution.leading, .center, .trailing])
  func aPackedRowTakesTheThemesGap(distribution: RemoteHorizontalDistribution) throws {
    let distances = try distances {
      RemoteHStack(distribution: distribution) {
        Reader.square()
        Reader.square()
      }
      .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(distances == [Self.themesSpacing])
  }

  @Test(arguments: [RemoteHorizontalDistribution.spaceBetween, .spaceAround, .spaceEvenly])
  func aRowThatLeavesSpaceHasNoGap(distribution: RemoteHorizontalDistribution) throws {
    let themed = RemoteHStack(distribution: distribution) {
      Reader.square()
      Reader.square()
    }
    .environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    let withoutGap = RemoteHStack(spacing: 0, distribution: distribution) {
      Reader.square()
      Reader.square()
    }

    #expect(try SpacingDocument.bytes(themed) == SpacingDocument.bytes(withoutGap))
  }

  @Test func theGapIsInPointsAtAnyDisplayScale() throws {
    let retinaScale = 2.0
    let row = RemoteHStack {
      Reader.square()
      Reader.square()
    }

    let pixels = try distances(displayScale: retinaScale) {
      row.environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing))
    }

    #expect(pixels == [Self.themesSpacing * retinaScale])
  }

  /// A view between two squares, some with no gap beside them.
  enum Member: CaseIterable {
    case square, text, spacer, emptyZStack, rowOfASpacer, columnOfASpacer, squareAndSpacer
    case hiddenSquare, goneSquare, squareShownWhilePlaying, button, paddedSquare, twoInForEach
    case squareAsWideAsAGap, buttonShownWhilePlaying

    @RemoteViewBuilder var view: some RemoteView {
      let square = SpacingReader.square()
      switch self {
      case .square: square
      case .text: RemoteText("Text")
      case .spacer: RemoteSpacer(length: 1)
      case .emptyZStack: RemoteZStack {}
      case .rowOfASpacer: RemoteHStack { RemoteSpacer(length: 1) }
      case .columnOfASpacer: RemoteVStack { RemoteSpacer(length: 1) }
      case .squareAndSpacer:
        square
        RemoteSpacer(length: 1)
      case .hiddenSquare: square.hidden()
      case .goneSquare: square.visibility(.gone)
      case .squareShownWhilePlaying:
        square.visible(if: RemoteBool(RemoteVariable("isShown", default: true)))
      case .button: RemoteButton(action: .host("open")) { square }.buttonStyle(.plain)
      case .buttonShownWhilePlaying:
        RemoteButton(action: .host("open")) { square }.buttonStyle(.plain)
          .visible(if: RemoteBool(RemoteVariable("isShown", default: true)))
      case .paddedSquare: square.padding(.leading, 2)
      case .twoInForEach: RemoteForEach(0..<2) { _ in SpacingReader.square() }
      case .squareAsWideAsAGap:
        RemoteColor.blue.frame(
          width: RemoteFloat(RemoteThemeSpacingRowTests.systemSpacing),
          height: SpacingReader.squareSide)
      }
    }
  }

  /// As SwiftUI's modifiers, each around what is before it.
  @Test func aSpacersLengthIsInsideItsPadding() throws {
    let (length, padding) = (Float(4), Float(5))
    let row = RemoteHStack(spacing: 0) {
      RemoteSpacer(length: RemoteFloat(Double(length))).padding(RemoteFloat(Double(padding)))
    }

    let spacer = try ThemeSession { row }.root(in: .light).allNodes.first {
      $0.widthValue == length
    }

    #expect(
      spacer?.layoutModifiers == [
        .padding(left: padding, top: padding, right: padding, bottom: padding),
        .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: length),
      ])
  }

  /// The members decide where a gap stands, the theme only how wide it is.
  @Test(arguments: Member.allCases, Member.allCases)
  func aGapStandsWhereARowWithoutAThemeHasOne(first: Member, second: Member) throws {
    let row = RemoteHStack {
      SpacingReader.square()
      first.view
      second.view
      SpacingReader.square()
    }

    let withoutTheme = try boxes(of: row, gap: Self.systemSpacing)
    let themed = try boxes(
      of: row.environment(\.baseTheme.stackSpacing, RemoteFloat(Self.themesSpacing)),
      gap: Self.themesSpacing)

    #expect(themed == withoutTheme)
  }

  /// A box of a row: a gap, or anything else by its width and colours.
  private enum RowBox: Equatable {
    case gap
    case member(width: Float, colors: [UInt32])
  }

  /// The row's boxes in order. Only an unpainted box is a gap, so a square as wide is not.
  private func boxes(of row: some RemoteView, gap: Double) throws -> [RowBox] {
    try ThemeSession { row }.root(in: .light).allNodes.map { node in
      !node.isPainted && node.widthValue == Float(gap)
        ? .gap : .member(width: node.widthValue, colors: node.paintedColors)
    }
  }
}
