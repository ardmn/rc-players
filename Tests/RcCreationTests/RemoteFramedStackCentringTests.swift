import RcCreation
import RcWireOperations
import Testing

/// Which waiting frame centres a stack, and what its box costs and keeps.
@Suite struct RemoteFramedStackCentringTests {
  private static let side: RemoteFloat = 10
  private static let length: RemoteFloat = 60
  private static let spacing = 4.0

  /// A row whose children the player lays out without a gap between them on the wire.
  enum RowWithoutAGap: CaseIterable {
    case noSpacing, automaticSpacing, spacerBetween

    /// Two squares, 60 wide: SwiftUI's middle needs no box where no gap can move it.
    @RemoteViewBuilder func view(_ distribution: RemoteHorizontalDistribution?) -> some RemoteView {
      switch self {
      case .noSpacing:
        RemoteHStack(spacing: 0, distribution: distribution) { squares }.frame(width: length)
      case .automaticSpacing:
        RemoteHStack(distribution: distribution) { squares }.frame(width: length)
      case .spacerBetween:
        RemoteHStack(spacing: spacing, distribution: distribution) {
          square
          RemoteSpacer()
          square
        }
        .frame(width: length)
      }
    }
  }

  /// Each box is two levels of the player's nesting limit, so these rows do without one.
  @Test(arguments: RowWithoutAGap.allCases)
  func aRowWithoutAGapIsCentredWithoutABox(row: RowWithoutAGap) throws {
    let centred = try Self.boxCount(row.view(nil))
    let leading = try Self.boxCount(row.view(.leading))

    #expect(centred == leading)
  }

  @Test func aColumnWithoutAGapIsCentredWithoutABox() throws {
    func column(_ distribution: RemoteVerticalDistribution?) -> some RemoteView {
      RemoteVStack(spacing: 0, distribution: distribution) { Self.squares }
        .frame(height: Self.length)
    }

    #expect(try Self.boxCount(column(nil)) == Self.boxCount(column(.top)))
  }

  /// What fills a column with a gap, or does not.
  enum ColumnMember: CaseIterable {
    case spacer, weighted, framedSpacer

    var fillsTheColumn: Bool { self != .framedSpacer }

    @RemoteViewBuilder func column(_ distribution: RemoteVerticalDistribution?) -> some RemoteView {
      switch self {
      case .spacer:
        RemoteVStack(spacing: spacing, distribution: distribution) {
          square
          RemoteSpacer()
          square
        }
        .frame(height: length)
      case .weighted:
        RemoteVStack(spacing: spacing, distribution: distribution) {
          square
          square.flexWeight(1)
        }
        .frame(height: length)
      case .framedSpacer:
        RemoteVStack(spacing: spacing, distribution: distribution) {
          square
          RemoteSpacer().frame(height: side)
          square
        }
        .frame(height: length)
      }
    }
  }

  /// A column without free room has nothing to centre.
  @Test(arguments: ColumnMember.allCases)
  func aColumnWithAGapHasABoxOnlyWhereItsChildrenLeaveRoom(member: ColumnMember) throws {
    let centred = try Self.boxCount(member.column(nil))
    let atTheTop = try Self.boxCount(member.column(.top))

    #expect((centred == atTheTop) == member.fillsTheColumn)
  }

  /// The frame leaves the other axis to the children, where the stack aligns them itself.
  @Test func aRowAtAnEdgeInAFrameOfOneWidthHasNoBox() throws {
    func row(_ distribution: RemoteHorizontalDistribution?) -> some RemoteView {
      RemoteHStack(alignment: .top, spacing: 0, distribution: distribution) { Self.squares }
        .frame(width: Self.length)
    }

    #expect(try Self.boxCount(row(nil)) == Self.boxCount(row(.leading)))
  }

  @Test func aColumnAtAnEdgeInAFrameOfOneHeightHasNoBox() throws {
    func column(_ distribution: RemoteVerticalDistribution?) -> some RemoteView {
      RemoteVStack(alignment: .leading, spacing: 0, distribution: distribution) { Self.squares }
        .frame(height: Self.length)
    }

    #expect(try Self.boxCount(column(nil)) == Self.boxCount(column(.top)))
  }

  /// The aligned frame places the stack at its own size, which a frame outside it does not change.
  @Test func aFrameOutsideAnAlignedOneDoesNotCentreTheStack() throws {
    func framed(_ distribution: RemoteHorizontalDistribution?) -> some RemoteView {
      RemoteHStack(spacing: Self.spacing, distribution: distribution) { Self.squares }
        .frame(height: Self.length, alignment: .top).frame(width: Self.length)
    }

    #expect(try Self.boxCount(framed(nil)) == Self.boxCount(framed(.leading)))
  }

  /// Before the mark of its content a box has only its modifiers, and a stack there is not laid out.
  @Test func theStackIsInTheContentOfItsBox() throws {
    let framed = RemoteHStack(spacing: Self.spacing) { Self.squares }.frame(width: Self.length)

    let codes = try Self.operations(framed).map(\.opCode)

    let row = try #require(codes.firstIndex(of: .rowLayout))
    let box = try #require(codes[..<row].lastIndex(of: .boxLayout))
    #expect(codes[box..<row].contains(.layoutContent))
  }

  /// A framed column with a gap, between two squares of a row with SwiftUI's own spacing.
  enum Member: CaseIterable {
    case squares, rowsEndingInSpacers, shownWhilePlaying, gone

    @RemoteViewBuilder var view: some RemoteView {
      let squares = RemoteVStack(spacing: spacing) { RemoteFramedStackCentringTests.squares }
        .frame(width: length, height: length)
      switch self {
      case .squares: squares
      case .rowsEndingInSpacers:
        RemoteVStack(spacing: spacing) {
          RemoteHStack {
            square
            RemoteSpacer()
          }
          RemoteHStack {
            square
            RemoteSpacer()
          }
        }
        .frame(width: length, height: length)
      case .shownWhilePlaying:
        squares.visible(if: RemoteBool(RemoteVariable("isShown", default: true)))
      case .gone: squares.visibility(.gone)
      }
    }

    /// SwiftUI spaces a view of a set width whatever it holds, and the squares themselves where the
    /// column is gone. `RemoteHStack` documents no gap beside a member that may be absent while playing.
    var gapCount: Int {
      switch self {
      case .squares, .rowsEndingInSpacers: 2
      case .shownWhilePlaying: 0
      case .gone: 1
      }
    }
  }

  @Test(arguments: Member.allCases)
  func aRowSpacesTheBoxOfAStackAsTheStackInItsFrame(member: Member) throws {
    let row = RemoteHStack {
      Self.square
      member.view
      Self.square
    }

    #expect(try Self.gapCount(row) == member.gapCount)
  }

  /// Whichever state shows, a switch is one child, so a gap stands between it and the text.
  @Test func aTextAndASwitchAreCentredByABox() throws {
    let content = FramedContent("a text and a switch") {
      RemoteText("a")
      RemoteSwitch(0, in: 0..<2) { _ in RemoteText("b") }
    }

    #expect(try content.centringBoxCount() == 1)
  }

  private static var square: some RemoteView {
    RemoteColor.black.frame(width: side, height: side)
  }

  @RemoteViewBuilder private static var squares: some RemoteView {
    square
    square
  }

  private static func operations(_ view: some RemoteView) throws -> [WireOperation] {
    let document = RemoteDocument(width: 200, height: 200, displayScale: 1) { view }
    return try WireDocument.load(from: document.encode()).operations
  }

  private static func boxCount(_ view: some RemoteView) throws -> Int {
    try operations(view).count { $0.opCode == .boxLayout }
  }

  /// How many boxes are as wide as SwiftUI's gap, which nothing else here is.
  private static func gapCount(_ view: some RemoteView) throws -> Int {
    let swiftUIGap: Float = 8
    return try operations(view).count { operation in
      guard case .widthModifierOperation(let width) = operation else { return false }
      return width.type == WidthModifierOperation.exact && width.value == swiftUIGap
    }
  }
}
