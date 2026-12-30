#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A picture in a bitmap, in a PDF and in the window, each on its own whole pixels.
  extension NativeAppKitImagePlacementTests {
    private nonisolated static let thin = BitmapSize(width: 600, height: 20)
    private nonisolated static let thinnest = BitmapSize(width: 1000, height: 10)

    /// The box starts at (20, 20). The rows and columns are those of ImageScaling.java:152-196.
    @Test(
      arguments: [
        (bitmap: thin, side: 100, scale: .fit, place: CGRect(x: 20, y: 68, width: 100, height: 3)),
        (
          bitmap: .landscape, side: 80, scale: .fit,
          place: CGRect(x: 20, y: 33, width: 80, height: 53)
        ),
        (
          bitmap: .landscape, side: 20, scale: .fit,
          place: CGRect(x: 20, y: 23, width: 20, height: 13)
        ),
        (
          bitmap: .landscape, side: 100, scale: .fit,
          place: CGRect(x: 20, y: 37, width: 100, height: 66)
        ),
        (
          bitmap: .landscape, side: 100, scale: .inside,
          place: CGRect(x: 40, y: 50, width: 60, height: 40)
        ),
        (
          bitmap: .landscape, side: 100, scale: .none,
          place: CGRect(x: 40, y: 50, width: 60, height: 40)
        ),
        (
          bitmap: thinnest, side: 100, scale: .fit,
          place: CGRect(x: 20, y: 69, width: 100, height: 1)
        ),
      ]
        as [(
          bitmap: BitmapSize, side: Int, scale: ImageScale, place: CGRect
        )],
      ImageDrawingOutput.ofOneDensity)
    func everyOutputHasThePictureOnTheSamePixels(
      scene: (
        bitmap: BitmapSize, side: Int, scale: ImageScale, place: CGRect
      ), output: ImageDrawingOutput
    ) throws {
      let player = try player(of: scene.bitmap, side: scene.side, scene.scale)

      let painted = try PlacementWindow.showing(player) {
        try output.pixels(of: player).paintedBounds(pixelsPerPoint: 1)
      }

      #expect(painted == scene.place)
    }

    /// 90 pixels across it is 0.9 high, which is cut to nothing; 180 across it is 1.8, one row.
    @Test func aPictureTooThinForOneDensityIsSeenAtALargerOne() throws {
      let player = try player(of: Self.thinnest, side: 90, .fit)

      let (sparse, dense) = try PlacementWindow.showing(player) {
        (
          try ImageDrawingOutput.ofOneDensity.map {
            try $0.pixels(of: player).paintedBounds(pixelsPerPoint: 1)
          },
          try ImageDrawingOutput.denseBitmap.pixels(of: player).paintedBounds(pixelsPerPoint: 1)
        )
      }

      #expect(sparse == [nil, nil, nil])
      #expect(dense == CGRect(x: 40, y: 129, width: 180, height: 1))
    }

    /// A copy that the bitmap's drawing left in the layer would have the bitmap's pixels, not the
    /// screen's.
    @Test func aBitmapDrawnBeforeTheFirstDisplayLeavesThePictureItselfInTheLayer() throws {
      let content = ImageViewPage.Content(
        box: CGRect(x: 20, y: 20, width: 80, height: 80), bitmap: .landscape, scale: .fit)
      let page = try ImageViewPage(content)

      try PlacementWindow.showing(page.view) {
        _ = try ImageDrawingOutput.denseBitmap.pixels(of: page.view)
        let shown = try ImageDrawingOutput.layer.pixels(of: page.view)

        #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil)
        #expect(try shownBitmap(of: page.imageView) == .landscape)
      }
    }

    private func player(of bitmap: BitmapSize, side: Int, _ scale: ImageScale) throws -> NSView {
      let box = ContentSize(width: side, height: side)
      return try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(
          ImagePlacementScene(surroundings: .exact(box), scale: scale, bitmaps: [bitmap])))
    }
  }
#endif
