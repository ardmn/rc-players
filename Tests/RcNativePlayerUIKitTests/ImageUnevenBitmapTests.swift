#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  /// A picture in a bitmap that has other numbers of pixels a point along its two sides.
  @MainActor @Suite(.serialized) struct ImageUnevenBitmapTests {
    /// ImageScaling.java:134-232 puts a picture in whole pixels, so none of them is painted in part.
    @Test(arguments: Bitmap.all)
    func everyEdgeOfAPictureEndsBetweenTwoPixels(bitmap: Bitmap) throws {
      for scene in Self.scenes {
        let page = try ImageViewPage(scene)

        let drawing = try PlacementWindow.showing(page.view) {
          page.view.setFrameSize(bitmap.viewSize)
          return try DensityDrawing(of: page.view, pixelsPerPoint: bitmap.pixelsPerPoint)
        }

        let row = Comment("\(scene.bitmap) \(scene.scale) in \(scene.box)")
        #expect(drawing.paintedArea() > 0, row)
        #expect(drawing.partlyPaintedPixelCount() == 0, row)
      }
    }

    struct Bitmap: CustomTestStringConvertible {
      let viewSize: CGSize
      let pixelsPerPoint: CGSize

      static let all = [
        CGSize(width: 240, height: 240), CGSize(width: 240, height: 99.5),
        CGSize(width: 200.6, height: 150.3),
      ].flatMap { viewSize in
        [CGSize(width: 1, height: 1), CGSize(width: 2, height: 1), CGSize(width: 1, height: 2)]
          .map { Bitmap(viewSize: viewSize, pixelsPerPoint: $0) }
      }

      var testDescription: String {
        "\(viewSize), \(pixelsPerPoint.width) by \(pixelsPerPoint.height) pixels a point"
      }
    }

    /// Each stays inside the lowest of the views.
    private static let scenes = ImageScale.allCases.flatMap { scale in
      [
        CGRect(x: 20, y: 20, width: 90, height: 50),
        CGRect(x: 20.5, y: 20.5, width: 64, height: 61),
      ].map { ImageViewPage.Content(box: $0, bitmap: .landscape, scale: scale) }
    }
  }
#endif
