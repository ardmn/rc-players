import CoreGraphics
import Testing

/// The port that other tests take their expected places from gives AndroidX's own.
@Suite struct AndroidXImageScalingTests {
  /// The table was printed with every length this many times larger, then divided by it.
  private static let tableScale = 48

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
    (BitmapSize(width: 600, height: 20), 100, ImageScale.fit, 1, 48, 3),
    (.landscape, 80, .fit, 1, 13, 53),
    (.landscape, 20, .fit, 1, 3, 13),
    (.landscape, 100, .fit, 1, 17, 66),
    (BitmapSize(width: 1000, height: 10), 100, .fit, 1, 49, 1),
    (BitmapSize(width: 1000, height: 10), 90, .fit, 1, 45, 0),
    (BitmapSize(width: 1000, height: 10), 90, .fit, 2, 89, 1),
    // :163-168 and :152-154.
    (.landscape, 100, .inside, 1, 30, 40),
    (.landscape, 100, .none, 1, 30, 40),
    (.landscape, 100, .none, 2, 60, 80),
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
