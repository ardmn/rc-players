import Foundation
import Testing

@testable import RcNativePlayerCore

/// `DrawTextOnCircle`'s geometry, against the Kotlin player's `arcForCircleText` and its glyph
/// walker (`RcComposePlayer.kt`), which mirror AndroidX `AndroidPaintContext.drawTextOnCircle`.
/// The circle, the string and the spec's placements are in `TextOnCircleTestCircle`.
@Suite struct NativeSwiftTextOnCircleTests {
  private typealias TestCircle = TextOnCircleTestCircle
  private typealias Alignment = NativeSwiftTextOnCircleAlignment
  private typealias Placement = NativeSwiftTextOnCirclePlacement

  /// One alignment and placement, and the angle of each glyph's centre on the circle.
  struct PlacementCase: Sendable, CustomTestStringConvertible {
    let alignment: Int
    let placement: Int
    let centerDegrees: [Float]
    var testDescription: String { "alignment \(alignment), placement \(placement)" }
  }

  /// Derived by hand from `arcForCircleText` and the glyph walk. The arc starts at `startAngle`
  /// (-60°), moved back along the direction of travel by 0, half (30°) or all (60°) of the
  /// sweep for START, CENTER and END. A glyph's centre is the arc start plus the glyphs before it
  /// plus half its own `glyphDegrees`, clockwise (+) OUTSIDE and counter-clockwise (-) INSIDE.
  /// For OUTSIDE START: -60 + 10 = -50, -60 + 20 + 15 = -25, -60 + 50 + 5 = -5.
  static let placementCases: [PlacementCase] = [
    PlacementCase(
      alignment: Alignment.start, placement: Placement.outside, centerDegrees: [-50, -25, -5]),
    PlacementCase(
      alignment: Alignment.center, placement: Placement.outside, centerDegrees: [-80, -55, -35]),
    PlacementCase(
      alignment: Alignment.end, placement: Placement.outside, centerDegrees: [-110, -85, -65]),
    PlacementCase(
      alignment: Alignment.start, placement: Placement.inside, centerDegrees: [-70, -95, -115]),
    PlacementCase(
      alignment: Alignment.center, placement: Placement.inside, centerDegrees: [-40, -65, -85]),
    PlacementCase(
      alignment: Alignment.end, placement: Placement.inside, centerDegrees: [-10, -35, -55]),
  ]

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

  /// Each glyph sits on the circle at its centre angle, turned to the tangent along the direction
  /// of travel.
  @Test(arguments: placementCases)
  func eachGlyphSitsAtItsCentreAngleTurnedToTheTangent(placementCase: PlacementCase) throws {
    let circle = try #require(
      TestCircle.circle(alignment: placementCase.alignment, placement: placementCase.placement))
    let expected = placementCase.centerDegrees.map {
      TestCircle.glyph(atDegrees: $0, placement: placementCase.placement)
    }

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

  /// A trailing zero-advance glyph (a combining mark) sits at the end of the arc and is drawn at
  /// every radius: the arc is the advances' sum itself, so rounding cannot leave it short.
  @Test(arguments: Array(stride(from: Float(40), through: 120, by: 0.25)))
  func aTrailingZeroAdvanceMarkIsNeverDropped(radius: Float) throws {
    let advancesEndingInAMark: [Float] = [11.3, 9.7, 0]
    let circle = try #require(TestCircle.circle(radius: radius))

    #expect(circle.glyphs(advances: advancesEndingInAMark).count == advancesEndingInAMark.count)
  }

  /// A circle too small to give finite angles places nothing rather than NaN positions, even for
  /// a leading negative-advance glyph whose centre falls before the arc's start.
  @Test func aCircleTooSmallForFiniteAnglesPlacesNothing() throws {
    let circle = try #require(TestCircle.circle(radius: .leastNonzeroMagnitude))

    #expect(circle.glyphs(advances: [-1, 10]).isEmpty)
  }

  /// A string longer than the circle fills one full turn and drops the glyphs whose centre falls
  /// past it, as the path walker drops glyphs that run off its path. This is the one case that
  /// does not match the Kotlin player: Compose builds a sweep over 360° as an arc short of a full
  /// turn (3.40 of 6.28 here, placing 2 glyphs), where Android's `Path.addArc` can draw the oval.
  @Test func glyphsPastAFullTurnAreDropped() throws {
    // Circumference 2π ≈ 6.28: centres at 1, 3, 5 fit; 7 and 9 do not.
    let circle = try #require(TestCircle.circle(radius: 1))

    #expect(circle.glyphs(advances: [2, 2, 2, 2, 2]).count == 3)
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
