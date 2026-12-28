import CoreGraphics
import Testing

/// The comparison the image placement suites judge a player with: it accepts the picture drawn
/// where AndroidX draws it, and nothing else.
@Suite struct ImagePlacementComparisonTests {
  /// A wrong way to draw a picture of `place`.
  enum Fault: CaseIterable {
    case unclipped, stretched, shifted, halfTransparent

    /// More than the comparison leaves to rounding.
    static let shift: CGFloat = 3
  }

  /// The crop leaves the box on both sides when it is not clipped, and is no stretch.
  private static let cropped = ImagePlacementScene(
    surroundings: .exact(.square), scale: .crop, bitmaps: [.landscape])

  @Test(arguments: ImagePlacementScene.scaling + ImagePlacementScene.padding)
  func onlyThePictureInItsPlaceIsAccepted(scene: ImagePlacementScene) throws {
    let places = try scene.places()

    let drawn = try Self.page(places)
    let blank = try Self.page([])

    #expect(drawn.difference(from: places) == nil)
    let isEmpty = places.allSatisfy { $0.box.isEmpty }
    #expect((blank.difference(from: places) == nil) == isEmpty)
  }

  @Test(arguments: Fault.allCases)
  func aWrongPictureIsRefused(fault: Fault) throws {
    let places = try Self.cropped.places()

    let drawn = try Self.page(places, fault: fault)

    #expect(drawn.difference(from: places) != nil)
  }

  @Test func aTransparentPictureIsAcceptedAtItsAlphaOnly() throws {
    let places = try Self.cropped.places()

    let drawn = try Self.page(places, fault: .halfTransparent)

    #expect(drawn.difference(from: places, alpha: ImagePlacementDocument.fadedAlpha) == nil)
    let otherAlphas: [Float] = [0.3, 0.45, 0.55, 0.7, 1]
    let acceptedAlphas = otherAlphas.filter { drawn.difference(from: places, alpha: $0) == nil }
    #expect(acceptedAlphas.isEmpty)
  }

  /// `places` drawn by Quartz, with `fault` if any.
  private static func page(_ places: [ImagePlace], fault: Fault? = nil) throws -> PlacementPixels {
    let side = ImagePlacementDocument.side
    let pictures = try places.map { try PlacementBitmap.image($0.bitmap) }
    return try PlacementPixels(width: side, height: side) { context in
      for (place, picture) in zip(places, pictures) where !place.box.isEmpty {
        context.saveGState()
        if fault != .unclipped { context.clip(to: flipped(place.box)) }
        if fault == .halfTransparent {
          context.setAlpha(CGFloat(ImagePlacementDocument.fadedAlpha))
        }
        let target = fault == .stretched ? place.box : place.picture
        context.draw(
          picture, in: flipped(target.offsetBy(dx: fault == .shifted ? Fault.shift : 0, dy: 0)))
        context.restoreGState()
      }
    }
  }

  /// `rectangle`, measured from the top of the page, in Quartz's coordinates.
  private static func flipped(_ rectangle: CGRect) -> CGRect {
    CGRect(
      x: rectangle.minX, y: CGFloat(ImagePlacementDocument.side) - rectangle.maxY,
      width: rectangle.width, height: rectangle.height)
  }
}
