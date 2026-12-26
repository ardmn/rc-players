import RcCreation
import RcWireOperations
import Testing

/// A row spaces a view in a `frame(..., alignment:)` as in a plain frame: SwiftUI's alignment moves
/// the view in its frame and changes no spacing.
@Suite struct RemoteAlignedFrameSpacingTests {
  /// What stands in the frame, between two squares.
  enum Member: CaseIterable {
    case square, rowEndingInSpacer, rowOfASpacer, emptyRow, columnOfASpacer, canvas, roundedSquare
    case scrollViewOfASpacer, scrolledColumn
    case button, buttonOfAnEmptyLabel, buttonOfAnEmptyRow, buttonOfAnAlignedSquare,
      buttonOfAnEmptyRowAndASquare
    case hiddenSquare, goneSquare, squareShownWhilePlaying

    @RemoteViewBuilder var view: some RemoteView {
      let side = RemoteAlignedFrameSpacingTests.side
      let square = RemoteColor.black.frame(width: side, height: side)
      switch self {
      case .square: square
      case .rowEndingInSpacer:
        RemoteHStack {
          square
          RemoteSpacer()
        }
      case .rowOfASpacer: RemoteHStack { RemoteSpacer() }
      case .emptyRow: RemoteHStack {}
      case .columnOfASpacer: RemoteVStack { RemoteSpacer() }
      case .canvas:
        RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: .black) }
      case .roundedSquare: square.background(.black, in: .roundedRectangle(cornerRadius: 2))
      case .button: RemoteButton(action: .host(id: 1)) { square }
      case .scrollViewOfASpacer: RemoteScrollView(.horizontal) { RemoteSpacer() }
      case .scrolledColumn: RemoteScrollView { square }
      case .buttonOfAnEmptyLabel: RemoteButton(action: .host(id: 1)) {}
      case .buttonOfAnEmptyRow: RemoteButton(action: .host(id: 1)) { RemoteHStack {} }
      case .buttonOfAnAlignedSquare:
        RemoteButton(action: .host(id: 1)) { square.frame(width: 30, alignment: .leading) }
      case .buttonOfAnEmptyRowAndASquare:
        RemoteButton(action: .host(id: 1)) {
          RemoteHStack {}
          square
        }
      case .hiddenSquare: square.hidden()
      case .goneSquare: square.visibility(.gone)
      case .squareShownWhilePlaying:
        square.visible(if: RemoteBool(RemoteVariable("isShown", default: true)))
      }
    }
  }

  /// The frame, and a padding inside or outside it.
  enum Framing: CaseIterable {
    case width, height, filledWidth, paddedInside, paddedOutside, framedTwice

    func plain(_ view: some RemoteView) -> AnyRemoteView {
      let (length, inset) = (RemoteAlignedFrameSpacingTests.length, RemoteFloat(4))
      return switch self {
      case .width: AnyRemoteView(view.frame(width: length))
      case .height: AnyRemoteView(view.frame(height: length))
      case .filledWidth: AnyRemoteView(view.frame(maxWidth: .infinity))
      case .paddedInside: AnyRemoteView(view.padding(.leading, inset).frame(height: length))
      case .paddedOutside: AnyRemoteView(view.frame(height: length).padding(.leading, inset))
      case .framedTwice: AnyRemoteView(view.frame(height: length).frame(width: length))
      }
    }

    func aligned(_ view: some RemoteView) -> AnyRemoteView {
      let (length, inset) = (RemoteAlignedFrameSpacingTests.length, RemoteFloat(4))
      return switch self {
      case .width: AnyRemoteView(view.frame(width: length, alignment: .trailing))
      case .height: AnyRemoteView(view.frame(height: length, alignment: .trailing))
      case .filledWidth: AnyRemoteView(view.frame(maxWidth: .infinity, alignment: .trailing))
      case .paddedInside:
        AnyRemoteView(view.padding(.leading, inset).frame(height: length, alignment: .trailing))
      case .paddedOutside:
        AnyRemoteView(view.frame(height: length, alignment: .trailing).padding(.leading, inset))
      case .framedTwice:
        AnyRemoteView(view.frame(height: length, alignment: .trailing).frame(width: length))
      }
    }
  }

  private static let side: RemoteFloat = 10
  private static let length: RemoteFloat = 60
  /// SwiftUI's gap, which no other box in these rows is as wide as.
  private static let gap: Float = 8

  @Test(arguments: Member.allCases, Framing.allCases)
  func anAlignedFrameHasTheGapsOfAPlainOne(member: Member, framing: Framing) throws {
    let plain = framing.plain(member.view)
    let aligned = framing.aligned(member.view)

    #expect(try Self.gapsBefore(aligned) == Self.gapsBefore(plain))
    #expect(try Self.gapsAfter(aligned) == Self.gapsAfter(plain))
  }

  @Test func aViewInAnAlignedFrameHasAGapOnEachSide() throws {
    let framed = AnyRemoteView(Member.square.view.frame(width: Self.length, alignment: .leading))

    #expect(try Self.gapsBefore(framed) == 1)
    #expect(try Self.gapsAfter(framed) == 1)
  }

  @Test func anAlignedFrameOfNoWidthKeepsASpacersSideWithoutAGap() throws {
    let framed = AnyRemoteView(
      Member.rowEndingInSpacer.view.frame(height: Self.length, alignment: .leading))

    #expect(try Self.gapsBefore(framed) == 1)
    #expect(try Self.gapsAfter(framed) == 0)
  }

  /// A disabled button has no tap, so what describes it goes on the label rather than on the box.
  @Test func aDisabledButtonOfAnAlignedFrameHasAGapOnEachSide() throws {
    let label = Member.rowEndingInSpacer.view.frame(width: Self.length, alignment: .leading)
    let button = AnyRemoteView(RemoteButton(action: .host(id: 1)) { label }.disabled(true))

    #expect(try Self.gapsBefore(button) == 1)
    #expect(try Self.gapsAfter(button) == 1)
  }

  private static func gapsBefore(_ member: AnyRemoteView) throws -> Int {
    try gaps(
      RemoteHStack {
        Member.square.view
        member
      })
  }

  private static func gapsAfter(_ member: AnyRemoteView) throws -> Int {
    try gaps(
      RemoteHStack {
        member
        Member.square.view
      })
  }

  /// How many gap boxes `row` is written with.
  private static func gaps(_ row: some RemoteView) throws -> Int {
    let document = RemoteDocument(width: 200, height: 200, displayScale: 1) { row }
    return try WireDocument.load(from: document.encode()).operations.count { operation in
      guard case .widthModifierOperation(let width) = operation else { return false }
      return width.type == WidthModifierOperation.exact && width.value == gap
    }
  }
}
