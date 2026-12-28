#if canImport(UIKit)
  import Foundation
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  // AndroidX at 81a15b38f0c7 sets a text's whole colour, alpha included, on the paint:
  // CoreText.java:530, TextLayout.java:343, AndroidPaintContext.java:1253.

  @MainActor @Suite(.serialized) struct TextColorAlphaSpaceTests {
    /// One 8-bit rounding when the ink is multiplied by its alpha, one when it is blended.
    private static let inkTolerance = 2
    /// A colour glyph is a picture: its alpha is rounded once more, when the glyph is put into the
    /// label's picture.
    private static let colorGlyphTolerance = inkTolerance + 1
    private static let smallestAlpha: UInt8 = 1
    /// The square compared in the middle of a glyph, and its least distance to the glyph's edges,
    /// where scaling a bitmap changes the ink.
    private static let sampleSide: CGFloat = 4
    private static let leastDistanceToAnEdge: CGFloat = 10
    /// A picture this far from its backdrop, or a tint this strong, is no rounding.
    private static let visibleStrength: Double = 64

    /// Checks that the strongest pixel of a text on white is `color` blended with the white.
    func expect(
      _ drawn: DrawnPicture, isInkOf color: WireColor,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let error = drawn.error(asInkOf: color)
      #expect(
        error <= Double(Self.inkTolerance), "a channel is \(error) from \(color.testDescription)",
        sourceLocation: sourceLocation)
      let isDrawn = drawn.strength(over: DrawnPicture.white) > 0
      #expect(
        isDrawn == (color.channels[3] > 0), "drawn: \(isDrawn)", sourceLocation: sourceLocation)
    }

    /// Checks that black ink is as strong as its alpha. The two weakest alphas get no tolerance:
    /// it would take a drawn text for none, and none for a drawn one.
    func expectInk(
      _ drawn: DrawnPicture, isAlpha alpha: UInt8, underLayerAlpha layerAlpha: Float = 1,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let tolerance = alpha <= Self.smallestAlpha ? 0 : Self.inkTolerance
      let ink = Float(alpha) * layerAlpha
      let rightInk =
        Int(ink.rounded(.down)) - tolerance...Int(ink.rounded(.up)) + tolerance
      #expect(
        rightInk.contains(drawn.strongestInk), "ink \(drawn.strongestInk), expected \(rightInk)",
        sourceLocation: sourceLocation)
    }

    /// Checks that `drawn`, a picture of `content`, is `opaque` faded to `alpha`, pixel by pixel.
    func expect(
      _ drawn: DrawnPicture, of content: TextContent, isFadeOf opaque: DrawnPicture,
      to alpha: UInt8,
      over backdrop: DrawnPicture.Pixel = DrawnPicture.white,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      try #require(
        opaque.strength(over: backdrop) >= Self.visibleStrength, "the opaque text is not drawn",
        sourceLocation: sourceLocation)

      let error = drawn.error(asFadeOf: opaque, to: alpha, over: backdrop)
      let roundings = content.hasAColorGlyph ? Self.colorGlyphTolerance : Self.inkTolerance
      let tolerance = alpha == 0 ? 0 : roundings
      #expect(
        error <= Double(tolerance), "a channel is \(error) from its fade",
        sourceLocation: sourceLocation)
    }

    func blackText(
      _ operation: AlphaTextOperation, alpha: UInt8, _ surroundings: TextSurroundings = .nothing
    ) -> TextAlphaDocument {
      TextAlphaDocument(
        operation: operation, source: .literal, color: .opaqueBlack.withAlpha(alpha),
        surroundings: surroundings)
    }

    // MARK: Colour sources

    @Test(arguments: TextAlphaCell.all)
    func aTextIsShownInItsWholeColour(cell: TextAlphaCell) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: cell.operation, source: cell.source, color: cell.color))

      expect(try player.picture(), isInkOf: cell.color)
    }

    /// AndroidX's default is `0xFF000000` (CoreText.java:1192). A `TextLayout` always writes its
    /// colour word (TextLayout.java:746), so it has no such case.
    @Test(arguments: AlphaTextOperation.allCases.filter { $0 != .textLayout })
    func aTextWithoutAColourIsOpaqueBlack(operation: AlphaTextOperation) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: operation, source: .literal, color: nil))

      expect(try player.picture(), isInkOf: .opaqueBlack)
    }

    // MARK: Pixels

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextsInkIsAsStrongAsItsAlpha(operation: AlphaTextOperation, alpha: UInt8) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha))

      expectInk(try player.picture(), isAlpha: alpha)
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aGraphicsLayersAlphaMultipliesTheTexts(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha, .halfAlphaLayer))

      expectInk(
        try player.picture(), isAlpha: alpha, underLayerAlpha: TextAlphaDocument.halfLayerAlpha)
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aBackgroundShowsThroughTheTextAndKeepsItsOwnAlpha(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha, .yellowBackground))

      let drawn = try player.picture()
      expectInk(drawn, isAlpha: alpha)
      #expect(drawn.strongestBlue == 0, "white shows through the yellow")
    }

    @Test(arguments: TextBitmapCell.all)
    func aTextDrawnThroughAnOffscreenTargetKeepsItsAlphaWhereTheTargetIsDrawn(
      cell: TextBitmapCell
    ) throws {
      var document = blackText(cell.operation, alpha: cell.alpha, .offscreenTargetWhileLeaving)
      document.content = cell.content
      var opaqueDocument = document
      opaqueDocument.color = .opaqueBlack
      let opaquePlayer = try TextAlphaPlayer(opaqueDocument)
      let glyphFrame = try opaquePlayer.picture(in: TextAlphaDocument.bitmapFrame)
        .frameOfInk(ofAtLeast: Self.visibleStrength)
      let middle = CGRect(x: glyphFrame.midX, y: glyphFrame.midY, width: 0, height: 0)
        .insetBy(dx: -Self.sampleSide / 2, dy: -Self.sampleSide / 2).integral
      let farFromEdges = middle.insetBy(
        dx: -Self.leastDistanceToAnEdge, dy: -Self.leastDistanceToAnEdge)
      try #require(glyphFrame.contains(farFromEdges), "the glyph is too small: \(glyphFrame)")

      let player = try TextAlphaPlayer(document)
      let drawn = try player.picture(in: middle)

      try expect(
        drawn, of: cell.content, isFadeOf: try opaquePlayer.picture(in: middle), to: cell.alpha)
      if cell.content == .filledBlock { expectInk(drawn, isAlpha: cell.alpha) }
      let wholeTarget = try player.picture(in: TextAlphaDocument.bitmapFrame)
      let isDrawn = wholeTarget.strength(over: DrawnPicture.white) > 0
      #expect(isDrawn == (cell.alpha > 0), "drawn: \(isDrawn)")
      let ownPlaceInk = try player.picture(in: TextAlphaDocument.textFrame).strongestInk
      #expect(ownPlaceInk == 0, "the text is drawn past the target")
    }

    /// The alpha is on the paint, so it fades letters and colour glyphs alike.
    @Test(arguments: TextPictureCell.all)
    func everythingATextDrawsFadesByItsAlpha(cell: TextPictureCell) throws {
      var document = blackText(cell.operation, alpha: cell.alpha, cell.surroundings)
      document.content = cell.content
      var opaqueDocument = document
      opaqueDocument.color = .opaqueBlack
      let backdrop =
        cell.surroundings == .yellowBackground ? DrawnPicture.yellow : DrawnPicture.white

      let opaque = try TextAlphaPlayer(opaqueDocument).picture()
      let drawn = try TextAlphaPlayer(document).picture()

      try expect(drawn, of: cell.content, isFadeOf: opaque, to: cell.alpha, over: backdrop)
      if cell.alpha > 0, cell.surroundings != .halfAlphaLayer {
        #expect(drawn.strength(over: backdrop) > 0, "nothing is drawn")
      }
    }

    /// The canvas blends each glyph with the paint (AndroidPaintContext.java:863). A plain label
    /// with a translucent `textColor` does the same to letters, and lays the system's glyphs one
    /// on another as this version of iOS does.
    @Test(arguments: AlphaTextOperation.allCases, [WireColor.thirtyPercent, WireColor.half])
    func overlappingGlyphsAreBlendedOneAfterTheOther(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      var document = blackText(operation, alpha: alpha)
      document.content = .twiceStruckLetter
      let player = try TextAlphaPlayer(document)
      let plainLabel = UILabel(frame: TextAlphaDocument.textFrame)
      plainLabel.font = try player.view.label(showing: document.content.text).font
      plainLabel.text = document.content.text
      plainLabel.textColor = .black.withAlphaComponent(CGFloat(alpha) / CGFloat(UInt8.max))

      let ink = try player.picture().strongestInk
      let expectedInk = try DrawnPicture(
        of: plainLabel, in: TextAlphaDocument.textFrame
      ).strongestInk

      try #require(Double(expectedInk) > Double(alpha) + Double(Self.inkTolerance), "no overlap")
      #expect(
        abs(Double(ink) - Double(expectedInk)) <= Double(Self.inkTolerance),
        "ink \(ink), expected \(expectedInk)")
    }

    /// Without colour in the opaque picture, the emoji cells above would test letters.
    @Test(arguments: AlphaTextOperation.allCases)
    func theTestedEmojiAreDrawnInColour(operation: AlphaTextOperation) throws {
      func opaquePicture(of content: TextContent) throws -> DrawnPicture {
        var document = blackText(operation, alpha: .max)
        document.content = content
        return try TextAlphaPlayer(document).picture()
      }

      #expect(try opaquePicture(of: .letters).strongestTint == 0)
      #expect(try opaquePicture(of: .emoji).strongestTint >= Self.visibleStrength)
      #expect(try opaquePicture(of: .lettersAndEmoji).strongestTint >= Self.visibleStrength)
    }
  }
#endif
