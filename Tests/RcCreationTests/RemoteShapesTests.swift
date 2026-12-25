@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The four shapes as views: the drawing each writes, and the client code that takes them.
@Suite struct RemoteShapesTests {
  enum Outline: CaseIterable {
    case rectangle, circleWide, circleTall, capsuleWide, capsuleTall
    case rounded0, rounded8, rounded12, rounded20, roundedNegative, rounded100

    var frame: (width: Float, height: Float) {
      switch self {
      case .circleTall, .capsuleTall: (shortFrameSide, longFrameSide)
      default: (longFrameSide, shortFrameSide)
      }
    }

    var operation: Operation {
      switch self {
      case .rectangle: .rectangle
      case .circleWide, .circleTall: .circle
      default: .roundedRectangle
      }
    }

    /// In points: a circle's centre and radius, or a rectangle's edges and corner radii.
    var points: [Float] {
      switch self {
      case .rectangle: [0, 0, 60, 40]
      case .circleWide: [30, 20, 20]
      case .circleTall: [20, 30, 20]
      case .capsuleWide: [0, 0, 60, 40, 20, 20]
      case .capsuleTall: [0, 0, 40, 60, 20, 20]
      case .rounded0, .roundedNegative: [0, 0, 60, 40, 0, 0]
      case .rounded8: [0, 0, 60, 40, 8, 8]
      case .rounded12: [0, 0, 60, 40, 12, 12]
      case .rounded20: [0, 0, 60, 40, 20, 20]
      // Written unchanged: the player clamps it.
      case .rounded100: [0, 0, 60, 40, 100, 100]
      }
    }

    @RemoteViewBuilder func view(_ color: RemoteColor) -> some RemoteView {
      switch self {
      case .rectangle: RemoteRectangle().fill(color)
      case .circleWide, .circleTall: RemoteCircle().fill(color)
      case .capsuleWide, .capsuleTall: RemoteCapsule().fill(color)
      case .rounded0: RemoteRoundedRectangle(cornerRadius: 0).fill(color)
      case .rounded8: RemoteRoundedRectangle(cornerRadius: 8).fill(color)
      case .rounded12: RemoteRoundedRectangle(cornerRadius: 12).fill(color)
      case .rounded20: RemoteRoundedRectangle(cornerRadius: 20).fill(color)
      case .roundedNegative: RemoteRoundedRectangle(cornerRadius: -5).fill(color)
      case .rounded100: RemoteRoundedRectangle(cornerRadius: 100).fill(color)
      }
    }
  }

  enum Operation: Equatable { case rectangle, roundedRectangle, circle }

  private static let longFrameSide: Float = 60
  private static let shortFrameSide: Float = 40
  private static let documentSide = 100.0
  private static let redValue = RemoteColorValue.hex(0xFF0000)
  private static let blueValue = RemoteColorValue.hex(0x0000FF)
  private static let red = RemoteColor.hex(0xFF0000)
  private static let blue = RemoteColor.hex(0x0000FF)

  // MARK: Draw operations

  @Test(arguments: Outline.allCases, [1.0, 2.0, 3.0])
  func aShapeWritesItsOutlinesDrawOperation(outline: Outline, scale: Double) throws {
    let document = Self.document(scale: scale) { Self.framed(outline, Self.red) }

    let operations = try Self.drawOperations(document)
    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(operations == [outline.operation])
    #expect(drawn == [outline.points.map { $0 * Float(scale) }])
  }

  @Test(arguments: [Double.nan, .infinity])
  func aRadiusThatIsNotFiniteIsRefused(radius: Double) {
    let document = Self.document { RemoteRoundedRectangle(cornerRadius: radius).fill(Self.red) }

    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document.encode() }
  }

  @Test func aShapeAloneIsFilledWithThePrimaryStyle() throws {
    let document = Self.document { RemoteCircle() }
    let canvas = Self.document {
      RemoteCanvas { context, size in
        context.fill(.circle(center: size.center, radius: size.width / 2), with: .primary)
      }
    }

    let paint = try Self.paintWords(document)

    #expect(try paint == Self.paintWords(canvas))
  }

  // MARK: Colour

  enum Fill: CaseIterable {
    case literal, adaptive, variable, secondary

    var color: RemoteColor {
      switch self {
      case .literal: .hex(0x336699)
      case .adaptive: .adaptive(light: .hex(0xF5F5F7), dark: .hex(0x1C1C1E))
      case .variable: .variable(RemoteVariable("tint", default: RemoteColorValue.hex(0x00AA44)))
      case .secondary: .secondary
      }
    }
  }

  @Test(arguments: Fill.allCases)
  func aFillWritesThePaintOfACanvasFill(fill: Fill) throws {
    let shape = Self.document {
      RemoteRectangle().fill(fill.color).foregroundStyle(Self.blue)
    }
    let canvas = Self.document {
      Self.boundsFill(fill.color).foregroundStyle(Self.blue)
    }

    let paint = try Self.paintWords(shape)

    #expect(!paint.isEmpty)
    #expect(try paint == Self.paintWords(canvas))
  }

  @Test(arguments: [true, false])
  func aShapeWithNoFillColourTakesTheForegroundStyle(isFillCalled: Bool) throws {
    let document = Self.document {
      if isFillCalled {
        RemoteCircle().fill().foregroundStyle(Self.blue)
      } else {
        RemoteCircle().foregroundStyle(Self.blue)
      }
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.blueValue)

    #expect(drawn.count == 1)
  }

  @Test func aFillColourWinsOverTheForegroundStyle() throws {
    let document = Self.document { RemoteCircle().fill(Self.red).foregroundStyle(Self.blue) }

    let session = try SessionDrawing.open(document)

    #expect(try SessionDrawing.drawn(session, Self.redValue).count == 1)
    #expect(try SessionDrawing.drawn(session, Self.blueValue).isEmpty)
  }

  // MARK: Several drawings

  @Test func twoShapesAndACanvasEachDrawTheirOwnSize() throws {
    let document = Self.document(side: 200) {
      RemoteVStack {
        RemoteCircle().fill(Self.red).frame(width: 24, height: 24)
        RemoteCapsule().fill(Self.blue).frame(width: 40, height: 16)
        Self.boundsFill(.hex(0x00FF00)).frame(width: 30, height: 10)
      }
    }

    let session = try SessionDrawing.open(document)

    #expect(try SessionDrawing.drawn(session, Self.redValue) == [[12, 12, 12]])
    #expect(try SessionDrawing.drawn(session, Self.blueValue) == [[0, 0, 40, 16, 8, 8]])
    #expect(try SessionDrawing.drawn(session, .hex(0x00FF00)) == [[0, 0, 30, 10]])
  }

  enum SizedByVariable: CaseIterable {
    case circle, capsule

    var points: [[Float]] {
      switch self {
      case .circle: [[12, 12, 12], [20, 20, 20]]
      case .capsule: [[0, 0, 24, 24, 12, 12], [0, 0, 40, 40, 20, 20]]
      }
    }

    @RemoteViewBuilder var view: some RemoteView {
      switch self {
      case .circle: RemoteCircle().fill(.hex(0xFF0000))
      case .capsule: RemoteCapsule().fill(.hex(0xFF0000))
      }
    }
  }

  @Test(arguments: SizedByVariable.allCases)
  func aShapesRadiusFollowsASizeTheHostWrites(shape: SizedByVariable) throws {
    let side = RemoteVariable("side", default: 24.0)
    let session = try SessionDrawing.open(
      Self.document {
        shape.view.frame(width: RemoteFloat(side), height: RemoteFloat(side))
      })
    let before = try SessionDrawing.drawn(session, Self.redValue)

    try #require(session.setFloat(40, for: side.name))
    let after = try SessionDrawing.drawn(session, Self.redValue)

    #expect(before == [shape.points[0]])
    #expect(after == [shape.points[1]])
  }

  // MARK: Containers

  enum Place: CaseIterable { case forEach, ifBranch, elseBranch, anyView, customView }

  @Test(arguments: Place.allCases)
  func aShapeDrawsWhereAViewGoes(place: Place) throws {
    let isShown = place == .ifBranch
    let document = Self.document {
      switch place {
      case .forEach: RemoteForEach(0..<1) { _ in Self.framed(.circleWide, Self.red) }
      case .ifBranch, .elseBranch:
        if isShown {
          Self.framed(.circleWide, Self.red)
        } else {
          Self.framed(.circleWide, Self.red)
        }
      case .anyView: AnyRemoteView(Self.framed(.circleWide, Self.red))
      case .customView: Dot()
      }
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [Outline.circleWide.points])
  }

  @Test func aCustomShapeDrawsItsOwnOutline() throws {
    let document = Self.document(scale: 2) {
      Inset().fill(Self.red).frame(width: 60, height: 40)
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [[0, 0, 120, 80, 6, 6]])
  }

  @Test func shapesWithEqualRadiiAreEqual() {
    let shape = RemoteRoundedRectangle(cornerRadius: 8)

    let same = RemoteRoundedRectangle(cornerRadius: 8)
    let other = RemoteRoundedRectangle(cornerRadius: 12)

    #expect(shape == same && shape.hashValue == same.hashValue)
    #expect(shape != other)
    #expect(other.cornerRadius == 12)
  }

  // MARK: Client code

  enum Client: CaseIterable {
    case rectangle, roundedRectangle, roundedCorners, ternary

    @RemoteViewBuilder func background(_ isSmall: Bool) -> some RemoteView {
      let content = RemoteZStack {}.frame(width: 60, height: 40)
      switch self {
      case .rectangle: content.background(.hex(0xFF0000), in: .rectangle)
      case .roundedRectangle:
        content.background(.hex(0xFF0000), in: .roundedRectangle(cornerRadius: 8))
      case .roundedCorners:
        content.background(
          .hex(0xFF0000),
          in: .roundedCorners(topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4))
      case .ternary:
        content.background(
          .hex(0xFF0000),
          in: isSmall
            ? .roundedRectangle(cornerRadius: 4) : .roundedRectangle(cornerRadius: 8))
      }
    }

    @RemoteViewBuilder func clip(_ isSmall: Bool) -> some RemoteView {
      let content = RemoteColor.hex(0xFF0000).frame(width: 60, height: 40)
      switch self {
      case .rectangle: content.clipShape(.rectangle)
      case .roundedRectangle: content.clipShape(.roundedRectangle(cornerRadius: 8))
      case .roundedCorners:
        content.clipShape(
          .roundedCorners(topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4))
      case .ternary:
        content.clipShape(
          isSmall ? .roundedRectangle(cornerRadius: 4) : .roundedRectangle(cornerRadius: 8))
      }
    }
  }

  @Test(arguments: Client.allCases)
  func aLeadingDotBackgroundStillCompilesAndEncodes(client: Client) throws {
    let document = Self.document { client.background(true) }

    let bytes = try document.encode()

    #expect(!bytes.isEmpty)
  }

  @Test(arguments: Client.allCases)
  func aLeadingDotClipStillCompilesAndEncodes(client: Client) throws {
    let document = Self.document { client.clip(false) }

    let bytes = try document.encode()

    #expect(!bytes.isEmpty)
  }

  @Test func aShapeStoredAsAnyRemoteShapeDrawsItsOutline() throws {
    let stored: any RemoteShape = .roundedRectangle(cornerRadius: 8)
    let rect = RemoteRect(x: 0, y: 0, width: 60, height: 40)
    let document = Self.document {
      RemoteCanvas { context, _ in context.fill(stored.outline(in: rect), with: Self.red) }
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [Outline.rounded8.points])
  }

  // MARK: Semantics and cost

  @Test func anAccessibilityLabelOnAShapeIsWritten() throws {
    let document = Self.document { RemoteCircle().accessibilityLabel("Status") }

    let operations = try Self.operations(document)

    #expect(operations.contains { if case .coreSemantics = $0 { true } else { false } })
  }

  private static let circleCount = 50
  private static let bytesPerCircle = 250
  private static let encodingBudget = Duration.milliseconds(20)
  private static let timedEncodings = 5

  @Test func fiftyCirclesStayWithinTheSizeBudget() throws {
    let bytes = try Self.fiftyCircles().encode()

    #expect(bytes.count <= Self.circleCount * Self.bytesPerCircle)
  }

  /// The fastest of several runs, so that a loaded machine does not fail it.
  @Test func fiftyCirclesStayWithinTheTimeBudget() throws {
    let document = Self.fiftyCircles()
    let clock = ContinuousClock()

    let durations = try (0..<Self.timedEncodings).map { _ in
      try clock.measure { _ = try document.encode() }
    }

    #expect(try #require(durations.min()) <= Self.encodingBudget)
  }

  private static func fiftyCircles() -> RemoteDocument {
    document {
      RemoteVStack {
        RemoteForEach(0..<circleCount) { _ in
          RemoteCircle().fill(red).frame(width: 24, height: 24)
        }
      }
    }
  }

  // MARK: Uneven corners

  /// AndroidX's `MODIFIER_ROUNDED_CLIP_RECT` (Operations.java:425).
  private static let roundedClipOpcode: UInt8 = 54

  /// AndroidX reads topStart, topEnd, bottomStart, bottomEnd
  /// (RoundedClipRectModifierOperation.java:107-110, AndroidPaintContext.java:1521-1540).
  @Test(arguments: [true, false])
  func unevenCornersAreWrittenInAndroidXsOrder(isClip: Bool) throws {
    let corners = RemoteUnevenRoundedRectangle.roundedCorners(
      topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4)
    let document = Self.document(scale: 2) {
      if isClip {
        RemoteColor.hex(0xFF0000).frame(width: 60, height: 40).clipShape(corners)
      } else {
        RemoteZStack {}.frame(width: 60, height: 40).background(Self.red, in: corners)
      }
    }
    let radiiInPixels: [Float] = [2, 4, 6, 8]

    let bytes = [UInt8](try document.encode())

    let floats = radiiInPixels.flatMap { radius in
      withUnsafeBytes(of: radius.bitPattern.bigEndian) { Array($0) }
    }
    let expected = [Self.roundedClipOpcode] + floats
    #expect(bytes.indices.contains { bytes[$0...].starts(with: expected) })
  }

  // MARK: Helpers

  private static func document(
    side: Double = documentSide, scale: Double = 1,
    @RemoteViewBuilder _ content: () -> some RemoteView
  ) -> RemoteDocument {
    RemoteDocument(width: side, height: side, displayScale: scale, content: content)
  }

  @RemoteViewBuilder private static func framed(
    _ outline: Outline, _ color: RemoteColor
  ) -> some RemoteView {
    outline.view(color)
      .frame(
        width: RemoteFloat(outline.frame.width), height: RemoteFloat(outline.frame.height))
  }

  private static func boundsFill(_ color: RemoteColor) -> RemoteCanvas {
    RemoteCanvas { context, size in context.fill(.rect(size.bounds), with: color) }
  }

  private static func operations(_ document: RemoteDocument) throws -> [WireOperation] {
    try WireDocument.load(from: document.encode()).operations
  }

  private static func drawOperations(_ document: RemoteDocument) throws -> [Operation] {
    try operations(document).compactMap {
      switch $0 {
      case .drawRect: .rectangle
      case .drawRoundRect: .roundedRectangle
      case .drawCircle: .circle
      default: nil
      }
    }
  }

  private static func paintWords(_ document: RemoteDocument) throws -> [String] {
    try operations(document).compactMap {
      if case .paintData(let paint) = $0 { String(describing: paint.words) } else { nil }
    }
  }

  private struct Dot: RemoteView {
    var body: some RemoteView { RemoteCircle().fill(.hex(0xFF0000)).frame(width: 60, height: 40) }
  }

  private struct Inset: RemoteShape {
    func outline(in rect: RemoteRect) -> RemoteDrawShape { .roundedRect(rect, cornerRadius: 3) }
  }
}
