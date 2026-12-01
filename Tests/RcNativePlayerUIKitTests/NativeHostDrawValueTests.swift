import Foundation
import RcNativePlayerTestDocuments
import Testing

@_spi(RemoteComposeController) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Host values in a canvas's draws, from the document through the core snapshot to what the UIKit
/// and AppKit renderers keep (`NativeCanvasCommands.drawable`), as AndroidX's Skia canvas draws
/// them.
@Suite struct NativeHostDrawValueTests {
  typealias Kind = NativeSwiftDrawKind
  typealias Style = NativeSwiftPaintStyle

  static let hostFloatName = "USER:value"
  static let hostFloatID = 70
  static let anchoredTextID = 80
  /// Where the draws read the host float in place of a literal.
  static let hostFloat = NativeTestWire.reading(hostFloatID)

  /// A canvas whose draws `draw` writes, after the host float ``hostFloatName`` and the text
  /// ``anchoredTextID``.
  static func canvas(_ draw: (NativeTestWire) -> Void) -> Data {
    let canvasID = 2
    let wire = NativeTestWire()
    wire.header(
      width: NativeHostValueDocuments.documentSide, height: NativeHostValueDocuments.documentSide)
    wire.hostFloat(id: hostFloatID, initial: 1, hostName: hostFloatName)
    wire.textData(id: anchoredTextID, "anchored")
    wire.beginRoot()
    wire.beginCanvas(id: canvasID)
    draw(wire)
    wire.end(2)
    return wire.data
  }

  /// The draws a renderer is left with once the host writes `hostValue` to ``hostFloatName``.
  static func drawsLeft(_ document: Data, hostValue: Float) throws
    -> [NativeSwiftDrawCommandSnapshot]
  {
    let session = try NativeSwiftDocumentSession.open(data: document)
    #expect(session.setFloat(hostValue, for: hostFloatName))
    let commands = try session.snapshot(timeSeconds: 0).root.subtreeCommands
    return NativeCanvasCommands.drawable(commands)
  }

  /// The side of the squares and lines the stroke-width tests draw; any size inside the canvas.
  static let shapeSide: Float = 10

  /// The anchor of the anchored text draws; any point inside the canvas.
  static let anchorX: Float = 10
  static let anchorY: Float = 20

  /// A `DrawTextAnchored` whose panY a host sets to NaN draws at the anchor's y, as AndroidX's
  /// `DrawTextAnchored.paint` (`Float.isNaN(mOutPanY) ? mOutY : …`, java:252) and the Kotlin
  /// player's `computeAnchoredTextPosition` do.
  @Test func aHostNaNPanYDrawsAtTheAnchor() throws {
    let document = Self.canvas { wire in
      wire.drawTextAnchored(
        textID: Self.anchoredTextID, x: Self.anchorX, y: Self.anchorY, panX: 0, panY: Self.hostFloat
      )
    }

    let drawsLeft = try Self.drawsLeft(document, hostValue: .nan)

    let text = try #require(drawsLeft.first { $0.kind == Kind.text })
    #expect(text.values[0] == Self.anchorX && text.values[1] == Self.anchorY)
    #expect(text.values[NativeSwiftAnchoredTextValueIndex.panY].isNaN)
  }

  /// `DrawTextAnchored.paint` has no NaN case for panX, so a NaN one draws nothing.
  @Test func aHostNaNPanXDrawsNothing() throws {
    let document = Self.canvas { wire in
      wire.drawTextAnchored(
        textID: Self.anchoredTextID, x: Self.anchorX, y: Self.anchorY, panX: Self.hostFloat, panY: 0
      )
    }

    let drawsLeft = try Self.drawsLeft(document, hostValue: .nan)

    #expect(drawsLeft.allSatisfy { $0.kind != Kind.text })
  }

  /// A host stroke width and the widths Skia strokes it with: `SkPaint::setStrokeWidth` keeps the
  /// width it had for one not `>= 0` (SkPaint.cpp:159), the reset paint's 0, a hairline, and an
  /// infinite one strokes nothing, as Skia rejects its infinite bounds.
  static let strokeWidthsSkiaDraws: [(hostWidth: Float, strokedWidths: [Float])] = [
    (.nan, [0]), (-1, [0]), (-.infinity, [0]), (.infinity, []), (2, [2]),
  ]

  /// Android's `Paint.setStrokeWidth` calls Skia's, so a host's width stops only the strokes Skia
  /// stops; a fill never reads the width, so it always draws.
  @Test func aHostStrokeWidthStopsOnlyTheStrokesSkiaStops() throws {
    let document = Self.canvas { wire in
      wire.paint(strokeWidth: Self.hostFloat, style: Style.stroke)
      wire.drawRect(0, 0, Self.shapeSide, Self.shapeSide)
      wire.paint(style: Style.fill)
      wire.drawRect(2 * Self.shapeSide, 0, 3 * Self.shapeSide, Self.shapeSide)
    }

    for (hostWidth, strokedWidths) in Self.strokeWidthsSkiaDraws {
      let rects = try Self.drawsLeft(document, hostValue: hostWidth).filter { $0.kind == Kind.rect }

      #expect(rects.filter(\.isStroke).map(\.strokeWidth) == strokedWidths, "\(hostWidth)")
      #expect(rects.filter { !$0.isStroke }.count == 1, "\(hostWidth): the fill")
    }
  }

  /// `Canvas.drawLine` strokes whatever the paint's style, so a fill paint's infinite width draws
  /// no line, as Skia rejects its bounds and the Kotlin player's `drawLine` takes the width.
  @Test func aLineReadsTheStrokeWidthOfAFillPaint() throws {
    let document = Self.canvas { wire in
      wire.paint(strokeWidth: Self.hostFloat, style: Style.fill)
      wire.drawLine(0, 0, Self.shapeSide, Self.shapeSide)
    }

    let infiniteWidthLines = try Self.drawsLeft(document, hostValue: .infinity)
      .filter { $0.kind == Kind.line }
    let finiteWidthLines = try Self.drawsLeft(document, hostValue: 2).filter {
      $0.kind == Kind.line
    }

    #expect(infiniteWidthLines.isEmpty)
    #expect(finiteWidthLines.count == 1)
  }
}
