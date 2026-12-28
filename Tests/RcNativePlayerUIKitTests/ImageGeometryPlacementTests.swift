import CoreGraphics
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

/// The rectangle a picture is scaled into without a cut to whole points, in each scene.
@Suite struct ImageGeometryPlacementTests {
  /// An edge's distance from its place that arithmetic in `Double` may leave.
  private static let tolerance: CGFloat = 0.001

  @Test(arguments: ImagePlacementScene.scaling + ImagePlacementScene.padding + [.oddPoint])
  func aPictureThatIsNotCutIsWhereAndroidXPutsIt(scene: ImagePlacementScene) throws {
    // A box of nothing shows no picture, wherever it is.
    for place in try scene.places() where !place.box.isEmpty {
      let bitmap = CGRect(x: 0, y: 0, width: place.bitmap.width, height: place.bitmap.height)

      let picture = NativeImageGeometry.destination(
        source: bitmap, destination: place.box, scaleType: scene.scale.rawValue, scaleFactor: 1,
        cutsToWholePixels: false)

      let distances = [
        picture.minX - place.picture.minX, picture.minY - place.picture.minY,
        picture.maxX - place.picture.maxX, picture.maxY - place.picture.maxY,
      ].map(abs)
      #expect(
        distances.allSatisfy { $0 <= Self.tolerance }, "\(picture) is not \(place.picture)")
    }
  }
}
