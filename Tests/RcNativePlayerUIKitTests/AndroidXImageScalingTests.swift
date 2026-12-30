import CoreGraphics
import Testing

/// The port that other tests take their expected places from gives AndroidX's own.
@Suite struct AndroidXImageScalingTests {
  /// The table was printed with every length this many times larger, then divided by it.
  private static let tableScale = 48
  private static let thin = BitmapSize(width: 600, height: 20)
  private static let thinnest = BitmapSize(width: 1000, height: 10)

  @Test(arguments: ImagePlacementScene.scaling + ImagePlacementScene.padding)
  func thePortGivesEveryPlaceAndroidXPrinted(scene: ImagePlacementScene) throws {
    let divided = CGAffineTransform(
      scaleX: 1 / CGFloat(Self.tableScale), y: 1 / CGFloat(Self.tableScale))
    let sameToRounding: CGFloat = 1e-9
    for printed in try scene.places() {
      let ported = ImagePlace(
        printed.bitmap, in: printed.box, scene.scale, pixelsPerPoint: Self.tableScale
      ).picture.applying(divided)

      #expect(abs(ported.minX - printed.picture.minX) < sameToRounding)
      #expect(abs(ported.minY - printed.picture.minY) < sameToRounding)
      #expect(abs(ported.width - printed.picture.width) < sameToRounding)
      #expect(abs(ported.height - printed.picture.height) < sameToRounding)
    }
  }

  /// Worked out by hand from the lines named, where a cut to whole pixels shows.
  @Test(arguments: [
    // ImageScaling.java:191-192.
    (bitmap: thin, side: 100, scale: ImageScale.fit, pixelsPerPoint: 1, top: 48, height: 3),
    (bitmap: .landscape, side: 80, scale: .fit, pixelsPerPoint: 1, top: 13, height: 53),
    (bitmap: .landscape, side: 20, scale: .fit, pixelsPerPoint: 1, top: 3, height: 13),
    (bitmap: .landscape, side: 100, scale: .fit, pixelsPerPoint: 1, top: 17, height: 66),
    (bitmap: thinnest, side: 100, scale: .fit, pixelsPerPoint: 1, top: 49, height: 1),
    (bitmap: thinnest, side: 90, scale: .fit, pixelsPerPoint: 1, top: 45, height: 0),
    (bitmap: thinnest, side: 90, scale: .fit, pixelsPerPoint: 2, top: 89, height: 1),
    // :163-168 and :152-154.
    (bitmap: .landscape, side: 100, scale: .inside, pixelsPerPoint: 1, top: 30, height: 40),
    (bitmap: .landscape, side: 100, scale: .none, pixelsPerPoint: 1, top: 30, height: 40),
    (bitmap: .landscape, side: 100, scale: .none, pixelsPerPoint: 2, top: 60, height: 80),
  ])
  func thePortCutsToWholePixels(
    bitmap: BitmapSize, side: Int, scale: ImageScale, pixelsPerPoint: Int, top: Int, height: Int
  ) {
    let box = CGRect(x: 0, y: 0, width: side, height: side)

    let place = ImagePlace(bitmap, in: box, scale, pixelsPerPoint: pixelsPerPoint)

    #expect(place.picture.minY == CGFloat(top))
    #expect(place.picture.height == CGFloat(height))
  }
}
