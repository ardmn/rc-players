import Foundation

@testable import RcNativePlayerCore

/// The circle and string `NativeSwiftTextOnCircleTests` lay out, and the expected placements
/// derived from them by hand, from the Kotlin player's `arcForCircleText` and glyph walk.
enum TextOnCircleTestCircle {
  typealias Alignment = NativeSwiftTextOnCircleAlignment
  typealias Placement = NativeSwiftTextOnCirclePlacement
  private typealias ValueIndex = NativeSwiftTextOnCircle.ValueIndex

  /// The circle: effective radius 80 round (120, 110), the string pinned at -60°.
  static let centerX: Float = 120
  static let centerY: Float = 110
  static let warp: Float = 10
  static let effectiveRadius: Float = 80
  static let startAngle: Float = -60
  static let degreesPerRadian: Float = 180 / .pi
  /// Glyph positions and rotations go through cos/sin of values near 100, so they agree to this.
  static let glyphTolerance: Float = 1e-3
  /// An arc is one division and a subtraction in degrees, so it agrees more tightly.
  static let arcTolerance: Float = 1e-4

  /// The arc each of three glyphs covers on that circle, in degrees: uneven, so a walk that
  /// spaced glyphs evenly or measured from the wrong edge lands elsewhere.
  static let glyphDegrees: [Float] = [20, 30, 10]
  /// Each glyph's advance: its arc's length, `degrees / degreesPerRadian * radius`.
  static let advances = glyphDegrees.map { $0 / degreesPerRadian * effectiveRadius }
  static let textWidth = advances.reduce(0, +)
  /// The sweep `textWidth` makes at `effectiveRadius`: 60°.
  static let sweepDegrees = glyphDegrees.reduce(0, +)

  /// A command's values in `ValueIndex` order; the radius is the operation's own, before warp.
  static func values(
    centerX: Float = centerX, centerY: Float = centerY, radius: Float = effectiveRadius - warp,
    startAngle: Float = startAngle, warp: Float = warp,
    alignment: Float = Float(Alignment.start), placement: Float = Float(Placement.outside)
  ) -> [Float] {
    var values = [Float](repeating: 0, count: ValueIndex.count)
    values[ValueIndex.centerX] = centerX
    values[ValueIndex.centerY] = centerY
    values[ValueIndex.radius] = radius
    values[ValueIndex.startAngle] = startAngle
    values[ValueIndex.warpRadiusOffset] = warp
    values[ValueIndex.alignment] = alignment
    values[ValueIndex.placement] = placement
    return values
  }

  /// The values with the alignment and placement bytes cut off, as no wire command has them.
  static let geometryOnlyValues = Array(values().prefix(ValueIndex.geometryCount))

  /// The test circle with `alignment` and `placement`.
  static func circle(
    alignment: Int = Alignment.start, placement: Int = Placement.outside
  ) -> NativeSwiftTextOnCircle? {
    NativeSwiftTextOnCircle(
      values: values(alignment: Float(alignment), placement: Float(placement)))
  }

  /// A circle round the test centre of exactly `radius`, with no warp.
  static func circle(radius: Float) -> NativeSwiftTextOnCircle? {
    NativeSwiftTextOnCircle(values: values(radius: radius, warp: 0))
  }

  /// The glyph the spec places with its centre at `degrees` on the test circle: on the circle,
  /// turned a quarter turn on from the radius along the direction of travel (+90° OUTSIDE, -90°
  /// INSIDE).
  static func glyph(atDegrees degrees: Float, placement: Int) -> NativeSwiftCircleGlyph {
    let radians = degrees / degreesPerRadian
    let quarterTurn: Float = placement == Placement.inside ? -90 : 90
    return NativeSwiftCircleGlyph(
      x: centerX + effectiveRadius * cos(radians), y: centerY + effectiveRadius * sin(radians),
      rotationRadians: (degrees + quarterTurn) / degreesPerRadian)
  }

  /// The arc the spec lays the test string along: `startDegrees` and the 60° sweep, negative for
  /// INSIDE.
  static func arc(startDegrees: Float, placement: Int) -> (startDegrees: Float, sweepDegrees: Float)
  {
    (startDegrees, placement == Placement.inside ? -sweepDegrees : sweepDegrees)
  }

  /// Whether `actual` and `expected` place the same glyphs within `glyphTolerance`, rotations compared
  /// in degrees.
  static func isClose(_ actual: [NativeSwiftCircleGlyph], _ expected: [NativeSwiftCircleGlyph])
    -> Bool
  {
    actual.count == expected.count
      && zip(actual, expected).allSatisfy { actual, expected in
        abs(actual.x - expected.x) < glyphTolerance && abs(actual.y - expected.y) < glyphTolerance
          && abs((actual.rotationRadians - expected.rotationRadians) * degreesPerRadian)
            < glyphTolerance
      }
  }

  /// Whether two arcs agree within `arcTolerance` degrees.
  static func isClose(
    _ actual: (startDegrees: Float, sweepDegrees: Float),
    _ expected: (startDegrees: Float, sweepDegrees: Float)
  ) -> Bool {
    abs(actual.startDegrees - expected.startDegrees) < arcTolerance
      && abs(actual.sweepDegrees - expected.sweepDegrees) < arcTolerance
  }

  /// The `const val name: Int` of the Kotlin player's `RcDrawTextOnCircle`, read from its source.
  static func kotlinConstant(_ name: String) throws -> Int? {
    let model = try RepositorySource.text(
      "rc-player/protocol/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/protocol/RcModel.kt")
    // Other classes reuse the names (`RcLayoutText.ALIGN_START`), so only this class is read.
    guard let owner = model.range(of: "data class RcDrawTextOnCircle(") else { return nil }
    return try RepositorySource.integer(
      in: String(model[owner.upperBound...]), matching: "const val \(name): Int = (\\d+)")
  }
}
