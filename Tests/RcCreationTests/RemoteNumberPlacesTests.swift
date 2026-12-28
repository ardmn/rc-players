#if RemoteState
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  @testable import RcCreation

  /// Every number below is first 6, then 9; lengths are doubled in pixels.
  private let firstValue: Float = 6
  private let secondValue: Float = 9
  private let pixelsPerPoint: Float = 2

  private let hostNumber = RemoteVariable("number", default: 6.0)
  private let hostInteger = RemoteVariable("integer", default: 6)
  /// The arithmetic on it is `2 * half + 1`.
  private let hostHalf = RemoteVariable("half", default: 2.5)
  private let secondHalf: Float = 4

  /// Each kind of number in each place that takes one, read back through the native player.
  @Suite struct RemoteNumberPlacesTests {
    private static let millisecondsPerHour: Int64 = 3_600_000

    @Test(arguments: NumberKind.allCases, NumberPlace.allCases)
    func aNumberIsPlayedInItsPlace(kind: NumberKind, place: NumberPlace) throws {
      let session = try open(NumberScene(kind: kind, place: place))

      let playedFirst = try played(in: session, at: place, hour: firstValue)
      try change(kind, in: session)
      let playedSecond = try played(in: session, at: place, hour: secondValue)

      #expect(playedFirst == firstValue)
      #expect(playedSecond == (kind == .constant ? firstValue : secondValue))
    }

    /// A canvas's size exists only inside its drawing.
    @Test func aCanvasSizeIsPlayedInAShape() throws {
      let canvas = RemoteCanvas { context, size in
        context.fill(NumberPlace.square(x: size.width), with: .red)
      }
      let session = try open(
        RemoteVStack { canvas.frame(width: RemoteFloat(hostNumber), height: 10) })

      let playedFirst = try played(in: session, at: .shape)
      try change(.variable, in: session)
      let playedSecond = try played(in: session, at: .shape)

      #expect([playedFirst, playedSecond] == [firstValue, secondValue])
    }

    @Test(
      arguments: [
        RemoteFloat(5) + 1, RemoteFloat(8) - 2, RemoteFloat(2) * 3, RemoteFloat(12) / 2,
        RemoteFloat(13) % 7, .min(6, 9), .max(6, -1), RemoteFloat(-6).magnitude,
        RemoteFloat(9).clamped(to: 0...6),
      ], NumberPlace.allCases)
    func aComputedSixEncodesAsTheLiteral(computed: RemoteFloat, place: NumberPlace) throws {
      let literalDocument = document(place.view(6))

      let computedDocument = document(place.view(computed))

      #expect(try computedDocument.encode() == literalDocument.encode())
    }

    private func document(_ view: some RemoteView) -> RemoteDocument {
      RemoteDocument(width: 100, height: 100, displayScale: Double(pixelsPerPoint)) { view }
    }

    private func open(_ view: some RemoteView) throws -> NativeSwiftDocumentSession {
      try NativeSwiftDocumentSession.open(data: document(view).encodedData())
    }

    /// Gives the number its second value the way its kind gets one; the hour comes with each read.
    private func change(_ kind: NumberKind, in session: NativeSwiftDocumentSession) throws {
      switch kind {
      case .constant, .systemValue: break
      case .variable: #expect(session.setFloat(secondValue, for: hostNumber.name))
      case .integerView: #expect(session.setInteger(Int(secondValue), for: hostInteger.name))
      case .arithmetic: #expect(session.setFloat(secondHalf, for: hostHalf.name))
      case .scrollPosition:
        let positionID = try #require(
          flatten(session.snapshot().root).compactMap(\.scrollPositionID).first)
        #expect(session.setFloat(secondValue * pixelsPerPoint, forID: positionID))
      case .state: try tapSquare(under: #require(rows(session).last), in: session)
      }
    }

    /// The views of the document's stack.
    private func rows(
      _ session: NativeSwiftDocumentSession, wallClock: NativeSwiftWallClock? = nil
    ) throws -> [NativeSwiftNodeSnapshot] {
      func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
        node.children.flatMap { $0.kind == .content ? components($0) : [$0] }
      }
      let root = try session.snapshot(wallClock: wallClock).root
      return components(try #require(components(root).first))
    }

    private func tapSquare(
      under node: NativeSwiftNodeSnapshot, in session: NativeSwiftDocumentSession
    ) throws {
      let square = try #require(flatten(node).first { $0.isClickable })
      _ = try session.click(componentID: square.componentID, timeSeconds: 0)
    }

    /// The number the player holds at `place`, in points, at `hour` o'clock UTC.
    private func played(
      in session: NativeSwiftDocumentSession, at place: NumberPlace, hour: Float = 0
    ) throws -> Float? {
      let wallClock = NativeSwiftWallClock(epochMillis: Int64(hour) * Self.millisecondsPerHour)
      let view = try #require(rows(session, wallClock: wallClock).first)
      switch place {
      case .padding: return view.padding.left / pixelsPerPoint
      case .frame: return view.widthValue / pixelsPerPoint
      case .offset: return view.offsetX / pixelsPerPoint
      case .shape:
        return flatten(view).flatMap(\.commands).first?.values.first.map { $0 / pixelsPerPoint }
      case .action:
        try tapSquare(under: view, in: session)
        let tapped = try #require(rows(session, wallClock: wallClock).first)
        return flatten(tapped).compactMap(\.text?.value).first.flatMap(Float.init)
      }
    }
  }

  enum NumberKind: CaseIterable {
    case constant, variable, systemValue, integerView, arithmetic, scrollPosition, state
  }

  /// A number in its place, above what can change it: a scroll view and a square that sets the state.
  private struct NumberScene: RemoteView {
    @RemoteState private var level: RemoteFloat = 6
    let kind: NumberKind
    let place: NumberPlace
    private let position = RemoteScrollPosition()

    init(kind: NumberKind, place: NumberPlace) { (self.kind, self.place) = (kind, place) }

    var body: some RemoteView {
      RemoteVStack {
        place.view(number)
        RemoteScrollView(position: position, initialOffset: Double(firstValue)) {
          RemoteColor.red.frame(width: 10, height: 500)
        }
        RemoteColor.blue.frame(width: 10, height: 10)
          .onTapGesture($level.set(to: RemoteFloat(secondValue)))
      }
    }

    private var number: RemoteFloat {
      switch kind {
      case .constant: 6
      case .variable: RemoteFloat(hostNumber)
      case .systemValue: RemoteFloat(.hour)
      case .integerView: RemoteFloat(RemoteInt(hostInteger))
      case .arithmetic: RemoteFloat(hostHalf) * 2 + 1
      case .scrollPosition: position.offset
      case .state: level
      }
    }
  }

  enum NumberPlace: CaseIterable {
    case padding, frame, offset, shape, action

    private static let actionTarget = RemoteVariable("target", default: -1.0)

    static func square(x: RemoteFloat) -> RemoteDrawShape {
      .rect(RemoteRect(x: x, y: 0, width: 4, height: 4))
    }

    @RemoteViewBuilder func view(_ number: RemoteFloat) -> some RemoteView {
      let square = RemoteColor.blue.frame(width: 10, height: 10)
      switch self {
      case .padding: square.padding(number)
      case .frame: RemoteColor.blue.frame(width: number, height: 10)
      case .offset: square.offset(x: number)
      case .shape:
        RemoteCanvas { context, _ in context.fill(Self.square(x: number), with: .red) }
          .frame(width: 40, height: 40)
      case .action:
        RemoteVStack {
          RemoteText("\(Self.actionTarget, decimals: 0)")
          square.onTapGesture(.set(Self.actionTarget, to: number))
        }
      }
    }
  }
#endif
