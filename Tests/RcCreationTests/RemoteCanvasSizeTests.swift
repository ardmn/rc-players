@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A canvas that draws with its size: where the size is written, and what the Swift player draws.
@Suite struct RemoteCanvasSizeTests {
  enum Container: CaseIterable {
    case row, column, underView, overView, scrollView, ifBranch, switchBranch
  }

  private static let documentSide = 100.0
  private static let frameSide: Float = 24
  private static let otherFrameSide: Float = 40
  private static let halfFrameSide: Float = 12
  private static let resizedDocument = NativeSwiftMeasuredSize(width: 160, height: 80)
  private static let paddingLength: RemoteFloat = 3
  private static let markSide: RemoteFloat = 4
  private static let pixelsPerPoint = 1.0

  // MARK: Written operations

  /// Outside its canvas a size has no component to be measured.
  @Test(arguments: [1.0, 2.0])
  func aCanvasSizeOutsideItsCanvasIsRefused(displayScale: Double) {
    var keptWidth: RemoteFloat = 0
    let canvas = RemoteCanvas { _, size in keptWidth = size.width }
    let document = RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: displayScale
    ) {
      canvas
      RemoteColor.red.frame(width: keptWidth)
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
  }

  /// The size is the first fault of an expression, wherever it stands.
  @Test(
    arguments: [
      { @Sendable width in RemoteFloat(RemoteInt(truncating: width * 2) + 1) },
      { @Sendable width in RemoteFloat(Float.infinity) + width },
    ] as [@Sendable (RemoteFloat) -> RemoteFloat])
  func anExpressionOfACanvasSizeIsRefusedOutsideItsCanvas(
    length: @Sendable (RemoteFloat) -> RemoteFloat
  ) {
    var keptWidth: RemoteFloat = 0
    let canvas = RemoteCanvas { _, size in keptWidth = size.width }
    let document = Self.document {
      canvas
      RemoteColor.red.frame(width: length(keptWidth))
    }

    #expect(throws: RemoteEncodingError.canvasSizeOutsideCanvas) { try document.encodedData() }
  }

  @Test func aDrawingThatReadsNoSizeWritesNoSizeValue() throws {
    let document = Self.document {
      RemoteCanvas { context, _ in
        context.fill(
          .rect(RemoteRect(x: 0, y: 0, width: Self.markSide, height: Self.markSide)), with: .red)
      }
    }

    let wire = try CanvasSizeWire(document)

    #expect(wire.values.isEmpty)
  }

  @Test func aSizeReadTwiceIsWrittenOncePerDimension() throws {
    let document = Self.document {
      RemoteCanvas { context, size in
        context.fill(.rect(size.bounds), with: .red)
        context.fill(.circle(center: size.center, radius: size.width), with: .blue)
      }
    }

    let wire = try CanvasSizeWire(document)

    #expect(
      wire.values.map(\.type).sorted() == [ComponentValue.width, ComponentValue.height].sorted())
  }

  /// The player measures it in pixels, which a drawing takes.
  @Test func aLengthThatIsTheSizeIsDrawnWithoutScalingIt() throws {
    let document = RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: 2
    ) {
      RemoteCanvas { context, size in
        context.fill(
          .circle(center: RemotePoint(x: 0, y: 0), radius: size.width), with: .red)
      }
    }

    let wire = try CanvasSizeWire(document)

    let drawing = try #require(wire.drawings.first)
    let width = try #require(wire.values.first { $0.type == ComponentValue.width })
    #expect(drawing.reads == [width.valueID])
  }

  @Test func theSizeValuesStandInTheContentTheyName() throws {
    let document = Self.document { Self.boundsFill(.red) }

    let wire = try CanvasSizeWire(document)

    let content = try #require(wire.contents.first)
    #expect(wire.values.count == 2)
    #expect(wire.values.map(\.componentID) == [content, content])
    #expect(wire.misplacedValues == [])
  }

  @Test func theSizeValuesStandBeforeTheDrawingThatReadsThem() throws {
    let document = Self.document { Self.boundsFill(.red) }

    let wire = try CanvasSizeWire(document)

    let drawing = try #require(wire.drawings.first)
    #expect(wire.values.count == 2)
    #expect(wire.values.allSatisfy { $0.index < drawing.index })
  }

  @Test func twoCanvasesEachNameTheirOwnContent() throws {
    let document = Self.document {
      RemoteVStack {
        Self.boundsFill(.red)
        Self.boundsFill(.blue)
      }
    }

    let wire = try CanvasSizeWire(document)

    try #require(wire.contents.count == 2)
    #expect(wire.values.map(\.componentID) == wire.contents.flatMap { [$0, $0] })
    #expect(wire.misplacedValues == [])
  }

  @Test(arguments: [true, false])
  func aPaddedCanvasStillWritesItsSizeInItsContent(isPaddingOutermost: Bool) throws {
    let side = RemoteFloat(Self.frameSide)
    let document = Self.document {
      if isPaddingOutermost {
        Self.boundsFill(.red).frame(width: side, height: side).padding(Self.paddingLength)
      } else {
        Self.boundsFill(.red).padding(Self.paddingLength).frame(width: side, height: side)
      }
    }

    let wire = try CanvasSizeWire(document)

    let content = try #require(wire.contents.first)
    #expect(wire.values.map(\.componentID) == [content, content])
    #expect(wire.misplacedValues == [])
  }

  // MARK: Swift player

  @Test func aBoundsFillCoversItsFrame() throws {
    let side = RemoteFloat(Self.frameSide)
    let session = try Self.open(
      Self.document { Self.boundsFill(.red).frame(width: side, height: side) })

    let drawn = try Self.drawn(session, .red)

    #expect(drawn == [[0, 0, Self.frameSide, Self.frameSide]])
  }

  @Test func aCircleAtTheCentreCoversItsFrame() throws {
    let side = RemoteFloat(Self.frameSide)
    let radius = RemoteFloat(Self.halfFrameSide)
    let session = try Self.open(
      Self.document {
        RemoteCanvas { context, size in
          context.fill(.circle(center: size.center, radius: radius), with: .red)
        }
        .frame(width: side, height: side)
      })

    let drawn = try Self.drawn(session, .red)

    #expect(drawn == [[Self.halfFrameSide, Self.halfFrameSide, Self.halfFrameSide]])
  }

  @Test func aCanvasWithNoFrameFillsTheDocument() throws {
    let session = try Self.open(Self.document { Self.boundsFill(.red) })
    let side = Float(Self.documentSide)

    let drawn = try Self.drawn(session, .red)

    #expect(drawn == [[0, 0, side, side]])
  }

  @Test func aCanvasFollowsTheDocumentsNewSize() throws {
    let session = try Self.open(Self.document { Self.boundsFill(.red) })
    let bound = try session.snapshot().sizeBoundComponents
    let measured = Dictionary(uniqueKeysWithValues: bound.map { ($0, Self.resizedDocument) })

    let drawn = try Self.drawn(session, .red, measured: measured)

    #expect(drawn == [[0, 0, Self.resizedDocument.width, Self.resizedDocument.height]])
  }

  @Test func aCanvasFollowsAFrameTheHostWrites() throws {
    let side = RemoteVariable("side", default: Double(Self.frameSide))
    let session = try Self.open(
      Self.document {
        Self.boundsFill(.red).frame(width: RemoteFloat(side), height: RemoteFloat(side))
      })
    try #require(try Self.drawn(session, .red) == [[0, 0, Self.frameSide, Self.frameSide]])

    try #require(session.setFloat(Self.otherFrameSide, for: side.name))

    #expect(try Self.drawn(session, .red) == [[0, 0, Self.otherFrameSide, Self.otherFrameSide]])
  }

  @Test(arguments: Container.allCases)
  func twoCanvasesEachDrawTheirOwnSize(container: Container) throws {
    let shown = RemoteVariable("shown", default: 0)
    let hidden = RemoteVariable("hidden", default: false)
    let small = RemoteFloat(Self.frameSide)
    let large = RemoteFloat(Self.otherFrameSide)
    let mark = Self.markSide
    @RemoteViewBuilder func canvases() -> some RemoteView {
      Self.boundsFill(.red).frame(width: small, height: small)
      Self.boundsFill(.blue).frame(width: large, height: large)
    }
    let session = try Self.open(
      Self.document {
        switch container {
        case .row: RemoteHStack { canvases() }
        case .column: RemoteVStack { canvases() }
        case .underView:
          RemoteZStack {
            canvases()
            RemoteColor.green.frame(width: mark, height: mark)
          }
        case .overView:
          RemoteZStack {
            RemoteColor.green.frame(width: mark, height: mark)
            canvases()
          }
        case .scrollView: RemoteScrollView { canvases() }
        case .ifBranch: RemoteIf(shown == 0) { canvases() }
        case .switchBranch:
          RemoteSwitch(hidden) { isHidden in
            if isHidden { RemoteText("Hidden") } else { RemoteVStack { canvases() } }
          }
        }
      })

    let red = try Self.drawn(session, .red)
    let blue = try Self.drawn(session, .blue)

    #expect(red == [[0, 0, Self.frameSide, Self.frameSide]])
    #expect(blue == [[0, 0, Self.otherFrameSide, Self.otherFrameSide]])
  }

  // MARK: Helpers

  static func document(
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(
      width: documentSide, height: documentSide, displayScale: pixelsPerPoint, content: content)
  }

  private static func boundsFill(_ color: RemoteColor) -> RemoteCanvas {
    RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: color) }
  }

  private static func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// The numbers of every command the session draws in `color`.
  private static func drawn(
    _ session: NativeSwiftDocumentSession, _ color: RemoteColorValue,
    measured: [Int: NativeSwiftMeasuredSize] = [:]
  ) throws -> [[Float]] {
    func commands(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot] {
      node.commands + node.children.flatMap(commands)
    }
    return try commands(session.snapshot(measuredComponents: measured).root)
      .filter { $0.colorARGB == UInt32(bitPattern: color.argb) }
      .map(\.values)
  }
}
