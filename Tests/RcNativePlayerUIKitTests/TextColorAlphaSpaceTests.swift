#if canImport(UIKit)
  import Foundation
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  // AndroidX at 81a15b38f0c7 sets a text's whole colour, alpha included, on the paint:
  // CoreText.java:530, TextLayout.java:343, AndroidPaintContext.java:1253.

  @MainActor @Suite(.serialized) struct TextColorAlphaSpaceTests {
    /// The wire's alpha is one of 256 steps, so half a step tells neighbours apart.
    static let halfAColorStep: CGFloat = 0.5 / CGFloat(UInt8.max)
    /// One 8-bit rounding when the ink is multiplied by its alpha, one when it is blended.
    private static let inkTolerance = 2
    private static let smallestAlpha: UInt8 = 1
    /// The alphas a bitmap of the text shows too strong, and how far off they may be.
    private static let alphasStrongerThroughABitmap: [UInt8] = [0x4D, 0x80]
    private static let bitmapTolerance = 6
    /// A picture this far from its backdrop, or a tint this strong, is no rounding.
    private static let visibleStrength: Double = 64

    /// Checks the colour the label shows `text` in: the channels of each run, and the run's alpha
    /// times the label's.
    func expectText(
      _ text: String = TextContent.letters.text, in view: UIView, isShownIn expected: WireColor,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let label = try view.label(showing: text)
      let shownText = try #require(label.attributedText, sourceLocation: sourceLocation)
      var runColors: [UIColor?] = []
      shownText.enumerateAttribute(
        .foregroundColor, in: NSRange(location: 0, length: shownText.length)
      ) { color, _, _ in runColors.append(color as? UIColor) }
      try #require(!runColors.isEmpty, sourceLocation: sourceLocation)

      for runColor in runColors {
        let color = try #require(
          runColor, "a run has no colour", sourceLocation: sourceLocation)
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        let hasChannels = color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        try #require(hasChannels, sourceLocation: sourceLocation)
        let shown = [red, green, blue, alpha * label.alpha]
        let isExpected = zip(shown, expected.channels).allSatisfy {
          abs($0 - $1) <= Self.halfAColorStep
        }
        #expect(
          isExpected, "a run is shown in \(shown), not \(expected.channels)",
          sourceLocation: sourceLocation)
      }
    }

    /// Checks that black ink is as strong as its alpha. The two weakest alphas get no tolerance:
    /// it would take a drawn text for none, and none for a drawn one.
    func expectInk(
      _ drawn: DrawnPicture, isAlpha alpha: UInt8, underLayerAlpha layerAlpha: Float = 1,
      within givenTolerance: Int? = nil,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let tolerance = givenTolerance ?? (alpha <= Self.smallestAlpha ? 0 : Self.inkTolerance)
      let ink = Float(alpha) * layerAlpha
      let rightInk =
        Int(ink.rounded(.down)) - tolerance...Int(ink.rounded(.up)) + tolerance
      #expect(
        rightInk.contains(drawn.strongestInk), "ink \(drawn.strongestInk), expected \(rightInk)",
        sourceLocation: sourceLocation)
    }

    /// Checks that `drawn` is `opaque` faded to `alpha`, pixel by pixel.
    func expect(
      _ drawn: DrawnPicture, isFadeOf opaque: DrawnPicture, to alpha: UInt8,
      over backdrop: DrawnPicture.Pixel = DrawnPicture.white, within givenTolerance: Int? = nil,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      try #require(
        opaque.strength(over: backdrop) >= Self.visibleStrength, "the opaque text is not drawn",
        sourceLocation: sourceLocation)

      let error = drawn.error(asFadeOf: opaque, to: alpha, over: backdrop)
      let tolerance = givenTolerance ?? (alpha == 0 ? 0 : Self.inkTolerance)
      #expect(
        error <= Double(tolerance), "a channel is \(error) from its fade",
        sourceLocation: sourceLocation)
    }

    /// Runs `check` on a text drawn through a bitmap: with its own tolerance (nil), and, where the
    /// bitmap is known to be too strong, with the wider one that must hold.
    private func expectThroughABitmap(
      at alpha: UInt8, _ check: (_ tolerance: Int?) throws -> Void
    ) throws {
      guard Self.alphasStrongerThroughABitmap.contains(alpha) else { return try check(nil) }

      withKnownIssue("a translucent picture drawn through a bitmap is slightly too strong") {
        try check(nil)
      }
      try check(Self.bitmapTolerance)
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

      try expectText(in: player.view, isShownIn: cell.color)
    }

    /// AndroidX's default is `0xFF000000` (CoreText.java:1192). A `TextLayout` always writes its
    /// colour word (TextLayout.java:746), so it has no such case.
    @Test(arguments: AlphaTextOperation.allCases.filter { $0 != .textLayout })
    func aTextWithoutAColourIsOpaqueBlack(operation: AlphaTextOperation) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: operation, source: .literal, color: nil))

      try expectText(in: player.view, isShownIn: .opaqueBlack)
      expectInk(try player.picture(), isAlpha: .max)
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

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextDrawnThroughAnOffscreenTargetKeepsItsAlphaWhereTheTargetIsDrawn(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(
        blackText(operation, alpha: alpha, .offscreenTargetWhileLeaving))

      let drawn = try player.picture(in: TextAlphaDocument.bitmapFrame)
      try expectThroughABitmap(at: alpha) { expectInk(drawn, isAlpha: alpha, within: $0) }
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
      let frame = document.drawnTextFrame
      let backdrop =
        cell.surroundings == .yellowBackground ? DrawnPicture.yellow : DrawnPicture.white

      let opaque = try TextAlphaPlayer(opaqueDocument).picture(in: frame)
      let drawn = try TextAlphaPlayer(document).picture(in: frame)

      if cell.surroundings == .offscreenTargetWhileLeaving {
        try expectThroughABitmap(at: cell.alpha) {
          try expect(drawn, isFadeOf: opaque, to: cell.alpha, over: backdrop, within: $0)
        }
      } else {
        try expect(drawn, isFadeOf: opaque, to: cell.alpha, over: backdrop)
      }
      if cell.alpha > 0, cell.surroundings != .halfAlphaLayer {
        #expect(drawn.strength(over: backdrop) > 0, "nothing is drawn")
      }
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
