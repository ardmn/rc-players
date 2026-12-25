import Foundation
import Testing

@testable import RcNativePlayerCore

/// `DrawTextOnCircle`'s geometry, against the Kotlin player's `arcForCircleText` and its glyph
/// walker (`RcDocumentDrawing.kt`), which mirror AndroidX `AndroidPaintContext.drawTextOnCircle`.
/// The circle, the string and the spec's placements are in `TextOnCircleTestCircle`.
@Suite struct NativeSwiftTextOnCircleTests {
  private typealias TestCircle = TextOnCircleTestCircle
  private typealias Alignment = NativeSwiftTextOnCircleAlignment
  private typealias Placement = NativeSwiftTextOnCirclePlacement

  /// One alignment and placement, and where the spec starts the arc: `startAngle` moved back
  /// along the direction of travel by 0, half or all of the 60° sweep.
  struct ArcCase: Sendable, CustomTestStringConvertible {
    let alignment: Int
    let placement: Int
    let startDegrees: Float
    var testDescription: String { "alignment \(alignment), placement \(placement)" }
  }

  static let arcCases: [ArcCase] = [
    ArcCase(alignment: Alignment.start, placement: Placement.outside, startDegrees: -60),
    ArcCase(alignment: Alignment.center, placement: Placement.outside, startDegrees: -90),
    ArcCase(alignment: Alignment.end, placement: Placement.outside, startDegrees: -120),
    ArcCase(alignment: Alignment.start, placement: Placement.inside, startDegrees: -60),
    ArcCase(alignment: Alignment.center, placement: Placement.inside, startDegrees: -30),
    ArcCase(alignment: Alignment.end, placement: Placement.inside, startDegrees: 0),
  ]

  /// The spec's centre angle of each glyph: the arc start plus the glyphs before it plus half its
  /// own arc, clockwise OUTSIDE and counter-clockwise INSIDE.
  static func glyphCenterDegrees(arcStartDegrees: Float, placement: Int) -> [Float] {
    let direction: Float = placement == Placement.inside ? -1 : 1
    let degreesBeforeEachGlyph = TestCircle.glyphDegrees.indices.map {
      TestCircle.glyphDegrees.prefix($0).reduce(0, +)
    }
    return zip(degreesBeforeEachGlyph, TestCircle.glyphDegrees).map { before, glyph in
      arcStartDegrees + direction * (before + glyph / 2)
    }
  }

  /// Each glyph sits on the circle at its centre angle, turned to the tangent along the direction
  /// of travel.
  @Test(arguments: arcCases)
  func eachGlyphSitsAtItsCentreAngleTurnedToTheTangent(arcCase: ArcCase) throws {
    let circle = try #require(
      TestCircle.circle(alignment: arcCase.alignment, placement: arcCase.placement))
    let expected = Self.glyphCenterDegrees(
      arcStartDegrees: arcCase.startDegrees, placement: arcCase.placement
    ).map { TestCircle.glyph(atDegrees: $0, placement: arcCase.placement) }

    let glyphs = circle.glyphs(advances: TestCircle.advances)

    #expect(TestCircle.isClose(glyphs, expected), "\(glyphs)")
  }

  /// The circle's radius is the operation's radius plus its warp offset.
  @Test func theRadiusIncludesTheWarpOffset() throws {
    #expect(try #require(TestCircle.circle()).radius == TestCircle.effectiveRadius)
  }

  /// The arc is exactly as long as the string at the warped radius, and `startAngle` pins the end
  /// of the string `alignment` names; INSIDE sweeps the other way.
  @Test(arguments: arcCases)
  func theArcIsAsLongAsTheTextAndPinnedByTheAlignment(arcCase: ArcCase) throws {
    let circle = try #require(
      TestCircle.circle(alignment: arcCase.alignment, placement: arcCase.placement))

    let arc = circle.arc(textWidth: TestCircle.textWidth)

    #expect(
      TestCircle.isClose(
        arc, TestCircle.arc(startDegrees: arcCase.startDegrees, placement: arcCase.placement)),
      "\(arc)")
  }

  /// An alignment or placement outside the wire's values (another byte, or not a whole number)
  /// falls back to START and OUTSIDE, as AndroidX's `fromInt` and the Kotlin player's lenient
  /// path do; this player has no strict mode that refuses them.
  @Test(arguments: [(7, 9), (.nan, .nan), (.infinity, -.infinity), (1.5, 0.5)] as [(Float, Float)])
  func unknownAlignmentAndPlacementFallBackToStartAndOutside(alignment: Float, placement: Float)
    throws
  {
    let startOutsideCircle = try #require(TestCircle.circle())
    let unknownAlignmentAndPlacementValues = TestCircle.values(
      alignment: alignment, placement: placement)
    let unknownAlignmentAndPlacementCircle = try #require(
      NativeSwiftTextOnCircle(values: unknownAlignmentAndPlacementValues))

    #expect(
      unknownAlignmentAndPlacementCircle.arc(textWidth: TestCircle.textWidth)
        == startOutsideCircle.arc(textWidth: TestCircle.textWidth))
  }

  /// A command's values that describe a circle that cannot be drawn, and why.
  struct CircleValuesThatCannotBeDrawn: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let values: [Float]
  }

  /// A radius plus warp that is not positive and finite, a non-finite centre or angle, or values
  /// without the alignment and placement bytes.
  static let circleValuesThatCannotBeDrawn: [CircleValuesThatCannotBeDrawn] = [
    .init(testDescription: "zero radius", values: TestCircle.values(radius: 0, warp: 0)),
    .init(
      testDescription: "warp cancels the radius",
      values: TestCircle.values(radius: 10, warp: -10)),
    .init(testDescription: "negative radius", values: TestCircle.values(radius: -5, warp: 0)),
    .init(testDescription: "NaN centre x", values: TestCircle.values(centerX: .nan)),
    .init(testDescription: "infinite centre y", values: TestCircle.values(centerY: .infinity)),
    .init(testDescription: "NaN start angle", values: TestCircle.values(startAngle: .nan)),
    .init(testDescription: "NaN radius", values: TestCircle.values(radius: .nan)),
    .init(testDescription: "infinite radius", values: TestCircle.values(radius: .infinity)),
    .init(
      testDescription: "no alignment and placement bytes",
      values: TestCircle.geometryOnlyValues),
  ]

  /// Values that describe a circle that cannot be drawn make no circle: the operation draws
  /// nothing, as AndroidX's and the Kotlin player's do.
  @Test(arguments: circleValuesThatCannotBeDrawn)
  func aCircleThatCannotBeDrawnMakesNoCircle(circleValues: CircleValuesThatCannotBeDrawn) {
    #expect(NativeSwiftTextOnCircle(values: circleValues.values) == nil)
  }

  /// Every quarter point from half to one and a half times the test radius.
  static let radiiInQuarterPointSteps = Array(
    stride(
      from: TestCircle.effectiveRadius / 2, through: TestCircle.effectiveRadius * 3 / 2,
      by: 0.25))

  /// A trailing zero-advance glyph (a combining mark) sits at the end of the arc and is drawn at
  /// every radius: the arc is the advances' sum itself, so rounding cannot leave it short.
  @Test(arguments: radiiInQuarterPointSteps)
  func aTrailingZeroAdvanceMarkIsNeverDropped(radius: Float) throws {
    // Fractional advances, as shaping gives them, so the sum rounds differently at each radius.
    let advancesEndingInAMark: [Float] = [11.3, 9.7, 0]
    let circle = try #require(TestCircle.circle(radius: radius))

    #expect(circle.glyphs(advances: advancesEndingInAMark).count == advancesEndingInAMark.count)
  }

  /// A circle too small to give finite angles places nothing rather than NaN positions, even for
  /// a leading negative-advance glyph whose centre falls before the arc's start.
  @Test func aCircleTooSmallForFiniteAnglesPlacesNothing() throws {
    let circle = try #require(TestCircle.circle(radius: .leastNonzeroMagnitude))

    #expect(circle.glyphs(advances: [-1, 2]).isEmpty)
  }

  /// A string longer than the circle fills one full turn and drops glyphs past it, as Android's
  /// path walker does. The Kotlin player differs: Compose cuts a sweep over 360° short of a turn.
  @Test func glyphsPastAFullTurnAreDropped() throws {
    // Radius 1, so the circumference is 2π ≈ 6.28: two-point glyphs centred at 1, 3, 5 fit.
    let circle = try #require(TestCircle.circle(radius: 1))
    let glyphsThatFit = 3

    #expect(
      circle.glyphs(advances: Array(repeating: 2, count: glyphsThatFit + 2)).count == glyphsThatFit)
  }

  /// An empty or zero-width string places nothing.
  @Test(arguments: [[], [0, 0]] as [[Float]])
  func aStringWithNoWidthPlacesNothing(advances: [Float]) throws {
    #expect(try #require(TestCircle.circle(radius: 1)).glyphs(advances: advances).isEmpty)
  }

  /// The alignment and placement bytes are the Kotlin player's `RcDrawTextOnCircle` constants
  /// (which name AndroidX's `Alignment` and `Placement` ordinals); this fails when either side
  /// changes one. `TextOnCircleWireConstantsTests` holds them to the Swift writer.
  @Test(arguments: [
    ("ALIGN_START", Alignment.start), ("ALIGN_CENTER", Alignment.center),
    ("ALIGN_END", Alignment.end), ("PLACEMENT_OUTSIDE", Placement.outside),
    ("PLACEMENT_INSIDE", Placement.inside),
  ])
  func alignmentAndPlacementMatchTheKotlinPlayer(kotlinName: String, swiftValue: Int) throws {
    #expect(try TestCircle.kotlinConstant(kotlinName) == swiftValue)
  }
}
