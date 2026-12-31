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
    let session = try open(kind, at: place)
    // Only the kind that reads the clock sees it move, so none can pass by reading it instead.
    let hours = kind == .systemValue ? [firstValue, secondValue] : [0, 0]

    let playedFirst = try played(in: session, at: place, hour: hours[0])
    try change(kind, in: session)
    let playedSecond = try played(in: session, at: place, hour: hours[1])

    #expect(playedFirst == firstValue)
    #expect(playedSecond == (kind == .constant ? firstValue : secondValue))
  }

  /// A canvas's size exists only inside its drawing. The square's right edge is the size plus 4.
  @Test func aCanvasSizeIsPlayedInBothEdgesOfAShape() throws {
    let rightEdges: [Float] = [10, 13]
    let canvas = RemoteCanvas { context, size in
      context.fill(NumberPlace.square(x: size.width), with: .red)
    }
    let session = try open(
      RemoteVStack { canvas.frame(width: RemoteFloat(hostNumber), height: 10) })

    let playedFirst = try sides(ofTheDrawingIn: session)
    try change(.variable, in: session)
    let playedSecond = try sides(ofTheDrawingIn: session)

    #expect(playedFirst == [firstValue, rightEdges[0]])
    #expect(playedSecond == [secondValue, rightEdges[1]])
  }

  /// The left and the right edge of the drawn rectangle, in points.
  private func sides(ofTheDrawingIn session: NativeSwiftDocumentSession) throws -> [Float] {
    let drawing = try #require(flatten(session.snapshot().root).flatMap(\.commands).first)
    return [drawing.values[0], drawing.values[2]].map { $0 / pixelsPerPoint }
  }

  /// An edge is a sum, and each of its parts may be a constant or live.
  @Test(arguments: [
    SquareOfNumbers("of constants", from: 6, side: 2.5),
    SquareOfNumbers("of a live start", from: RemoteFloat(hostNumber), side: 2.5),
    SquareOfNumbers("of a live side", from: 6, side: RemoteFloat(hostHalf)),
    SquareOfNumbers("of live numbers", from: RemoteFloat(hostNumber), side: RemoteFloat(hostHalf)),
  ])
  func aSquareEndsWhereItsStartAndSideAddUp(square: SquareOfNumbers) throws {
    let end: Float = 8.5
    let canvas = RemoteCanvas { context, _ in context.fill(square.shape, with: .red) }
    let session = try open(canvas.frame(width: 40, height: 40))

    let drawing = try #require(flatten(session.snapshot().root).flatMap(\.commands).first)

    #expect(
      drawing.values.map { $0 / pixelsPerPoint } == [firstValue, firstValue, end, end])
  }

  /// The left and top edges are differences, and each of their parts may be a constant or live.
  @Test(arguments: [
    ArcOfNumbers("of a live radius", around: 6, radius: RemoteFloat(hostHalf)),
    ArcOfNumbers("of live numbers", around: RemoteFloat(hostNumber), radius: RemoteFloat(hostHalf)),
  ])
  func anArcReachesItsRadiusToEachSide(arc: ArcOfNumbers) throws {
    let (start, end): (Float, Float) = (3.5, 8.5)
    let (startOfLargerRadius, endOfLargerRadius): (Float, Float) = (2, 10)
    let canvas = RemoteCanvas { context, _ in context.fill(arc.shape, with: .red) }
    let session = try open(canvas.frame(width: 40, height: 40))

    let playedFirst = try edges(ofTheArcIn: session)
    try #require(session.setFloat(secondHalf, for: hostHalf.name))
    let playedSecond = try edges(ofTheArcIn: session)

    #expect(playedFirst == [start, start, end, end])
    #expect(
      playedSecond == [
        startOfLargerRadius, startOfLargerRadius, endOfLargerRadius, endOfLargerRadius,
      ])
  }

  /// The left, top, right and bottom edges of the drawn arc's oval, in points.
  private func edges(ofTheArcIn session: NativeSwiftDocumentSession) throws -> [Float] {
    let drawing = try #require(flatten(session.snapshot().root).flatMap(\.commands).first)
    return drawing.values.prefix(4).map { $0 / pixelsPerPoint }
  }

  /// An arc around a point of 6 and 6 with a radius of 2.5.
  struct ArcOfNumbers: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let shape: RemoteDrawShape

    init(_ testDescription: String, around middle: RemoteFloat, radius: RemoteFloat) {
      self.testDescription = testDescription
      shape = .arc(
        center: RemotePoint(x: middle, y: middle), radius: radius, startAngle: 0, sweep: 90)
    }
  }

  /// A square whose start is 6 and whose side is 2.5.
  struct SquareOfNumbers: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let shape: RemoteDrawShape

    init(_ testDescription: String, from start: RemoteFloat, side: RemoteFloat) {
      self.testDescription = testDescription
      shape = .rect(RemoteRect(x: start, y: start, width: side, height: side))
    }
  }

  private func document(_ view: some RemoteView) -> RemoteDocument {
    RemoteDocument(width: 100, height: 100, displayScale: Double(pixelsPerPoint)) { view }
  }

  private func open(_ view: some RemoteView) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document(view).encodedData())
  }

  private func open(
    _ kind: NumberKind, at place: NumberPlace
  ) throws -> NativeSwiftDocumentSession {
    let position = RemoteScrollPosition()
    let number: RemoteFloat
    switch kind {
    case .constant: number = 6
    case .variable: number = RemoteFloat(hostNumber)
    case .systemValue: number = RemoteFloat(.hour)
    case .integerView: number = RemoteFloat(RemoteInt(hostInteger))
    case .arithmetic: number = RemoteFloat(hostHalf) * 2 + 1
    case .scrollPosition: number = position.offset
    #if RemoteState
      case .state: return try open(StateScene(place: place))
    #endif
    }
    return try open(NumberScene(number: number, place: place, position: position))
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
    #if RemoteState
      case .state: try tapSquare(under: #require(rows(session).last), in: session)
    #endif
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
  case constant, variable, systemValue, integerView, arithmetic, scrollPosition
  #if RemoteState
    case state
  #endif
}

/// A number in its place, above a scroll view that can change it.
private struct NumberScene: RemoteView {
  let number: RemoteFloat
  let place: NumberPlace
  let position: RemoteScrollPosition

  var body: some RemoteView {
    RemoteVStack {
      place.view(number)
      RemoteScrollView(position: position, initialOffset: Double(firstValue)) {
        RemoteColor.red.frame(width: 10, height: 500)
      }
    }
  }
}

#if RemoteState
  /// A state in its place, above a square that sets it.
  private struct StateScene: RemoteView {
    @RemoteState private var level: RemoteFloat = 6
    let place: NumberPlace

    var body: some RemoteView {
      RemoteVStack {
        place.view(level)
        RemoteColor.blue.frame(width: 10, height: 10)
          .onTapGesture($level.set(to: RemoteFloat(secondValue)))
      }
    }
  }
#endif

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
