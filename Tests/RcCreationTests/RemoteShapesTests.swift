@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// The four shapes as views: the drawing each writes, and the client code that takes them.
@Suite struct RemoteShapesTests {
  enum Outline: CaseIterable {
    case rectangle, circleWide, circleTall, capsuleWide, capsuleTall
    case rounded0, rounded8, rounded12, rounded20, roundedNegative, rounded100
    case roundedMinusInfinity, roundedInfinity, roundedBeyondFloat, roundedBeyondFloatOnceScaled

    var frame: (width: Float, height: Float) {
      switch self {
      case .circleTall, .capsuleTall: (RemoteShapesTests.short, RemoteShapesTests.long)
      default: (RemoteShapesTests.long, RemoteShapesTests.short)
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
      case .rectangle: [0, 0, RemoteShapesTests.long, RemoteShapesTests.short]
      case .circleWide:
        [RemoteShapesTests.halfLong, RemoteShapesTests.halfShort, RemoteShapesTests.halfShort]
      case .circleTall:
        [RemoteShapesTests.halfShort, RemoteShapesTests.halfLong, RemoteShapesTests.halfShort]
      // A radius no Float holds is a capsule, as SwiftUI draws it.
      case .capsuleWide, .roundedInfinity, .roundedBeyondFloat, .roundedBeyondFloatOnceScaled:
        [
          0, 0, RemoteShapesTests.long, RemoteShapesTests.short, RemoteShapesTests.halfShort,
          RemoteShapesTests.halfShort,
        ]
      case .capsuleTall:
        [
          0, 0, RemoteShapesTests.short, RemoteShapesTests.long, RemoteShapesTests.halfShort,
          RemoteShapesTests.halfShort,
        ]
      case .rounded0, .roundedNegative, .roundedMinusInfinity:
        [0, 0, RemoteShapesTests.long, RemoteShapesTests.short, 0, 0]
      case .rounded8:
        [
          0, 0, RemoteShapesTests.long, RemoteShapesTests.short, RemoteShapesTests.smallRadius,
          RemoteShapesTests.smallRadius,
        ]
      case .rounded12:
        [
          0, 0, RemoteShapesTests.long, RemoteShapesTests.short, RemoteShapesTests.mediumRadius,
          RemoteShapesTests.mediumRadius,
        ]
      case .rounded20:
        [
          0, 0, RemoteShapesTests.long, RemoteShapesTests.short, RemoteShapesTests.halfShort,
          RemoteShapesTests.halfShort,
        ]
      // Half the short side is the most a corner takes.
      case .rounded100:
        [
          0, 0, RemoteShapesTests.long, RemoteShapesTests.short, RemoteShapesTests.halfShort,
          RemoteShapesTests.halfShort,
        ]
      }
    }

    @RemoteViewBuilder func view(_ color: RemoteColor) -> some RemoteView {
      switch self {
      case .rectangle: RemoteRectangle().fill(color)
      case .circleWide, .circleTall: RemoteCircle().fill(color)
      case .capsuleWide, .capsuleTall: RemoteCapsule().fill(color)
      case .rounded0: RemoteRoundedRectangle(cornerRadius: 0).fill(color)
      case .rounded8:
        RemoteRoundedRectangle(cornerRadius: Double(RemoteShapesTests.smallRadius)).fill(color)
      case .rounded12:
        RemoteRoundedRectangle(cornerRadius: Double(RemoteShapesTests.mediumRadius)).fill(color)
      case .rounded20:
        RemoteRoundedRectangle(cornerRadius: Double(RemoteShapesTests.halfShort)).fill(color)
      case .roundedNegative:
        RemoteRoundedRectangle(cornerRadius: Double(RemoteShapesTests.negativeRadius)).fill(color)
      case .rounded100:
        RemoteRoundedRectangle(cornerRadius: Double(RemoteShapesTests.hugeRadius)).fill(color)
      case .roundedMinusInfinity: RemoteRoundedRectangle(cornerRadius: -.infinity).fill(color)
      case .roundedInfinity: RemoteRoundedRectangle(cornerRadius: .infinity).fill(color)
      case .roundedBeyondFloat:
        RemoteRoundedRectangle(cornerRadius: RemoteShapesTests.radiusBeyondFloat).fill(color)
      case .roundedBeyondFloatOnceScaled:
        RemoteRoundedRectangle(cornerRadius: RemoteShapesTests.radiusBeyondFloatOnceScaled)
          .fill(color)
      }
    }
  }

  enum Operation: Equatable { case rectangle, roundedRectangle, circle }

  private static let long: Float = 60
  private static let short: Float = 40
  private static let halfLong: Float = 30
  private static let halfShort: Float = 20
  /// The radii of the input matrix: under half the short side, under zero and far over it.
  private static let smallRadius: Float = 8
  private static let mediumRadius: Float = 12
  private static let negativeRadius: Float = -5
  private static let smallestRadius: Float = 4
  private static let hugeRadius: Float = 100
  private static let radiusBeyondFloat = 1e300
  private static let radiusOverThePlayersLimit = 1e6
  private static let displayScales: [Double] = [1, 2, 3, 11, 100]
  private static let hugeRadii = [
    Double.infinity, radiusBeyondFloat, radiusBeyondFloatOnceScaled, radiusOverThePlayersLimit,
  ]
  /// A `Float` in points, and over its range in pixels at scale 2.
  private static let radiusBeyondFloatOnceScaled = 2e38
  /// The players refuse a longer coordinate (NativeExecutionLimits.swift:41).
  private static let playersLargestCoordinate: Float = 1_000_000
  /// A circle and a capsule of other sizes, so that no drawing can borrow another's.
  private static let dotSide: Float = 24
  private static let pillWidth: Float = 40
  private static let pillHeight: Float = 16
  private static let barWidth: Float = 30
  private static let barHeight: Float = 10
  private static let roomyDocumentSide = 200.0
  private static let outlineRadius = 3.0
  private static let documentSide = 100.0
  private static let tintValue = RemoteColorValue.hex(0x00AA44)  // lint-ok: any colour
  private static let greenValue = RemoteColorValue.hex(0x00FF00)  // lint-ok: a primary
  private static let green = RemoteColor.hex(0x00FF00)  // lint-ok: a primary
  private static let redValue = RemoteColorValue.hex(0xFF0000)  // lint-ok: a primary
  private static let blueValue = RemoteColorValue.hex(0x0000FF)  // lint-ok: a primary
  private static let red = RemoteColor.hex(0xFF0000)  // lint-ok: a primary
  private static let blue = RemoteColor.hex(0x0000FF)  // lint-ok: a primary

  // MARK: Draw operations

  @Test(arguments: Outline.allCases, [1.0, 2.0, 3.0])
  func aShapeWritesItsOutlinesDrawOperation(outline: Outline, scale: Double) throws {
    let document = Self.document(scale: scale) { Self.framed(outline, Self.red) }

    let operations = try Self.drawOperations(document)
    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(operations == [outline.operation])
    #expect(drawn == [outline.points.map { $0 * Float(scale) }])
  }

  enum RadiusPath: CaseIterable {
    case fill, background, clip, unevenBackground, unevenClip

    @RemoteViewBuilder func view(radius: Double) -> some RemoteView {
      let shape = RemoteRoundedRectangle(cornerRadius: radius)
      let content = RemoteZStack {}
        .frame(
          width: RemoteFloat(RemoteShapesTests.long), height: RemoteFloat(RemoteShapesTests.short))
      switch self {
      case .fill:
        shape.fill(RemoteShapesTests.red)
          .frame(
            width: RemoteFloat(RemoteShapesTests.long), height: RemoteFloat(RemoteShapesTests.short)
          )
      case .background: content.background(RemoteShapesTests.red, in: shape)
      case .clip: content.clipShape(shape)
      case .unevenBackground:
        content.background(RemoteShapesTests.red, in: Self.uneven(radius))
      case .unevenClip: content.clipShape(Self.uneven(radius))
      }
    }

    private static func uneven(_ radius: Double) -> RemoteUnevenRoundedRectangle {
      .roundedCorners(
        topLeading: radius, topTrailing: radius, bottomLeading: radius, bottomTrailing: radius)
    }
  }

  @Test(arguments: RadiusPath.allCases)
  func aRadiusThatIsNotANumberIsRefused(path: RadiusPath) {
    let document = Self.document { path.view(radius: .nan) }

    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document.encode() }
  }

  @Test(arguments: hugeRadii, displayScales)
  func aBackgroundsRadiusBeyondAnyViewStaysWithinThePlayersLimit(
    radius: Double, scale: Double
  ) throws {
    for path in [RadiusPath.background, .unevenBackground] {
      let document = Self.document(scale: scale) { path.view(radius: radius) }

      let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

      let written = try #require(drawn.first?.last)
      #expect(written > Self.long * Float(scale))
      #expect(written <= Self.playersLargestCoordinate)
      #expect(
        drawn == [[0, 0, Self.long * Float(scale), Self.short * Float(scale), written, written]])
    }
  }

  /// A fill's corners are its radius, or half the side where that is shorter, at any size and scale.
  @Test(arguments: [
    (side: 30_000.0, radius: 12_000.0, scale: 0.1), (side: 60, radius: 9999, scale: 101),
    (side: 10, radius: 1000, scale: 1001), (side: 60, radius: 8, scale: 1),
    (side: 60, radius: 31, scale: 1),
  ])
  func aFillsRadiusIsAtMostHalfTheSide(side: Double, radius: Double, scale: Double) throws {
    let document = RemoteDocument(width: side, height: side, displayScale: scale) {
      RemoteRoundedRectangle(cornerRadius: radius).fill(Self.red)
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    let sidePixels = Float(side) * Float(scale)
    let radiusPixels = Float(min(radius, side / 2)) * Float(scale)
    #expect(drawn == [[0, 0, sidePixels, sidePixels, radiusPixels, radiusPixels]])
  }

  @Test(arguments: hugeRadii, displayScales)
  func aClipsRadiusBeyondAnyViewStaysWithinThePlayersLimit(
    radius: Double, scale: Double
  ) throws {
    for path in [RadiusPath.clip, .unevenClip] {
      let document = Self.document(scale: scale) { path.view(radius: radius) }

      let clips = Self.clips(try Self.operations(document))

      let written = try #require(Self.radii(clips).first)
      #expect(written > Self.long * Float(scale))
      #expect(written <= Self.playersLargestCoordinate)
      #expect(clips == [.rounded(Array(repeating: written, count: 4))])
    }
  }

  @Test(arguments: [true, false], displayScales)
  func negativeAndHugeUnevenCornersAreWrittenInTheirPlaces(isClip: Bool, scale: Double) throws {
    let corners = RemoteUnevenRoundedRectangle.roundedCorners(
      topLeading: Self.radiusBeyondFloat, topTrailing: Double(Self.negativeRadius),
      bottomLeading: Self.radiusBeyondFloat, bottomTrailing: -.infinity)
    let document = Self.document(scale: scale) {
      if isClip {
        Self.red.clipShape(corners)
      } else {
        RemoteZStack {}.background(Self.red, in: corners)
      }
    }

    let clips = Self.clips(try Self.operations(document))

    // topStart, topEnd, bottomStart, bottomEnd: the order of the wire.
    let largest = try #require(Self.radii(clips).first)
    #expect(largest > Self.long * Float(scale))
    #expect(largest <= Self.playersLargestCoordinate)
    #expect(clips == [.rounded([largest, 0, largest, 0])])
  }

  /// AndroidX's `Path.addRoundRect` (AndroidPaintContext.java:1551 at 81a15b38f0c7) scales all four
  /// radii by one factor, so their proportions stay: 2 to 1 here, so 26.67 and 13.33 on 60 by 40.
  @Test(arguments: [2 * radiusOverThePlayersLimit, radiusBeyondFloat], displayScales)
  func unevenCornersBeyondTheLimitKeepTheirProportions(radius: Double, scale: Double) throws {
    let corners = RemoteUnevenRoundedRectangle.roundedCorners(
      topLeading: radius, topTrailing: radius / 2, bottomLeading: radius / 2,
      bottomTrailing: radius / 2)
    let document = Self.document(scale: scale) { Self.red.clipShape(corners) }

    let clips = Self.clips(try Self.operations(document))
    try SessionDrawing.open(document)

    let largest = try #require(Self.radii(clips).first)
    #expect(largest > Self.long * Float(scale))
    #expect(largest <= Self.playersLargestCoordinate)
    #expect(clips == [.rounded([largest, largest / 2, largest / 2, largest / 2])])
  }

  /// A radius the players take is written as it is, however long: 12 000 points.
  @Test(arguments: [0.1, 1.0])
  func aLongRadiusWithinTheLimitIsWrittenAsItIs(scale: Double) throws {
    let radius = 12_000.0
    let document = Self.document(scale: scale) {
      Self.red.clipShape(
        RemoteUnevenRoundedRectangle.roundedCorners(
          topLeading: radius, topTrailing: 0, bottomLeading: 0, bottomTrailing: 0))
    }

    let clips = Self.clips(try Self.operations(document))

    #expect(clips == [.rounded([Float(radius) * Float(scale), 0, 0, 0])])
  }

  @Test(arguments: [true, false], displayScales)
  func oneInfiniteCornerEncodesAndOpens(isClip: Bool, scale: Double) throws {
    let corners = RemoteUnevenRoundedRectangle.roundedCorners(
      topLeading: .infinity, topTrailing: 8, bottomLeading: 8, bottomTrailing: 8)
    let document = Self.document(scale: scale) { Self.cornered(corners, isClip: isClip) }

    let clips = Self.clips(try Self.operations(document))
    try SessionDrawing.open(document)

    let radii = Self.radii(clips)
    let largest = try #require(radii.first)
    #expect(largest > Self.long * Float(scale))
    #expect(largest <= Self.playersLargestCoordinate)
    // Next to an infinite radius the others are nothing, as one common factor makes them.
    #expect(radii.dropFirst().allSatisfy { $0 >= 0 && $0 < 1 })
  }

  @Test(arguments: [true, false], [Double.infinity, radiusOverThePlayersLimit])
  func aCornerThatIsNotANumberBesideAHugeOneIsRefused(isClip: Bool, huge: Double) {
    for corners in [
      RemoteUnevenRoundedRectangle(topLeadingRadius: .nan, topTrailingRadius: huge),
      RemoteUnevenRoundedRectangle(topLeadingRadius: huge, topTrailingRadius: .nan),
    ] {
      let document = Self.document { Self.cornered(corners, isClip: isClip) }

      #expect(throws: RemoteEncodingError.nonFiniteValue) { try document.encode() }
    }
  }

  @RemoteViewBuilder private static func cornered(
    _ corners: RemoteUnevenRoundedRectangle, isClip: Bool
  ) -> some RemoteView {
    if isClip {
      red.clipShape(corners)
    } else {
      RemoteZStack {}.background(red, in: corners)
    }
  }

  private static func radii(_ clips: [Clip]) -> [Float] {
    clips.flatMap { clip -> [Float] in
      guard case .rounded(let radii) = clip else { return [] }

      return radii
    }
  }

  @Test(arguments: [Double(negativeRadius), -.infinity], [1.0, 3.0])
  func aBackgroundsNegativeRadiusIsWrittenAsZero(radius: Double, scale: Double) throws {
    let document = Self.document(scale: scale) { RadiusPath.background.view(radius: radius) }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [[0, 0, Self.long * Float(scale), Self.short * Float(scale), 0, 0]])
  }

  @Test(arguments: [Double(negativeRadius), -.infinity], [1.0, 3.0])
  func aClipsNegativeRadiusIsWrittenAsZero(radius: Double, scale: Double) throws {
    let document = Self.document(scale: scale) { RadiusPath.clip.view(radius: radius) }

    let operations = try Self.operations(document)

    #expect(Self.clips(operations) == [.rounded([0, 0, 0, 0])])
  }

  @Test func aShapeAloneIsFilledWithThePrimaryStyle() throws {
    let document = Self.document { RemoteCircle() }
    let canvas = Self.document {
      RemoteCanvas { context, size in
        context.fill(.circle(center: size.center, radius: size.width / 2), with: .primary)
      }
    }

    let paint = try Self.paintWords(document)
    let colors = try Self.declaredColors(document)

    #expect(try paint == Self.paintWords(canvas))
    #expect(!colors.isEmpty)
    #expect(try colors == Self.declaredColors(canvas))
  }

  // MARK: Colour

  enum Fill: CaseIterable {
    case literal, adaptive, variable, secondary

    var color: RemoteColor {
      switch self {
      case .literal: .hex(0x336699)  // lint-ok: any colour
      case .adaptive: .adaptive(light: .hex(0xF5F5F7), dark: .hex(0x1C1C1E))  // lint-ok: any colour
      case .variable: .variable(RemoteVariable("tint", default: RemoteShapesTests.tintValue))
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
    let colors = try Self.declaredColors(shape)

    #expect(!paint.isEmpty)
    #expect(try paint == Self.paintWords(canvas))
    #expect(try colors == Self.declaredColors(canvas))
    #expect(colors.isEmpty == (fill == .literal || fill == .secondary))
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
    let dot = RemoteFloat(Self.dotSide)
    let document = Self.document(side: Self.roomyDocumentSide) {
      RemoteVStack {
        RemoteCircle().fill(Self.red).frame(width: dot, height: dot)
        RemoteCapsule().fill(Self.blue)
          .frame(width: RemoteFloat(Self.pillWidth), height: RemoteFloat(Self.pillHeight))
        Self.boundsFill(Self.green)
          .frame(width: RemoteFloat(Self.barWidth), height: RemoteFloat(Self.barHeight))
      }
    }
    let dotRadius = Self.dotSide / 2
    let pillRadius = Self.pillHeight / 2

    let session = try SessionDrawing.open(document)

    #expect(
      try SessionDrawing.drawn(session, Self.redValue) == [[dotRadius, dotRadius, dotRadius]])
    #expect(
      try SessionDrawing.drawn(session, Self.blueValue)
        == [[0, 0, Self.pillWidth, Self.pillHeight, pillRadius, pillRadius]])
    #expect(
      try SessionDrawing.drawn(session, Self.greenValue)
        == [[0, 0, Self.barWidth, Self.barHeight]])
  }

  enum SizedByVariable: CaseIterable {
    case circle, capsule

    func points(side: Float) -> [Float] {
      let half = side / 2
      return switch self {
      case .circle: [half, half, half]
      case .capsule: [0, 0, side, side, half, half]
      }
    }

    @RemoteViewBuilder var view: some RemoteView {
      switch self {
      case .circle: RemoteCircle().fill(RemoteShapesTests.red)
      case .capsule: RemoteCapsule().fill(RemoteShapesTests.red)
      }
    }
  }

  @Test(arguments: SizedByVariable.allCases)
  func aShapesRadiusFollowsASizeTheHostWrites(shape: SizedByVariable) throws {
    let side = RemoteVariable("side", default: Double(Self.dotSide))
    let session = try SessionDrawing.open(
      Self.document {
        shape.view.frame(width: RemoteFloat(side), height: RemoteFloat(side))
      })
    let before = try SessionDrawing.drawn(session, Self.redValue)

    try #require(session.setFloat(Self.short, for: side.name))
    let after = try SessionDrawing.drawn(session, Self.redValue)

    #expect(before == [shape.points(side: Self.dotSide)])
    #expect(after == [shape.points(side: Self.short)])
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
      FixedCornerOutline().fill(Self.red)
        .frame(width: RemoteFloat(Self.long), height: RemoteFloat(Self.short))
    }
    let radius = Float(Self.outlineRadius) * 2

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [[0, 0, Self.long * 2, Self.short * 2, radius, radius]])
  }

  @Test func shapesWithEqualRadiiAreEqual() {
    let shape = RemoteRoundedRectangle(cornerRadius: Double(Self.smallRadius))

    let same = RemoteRoundedRectangle(cornerRadius: Double(Self.smallRadius))
    let other = RemoteRoundedRectangle(cornerRadius: Double(Self.mediumRadius))

    #expect(shape == same && shape.hashValue == same.hashValue)
    #expect(shape != other)
    #expect(other.cornerRadius == Double(Self.mediumRadius))
  }

  // MARK: Client code

  enum Client: CaseIterable {
    case rectangle, roundedRectangle, roundedCorners, ternary

    /// The one radius of all four corners, in points, if the case has one.
    func evenRadius(_ isSmall: Bool) -> Float? {
      switch self {
      case .rectangle, .roundedCorners: nil
      case .roundedRectangle: RemoteShapesTests.smallRadius
      case .ternary: isSmall ? RemoteShapesTests.smallestRadius : RemoteShapesTests.smallRadius
      }
    }

    @RemoteViewBuilder func background(_ isSmall: Bool) -> some RemoteView {
      let content = RemoteZStack {}.frame(width: 60, height: 40)  // lint-ok: any size
      switch self {
      case .rectangle: content.background(RemoteShapesTests.red, in: .rectangle)
      case .roundedRectangle:
        content.background(RemoteShapesTests.red, in: .roundedRectangle(cornerRadius: 8))
      case .roundedCorners:
        content.background(
          RemoteShapesTests.red,
          in: .roundedCorners(topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4))
      case .ternary:
        content.background(
          RemoteShapesTests.red,
          in: isSmall
            ? .roundedRectangle(cornerRadius: 4) : .roundedRectangle(cornerRadius: 8))
      }
    }

    @RemoteViewBuilder func clip(_ isSmall: Bool) -> some RemoteView {
      let content = RemoteShapesTests.red.frame(width: 60, height: 40)  // lint-ok: any size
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

  @Test(arguments: Client.allCases, [true, false])
  func aLeadingDotBackgroundWritesItsShape(client: Client, isSmall: Bool) throws {
    let document = Self.document { client.background(isSmall) }
    let radius = client.evenRadius(isSmall)

    let operations = try Self.operations(document)
    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    // An even radius draws behind the content; the others are the wire's plain background.
    #expect(Self.clips(operations) == (client == .roundedCorners ? [Self.unevenClip] : []))
    #expect(Self.plainBackgroundCount(operations) == (radius == nil ? 1 : 0))
    #expect(drawn == (radius.map { [[0, 0, Self.long, Self.short, $0, $0]] } ?? []))
  }

  @Test(arguments: Client.allCases, [true, false])
  func aLeadingDotClipWritesItsShape(client: Client, isSmall: Bool) throws {
    let document = Self.document { client.clip(isSmall) }
    let expected: Clip =
      switch client {
      case .rectangle: .rectangle
      case .roundedCorners: Self.unevenClip
      case .roundedRectangle, .ternary:
        .rounded(Array(repeating: client.evenRadius(isSmall) ?? 0, count: 4))
      }

    let operations = try Self.operations(document)

    #expect(Self.clips(operations) == [expected])
  }

  @Test func aShapeStoredAsAnyRemoteShapeDrawsItsOutline() throws {
    let stored: any RemoteShape = .roundedRectangle(cornerRadius: Double(Self.smallRadius))
    let rect = RemoteRect(x: 0, y: 0, width: 60, height: 40)  // lint-ok: the matrix's frame
    let document = Self.document {
      RemoteCanvas { context, _ in context.fill(stored.outline(in: rect), with: Self.red) }
    }

    let drawn = try SessionDrawing.drawn(SessionDrawing.open(document), Self.redValue)

    #expect(drawn == [Outline.rounded8.points])
  }

  enum Clip: Equatable {
    case rectangle
    case rounded([Float])
  }

  private static let unevenClip = Clip.rounded([1, 2, 3, 4])

  private static func clips(_ operations: [WireOperation]) -> [Clip] {
    operations.compactMap {
      switch $0 {
      case .clipRectModifierOperation: .rectangle
      case .roundedClipRectModifierOperation(let clip):
        .rounded([clip.topStart, clip.topEnd, clip.bottomStart, clip.bottomEnd])
      default: nil
      }
    }
  }

  private static func plainBackgroundCount(_ operations: [WireOperation]) -> Int {
    operations.filter { if case .backgroundModifierOperation = $0 { true } else { false } }.count
  }

  // MARK: Moving from the enum

  @Test(arguments: [true, false])
  func theMigrationNotesFormsCompileAndClip(isRound: Bool) throws {
    let stored = RemoteRoundedRectangle(cornerRadius: 8)
    @RemoteViewBuilder func chosen() -> some RemoteView {
      if isRound {
        Self.red.clipShape(.roundedRectangle(cornerRadius: 8))
      } else {
        Self.red.clipShape(.rectangle)
      }
    }
    func card(_ corners: RemoteUnevenRoundedRectangle) -> some RemoteView {
      Self.red.clipShape(corners)
    }
    let document = Self.document {
      RemoteVStack {
        Self.red.clipShape(stored)
        chosen()
        card(.roundedCorners(topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4))
      }
    }
    let chosenClip: Clip = isRound ? .rounded([8, 8, 8, 8]) : .rectangle

    let operations = try Self.operations(document)

    #expect(
      Self.clips(operations) == [
        .rounded([8, 8, 8, 8]), chosenClip, Self.unevenClip,
      ])
  }

  // MARK: Semantics and cost

  @Test func anAccessibilityLabelOnAShapeIsWritten() throws {
    let document = Self.document { RemoteCircle().accessibilityLabel("Status") }

    let operations = try Self.operations(document)

    #expect(operations.contains { if case .coreSemantics = $0 { true } else { false } })
  }

  private static let circleCount = 50
  private static let bytesPerCircle = 250

  @Test func fiftyCirclesStayWithinTheSizeBudget() throws {
    let bytes = try Self.fiftyCircles().encode()

    #expect(bytes.count <= Self.circleCount * Self.bytesPerCircle)
  }

  private static func fiftyCircles() -> RemoteDocument {
    document {
      RemoteVStack {
        RemoteForEach(0..<circleCount) { _ in
          RemoteCircle().fill(red)
            .frame(width: RemoteFloat(dotSide), height: RemoteFloat(dotSide))
        }
      }
    }
  }

  // MARK: Uneven corners

  /// AndroidX's `MODIFIER_ROUNDED_CLIP_RECT` (Operations.java:427, at 81a15b38f0c7).
  private static let roundedClipOpcode: UInt8 = 54

  /// AndroidX reads topStart, topEnd, bottomStart, bottomEnd
  /// (RoundedClipRectModifierOperation.java:107-110, AndroidPaintContext.java:1530-1552,
  /// at 81a15b38f0c7).
  @Test(arguments: [true, false])
  func unevenCornersAreWrittenInAndroidXsOrder(isClip: Bool) throws {
    let corners = RemoteUnevenRoundedRectangle.roundedCorners(
      topLeading: 1, topTrailing: 2, bottomLeading: 3, bottomTrailing: 4)
    let document = Self.document(scale: 2) {
      if isClip {
        Self.red.frame(width: RemoteFloat(Self.long), height: RemoteFloat(Self.short))
          .clipShape(corners)
      } else {
        RemoteZStack {}.frame(width: RemoteFloat(Self.long), height: RemoteFloat(Self.short))
          .background(Self.red, in: corners)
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

  /// What each colour id of a paint stands for, without the id.
  private static func declaredColors(_ document: RemoteDocument) throws -> [String] {
    try operations(document).compactMap {
      switch $0 {
      case .colorTheme(let theme): "theme \(theme.lightModeFallback) \(theme.darkModeFallback)"
      case .colorConstant(let constant): "constant \(constant.color)"
      case .namedVariable(let variable): "named \(variable.name) \(variable.varType)"
      default: nil
      }
    }
  }

  private struct Dot: RemoteView {
    var body: some RemoteView {
      RemoteCircle().fill(RemoteShapesTests.red).frame(width: 60, height: 40)
    }  // lint-ok: the table's
  }

  private struct FixedCornerOutline: RemoteShape {
    func outline(in rect: RemoteRect) -> RemoteDrawShape {
      .roundedRect(rect, cornerRadius: RemoteShapesTests.outlineRadius)
    }
  }
}
