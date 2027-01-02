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
    /// A page has no pixels: a printer that has smaller ones shows the 0.9 points, in the middle of
    /// the box, which starts at (20, 20).
    @Test func aPictureTooThinForOneDensityIsSeenAtALargerOne() throws {
      let player = try player(of: Self.thinnest, side: 90, .fit)

      let (sparse, dense) = try PlacementWindow.showing(player) {
        (
          try [ImageDrawingOutput.layer, .bitmap].map {
            try $0.pixels(of: player).paintedBounds(pixelsPerPoint: 1)
          },
          try ImageDrawingOutput.denseBitmap.pixels(of: player).paintedBounds(pixelsPerPoint: 1)
        )
      }
      let page = player.dataWithPDF(inside: player.bounds) as CFData
      let onPage = try #require(try Self.paintedBounds(ofPDF: page))

      #expect(sparse == [nil, nil])
      #expect(dense == CGRect(x: 40, y: 129, width: 180, height: 1))
      #expect(onPage.width == 90)
      #expect(abs(onPage.height - 0.9) <= Self.pixelOfReadPage)
      #expect(abs(onPage.midY - (20 + 90 / 2)) <= Self.pixelOfReadPage)
    }

    /// At three quarters of its size the box starts between two points of the paper.
    @Test func aPagePrintedSmallerKeepsTheWholePicture() throws {
      let scale = 0.75
      let side = CGFloat(ImagePlacementDocument.side)
      let box = CGRect(x: 10, y: (side - 80) / 2, width: 80, height: 80)
      let page = try ImageViewPage(.init(box: box, bitmap: .line, scale: .fillBounds))
      let toPaper = CGAffineTransform(scaleX: scale, y: scale)
      var paper = CGRect(x: 0, y: 0, width: side, height: side).applying(toPaper)

      let file = NSMutableData()
      let context = try #require(
        CGDataConsumer(data: file).flatMap { CGContext(consumer: $0, mediaBox: &paper, nil) })
      PlacementWindow.showing(page.view) {
        context.beginPDFPage(nil)
        context.concatenate(toPaper)
        page.view.displayIgnoringOpacity(
          page.view.bounds, in: NSGraphicsContext(cgContext: context, flipped: false))
        context.endPDFPage()
        context.closePDF()
      }

      #expect(try Self.paintedBounds(ofPDF: file) == box.applying(toPaper))
    }

    /// A page of a PDF has no pixels that the edges of a box could be rounded to. Only the size of
    /// a crop is in whole points (ImageScaling.java:139-140).
    @Test(
      arguments: [
        (.crop, CGRect(x: 20.75, y: 20.75, width: 20, height: 20), paintedHeight: 20),
        (.none, CGRect(x: 20.75, y: 20.75, width: 20, height: 20), paintedHeight: 20),
        (.crop, CGRect(x: 20, y: 20, width: 33.25, height: 33.5), paintedHeight: 33),
        (.none, CGRect(x: 20, y: 20, width: 33.25, height: 33.5), paintedHeight: 33.5),
      ] as [(ImageScale, CGRect, paintedHeight: CGFloat)])
    func aCutPictureBetweenTwoPointsOfAPageStaysInItsBox(
      scale: ImageScale, box: CGRect, paintedHeight: CGFloat
    ) throws {
      let painted = CGRect(x: box.minX, y: box.minY, width: box.width, height: paintedHeight)
      // The pixels of the window are none of the page's.
      for pixelsPerPoint: CGFloat in [1, 2] {
        let page = try ImageViewPage(.init(box: box, bitmap: .landscape, scale: scale))

        let file = DensityWindow.showing(page.view, density: pixelsPerPoint) { _ in
          page.view.dataWithPDF(inside: page.view.bounds)
        }

        #expect(try Self.paintedBounds(ofPDF: file as CFData) == painted)
      }
    }

    /// A page is read with so many pixels a point.
    private static let pixelsPerPointOfReadPage = 8
    /// In points.
    private static let pixelOfReadPage = 1 / CGFloat(pixelsPerPointOfReadPage)

    /// In points of the first page of `file`.
    private static func paintedBounds(ofPDF file: CFData) throws -> CGRect? {
      try ImageDrawingOutput.pixels(ofPDF: file as Data, pixelsPerPoint: pixelsPerPointOfReadPage)
        .paintedBounds(pixelsPerPoint: CGFloat(pixelsPerPointOfReadPage))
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

    /// For a part of a page AppKit asks each of its views, and gives the part in the view's own
    /// coordinates. The view has the 27 rows of the picture; the box begins 7 rows above it, where
    /// the second part is.
    @Test(
      arguments: [
        CGRect(x: -60, y: 0, width: 40, height: 40), CGRect(x: 0, y: -7, width: 40, height: 6),
      ])
    func aPictureOutsideTheDrawnPartIsNotRead(part: CGRect) throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let box = CGRect(x: 0, y: 0, width: 40, height: 40)
      view.place(in: box)
      let bitmap = try #require(
        CGContext(
          data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
          space: PlacementBitmap.colourSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: true)

      view.draw(part)
      let readingsOutside = picture.drawCount
      view.draw(box)

      #expect(readingsOutside == 0)
      #expect(picture.drawCount == 1)
    }

    /// The parts of a page put together are the page: none loses a row at an edge that is rounded.
    /// At three pixels a point the second box ends within a row that its picture fills.
    @Test(
      arguments: ImageScale.allCases,
      [
        (box: CGRect(x: 10.4, y: 10.6, width: 40.3, height: 40.3), pixelsPerPoint: 1),
        (CGRect(x: 10.4, y: 10.6, width: 40.3, height: 40.3), 2),
        (CGRect(x: 1.6, y: 2.1, width: 20, height: 21.25), 3),
      ])
    func aPageDrawnInPartsIsThePage(
      scale: ImageScale, drawn: (box: CGRect, pixelsPerPoint: Int)
    ) throws {
      let content = ImageViewPage.Content(box: drawn.box, bitmap: .landscape, scale: scale)
      let view = try ImageViewPage(content).view
      let (width, height) = (160, 64)
      view.frame = CGRect(x: 0, y: 0, width: width, height: height)

      let whole = try PlacementWindow.bitmap(
        of: view, shown: view.bounds, pixelsPerPoint: drawn.pixelsPerPoint)
      let parts = try (0..<height).map { row in
        try PlacementWindow.bitmap(
          of: view, shown: CGRect(x: 0, y: row, width: width, height: 1),
          pixelsPerPoint: drawn.pixelsPerPoint)
      }

      #expect(whole.consists(of: parts))
    }
  }
#endif
