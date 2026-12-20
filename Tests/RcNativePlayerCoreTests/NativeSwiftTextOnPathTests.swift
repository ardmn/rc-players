import Foundation
import Testing

@testable import RcNativePlayerCore

/// `DrawTextOnPath` glyph placement against `text_on_path_glyph_placement`'s two paths, where the
/// reference draws "ABC" at 24 points along y = 100 and "XYZ" down x = 200.
@Suite struct NativeSwiftTextOnPathTests {
  private static let advance: Float = 24
  private static let lineOffsets: [Float] = [0, advance, 2 * advance]
  private static let advances: [Float] = [advance, advance, advance]

  private static func line(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float)
    -> [NativeSwiftPathElementSnapshot]
  {
    [
      NativeSwiftPathElementSnapshot(kind: NativeSwiftPathCommand.move, values: [x0, y0]),
      NativeSwiftPathElementSnapshot(kind: NativeSwiftPathCommand.line, values: [x1, y1]),
    ]
  }

  /// Along a horizontal path the origins start `hOffset` in and the baseline sits `vOffset` below
  /// it: a negative offset lifts the text above the line.
  @Test func glyphsFollowAHorizontalPath() {
    let layout = NativeSwiftTextOnPath(
      path: Self.line(20, 100, 380, 100), horizontalOffset: 12, verticalOffset: -4)
    let glyphs = layout.glyphs(lineOffsets: Self.lineOffsets, advances: Self.advances)
    #expect(glyphs.map(\.x) == [32, 56, 80])
    #expect(glyphs.allSatisfy { $0.y == 96 && $0.rotationRadians == 0 })
  }

  /// Down a vertical path the baseline turns a quarter clockwise, and a positive `vOffset` moves it
  /// to the path's right in the direction of travel, which is towards smaller x.
  @Test func glyphsTurnOntoAVerticalPath() throws {
    let layout = NativeSwiftTextOnPath(
      path: Self.line(200, 20, 200, 380), horizontalOffset: 10, verticalOffset: 6)
    let glyphs = layout.glyphs(lineOffsets: Self.lineOffsets, advances: Self.advances)
    #expect(glyphs.map(\.y) == [30, 54, 78])
    for glyph in glyphs {
      #expect(abs(glyph.x - 194) < 1e-4)
      #expect(abs(glyph.rotationRadians - .pi / 2) < 1e-6)
    }
  }

  /// A glyph is sampled at its centre, which the reference's measure clamps to the end, and its
  /// origin set half an advance back; a path with no length leaves each glyph unrotated at its
  /// distance, as a failed `getPosTan` does.
  @Test func glyphsPastTheEndStayAtTheEnd() {
    let layout = NativeSwiftTextOnPath(
      path: Self.line(0, 0, 30, 0), horizontalOffset: 0, verticalOffset: 0)
    #expect(
      layout.glyphs(lineOffsets: Self.lineOffsets, advances: Self.advances).map(\.x) == [0, 18, 18])
    let empty = NativeSwiftTextOnPath(
      path: Self.line(5, 5, 5, 5), horizontalOffset: 0, verticalOffset: 0)
    let unplaced = empty.glyphs(lineOffsets: Self.lineOffsets, advances: Self.advances)
    #expect(unplaced.map(\.x) == [0, 24, 48])
    #expect(unplaced.allSatisfy { $0.y == 0 && $0.rotationRadians == 0 })
  }

  /// Round a corner the glyph takes the tangent at its centre, not at its origin: a glyph whose
  /// centre is past the corner of an L turns down the second leg, its origin half an advance back
  /// up that leg (`SkiaCanvas::drawLayoutOnPath`).
  @Test func aGlyphTakesTheTangentAtItsCentre() throws {
    let path = Self.line(0, 0, 100, 0) + [
      NativeSwiftPathElementSnapshot(kind: NativeSwiftPathCommand.line, values: [100, 100])
    ]
    let layout = NativeSwiftTextOnPath(path: path, horizontalOffset: 90, verticalOffset: 0)
    let glyph = try #require(layout.glyphs(lineOffsets: [0], advances: [Self.advance]).first)
    // Centre at 102 along the path: (100, 2) heading down; origin 12 back up: (100, -10).
    #expect(abs(glyph.x - 100) < 1e-3)
    #expect(abs(glyph.y + 10) < 1e-3)
    #expect(abs(glyph.rotationRadians - .pi / 2) < 1e-6)
  }

  /// On a curve the glyph's centre, half an advance along its baseline from its origin, lies on
  /// the curve, and the baseline runs along the curve's tangent there.
  @Test func aGlyphCentreSitsOnACurve() {
    // Quadratic (0, 0), (100, 0), (100, 100): x = 200t - 100t², y = 100t².
    let path = [
      NativeSwiftPathElementSnapshot(kind: NativeSwiftPathCommand.move, values: [0, 0]),
      NativeSwiftPathElementSnapshot(
        kind: NativeSwiftPathCommand.quadratic, values: [100, 0, 100, 100]),
    ]
    let layout = NativeSwiftTextOnPath(path: path, horizontalOffset: 40, verticalOffset: 0)
    let glyphs = layout.glyphs(lineOffsets: Self.lineOffsets, advances: Self.advances)
    #expect(glyphs.count == 3)
    for glyph in glyphs {
      let half = Self.advance / 2
      let centreX = glyph.x + half * cos(glyph.rotationRadians)
      let centreY = glyph.y + half * sin(glyph.rotationRadians)
      let t = (centreY / 100).squareRoot()
      #expect(abs(centreX - (200 * t - 100 * t * t)) < 0.05)
      let tangent = atan2(200 * t, 200 - 200 * t)
      #expect(abs(glyph.rotationRadians - tangent) < 1e-3)
    }
  }
}
