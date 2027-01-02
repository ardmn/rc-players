#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// A picture in the whole pixels its box has on the screen, also where they are no whole points.
  @MainActor @Suite(.serialized) struct ImageWindowPixelTests {
    /// The window itself: what a view draws in it has the pixels of the screen, not of the points.
    @Test(arguments: [CGFloat(1), 1.5, 2, 3])
    func aViewInTheWindowCanPaintOnePixelOfTheScreen(density: CGFloat) throws {
      let corner = CGFloat(ImagePlacementDocument.inset)
      let pixel = CGRect(x: corner, y: corner, width: 1 / density, height: 1 / density)

      let shown = try DensityOutput.window.pixels(of: RedMark(pixel), density: density)

      #expect(
        shown.paintedBounds(pixelsPerPoint: 1)
          == CGRect(x: corner * density, y: corner * density, width: 1, height: 1))
    }

    @Test(arguments: BoxOnScreen.all, DensityOutput.allCases)
    func aCropFillsTheWholePixelsOfItsBox(box: BoxOnScreen, output: DensityOutput) throws {
      let page = try ImageViewPage(.init(box: box.points, bitmap: .landscape, scale: .crop))

      let shown = try output.pixels(of: page.view, density: box.density)

      let painted = try #require(shown.paintedBounds(pixelsPerPoint: 1))
      switch output {
      case .bitmap: #expect(painted == box.pixels)
      case .window: #expect(box.isFilled(by: painted), "\(painted), not \(box.pixels)")
      }
    }

    /// In 95.2 x 83.4 pixels, by ImageScaling.java:151-157, 189-198 and 211-213.
    @Test(
      arguments: [
        (bitmap: .landscape, scale: .fillBounds, place: CGRect(x: 0, y: 0, width: 95, height: 83)),
        (.landscape, .fit, CGRect(x: 0, y: 10, width: 95, height: 63)),
        (.square, .none, CGRect(x: 15, y: 9, width: 64, height: 64)),
      ] as [(bitmap: BitmapSize, scale: ImageScale, place: CGRect)], DensityOutput.allCases)
    func aPictureThatIsNotCutStandsOnTheWholePixelsOfItsBox(
      picture: (bitmap: BitmapSize, scale: ImageScale, place: CGRect), output: DensityOutput
    ) throws {
      let box = BoxOnScreen.betweenPixels
      let page = try ImageViewPage(
        .init(box: box.points, bitmap: picture.bitmap, scale: picture.scale))

      let shown = try output.pixels(of: page.view, density: box.density)

      let expected = picture.place.offsetBy(dx: box.pixels.minX, dy: box.pixels.minY)
      #expect(shown.paintedBounds(pixelsPerPoint: 1) == expected)
    }

    @Test func aCropFillsTheWholePixelsOfItsNewBox() throws {
      let boxes = [BoxOnScreen.onWholePoints, .betweenPixels, .onHalfPoints]
      let page = try ImageViewPage(
        .init(box: BoxOnScreen.onWholePoints.points, bitmap: .landscape, scale: .crop))

      let painted = try DensityWindow.showing(page.view, density: BoxOnScreen.retina) { screen in
        try boxes.map { box in
          try page.show(.init(box: box.points, bitmap: .landscape, scale: .crop))
          let shown = try ImageDrawingOutput.layer.pixels(of: screen)
          return try #require(shown.paintedBounds(pixelsPerPoint: 1))
        }
      }

      #expect(zip(boxes, painted).allSatisfy { box, painted in box.isFilled(by: painted) })
    }

    @Test func aNewPictureFillsTheWholePixelsOfTheSameBox() throws {
      let box = BoxOnScreen.betweenPixels
      let page = try ImageViewPage(.init(box: box.points, bitmap: .landscape, scale: .crop))

      let shown = try DensityWindow.showing(page.view, density: box.density) { screen in
        _ = try ImageDrawingOutput.layer.pixels(of: screen)
        try page.show(.init(box: box.points, bitmap: .portrait, scale: .crop))
        return try ImageDrawingOutput.layer.pixels(of: screen)
      }

      // ImageScaling.java:200-204: 95 * 60 / 40 rows, from (83 - 142) / 2.
      let portrait = CGRect(x: 0, y: -29, width: 95, height: 142)
        .offsetBy(dx: box.pixels.minX, dy: box.pixels.minY)
      let place = ImagePlace(bitmap: .portrait, box: box.pixels, picture: portrait)
      let part = shown.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: 0)
      let painted = try #require(shown.paintedBounds(pixelsPerPoint: 1))
      #expect(box.isFilled(by: painted), "\(painted), not \(box.pixels)")
      #expect(part.judged > 0)
      #expect(part.wrong == 0)
    }
  }

  // MARK: - The rows

  extension ImageWindowPixelTests {
    /// A box, and the pixels of the screen that a crop fills in it.
    struct BoxOnScreen: CustomTestStringConvertible {
      let density: CGFloat
      let points: CGRect
      let pixels: CGRect

      /// `corner` stands on a whole pixel. The picture is as high as the box, cast to `int`
      /// (ImageScaling.java:139-140), and wider, so the clip ends it on the nearest pixel
      /// (ImageLayout.java:183).
      private init(corner: CGFloat, size: CGSize, density: CGFloat, pixels: (Int, Int)) {
        self.density = density
        points = CGRect(origin: CGPoint(x: corner, y: corner), size: size)
        self.pixels = CGRect(
          x: corner * density, y: corner * density, width: CGFloat(pixels.0),
          height: CGFloat(pixels.1))
      }

      static let retina: CGFloat = 2
      private static let wholeCorner = CGFloat(ImagePlacementDocument.inset)
      private static let halfCorner = wholeCorner + 0.5

      private static let wholeSize = CGSize(width: 40, height: 30)
      private static let halfSize = CGSize(width: 33.5, height: 33.5)
      private static let quarterSize = CGSize(width: 33.25, height: 33.5)
      private static let sizeBetweenPixels = CGSize(width: 47.6, height: 41.7)

      static let onWholePoints = BoxOnScreen(
        corner: wholeCorner, size: wholeSize, density: retina, pixels: (80, 60))
      static let onHalfPoints = BoxOnScreen(
        corner: wholeCorner, size: halfSize, density: retina, pixels: (67, 67))
      /// 95.2 x 83.4 pixels.
      static let betweenPixels = BoxOnScreen(
        corner: wholeCorner, size: sizeBetweenPixels, density: retina, pixels: (95, 83))

      private static let retinaScreen = [
        onWholePoints, onHalfPoints, betweenPixels,
        BoxOnScreen(corner: wholeCorner, size: quarterSize, density: retina, pixels: (67, 67)),
        BoxOnScreen(corner: halfCorner, size: wholeSize, density: retina, pixels: (80, 60)),
        BoxOnScreen(corner: halfCorner, size: halfSize, density: retina, pixels: (67, 67)),
        BoxOnScreen(corner: halfCorner, size: quarterSize, density: retina, pixels: (67, 67)),
        BoxOnScreen(corner: halfCorner, size: sizeBetweenPixels, density: retina, pixels: (95, 83)),
      ]

      private static let otherScreens = [
        (density: 1, size: wholeSize, pixels: (40, 30)),
        (1, halfSize, (34, 33)),
        (1, quarterSize, (33, 33)),
        (1, sizeBetweenPixels, (48, 41)),
        (1.5, wholeSize, (60, 45)),
        (1.5, halfSize, (50, 50)),
        (1.5, quarterSize, (50, 50)),
        (1.5, sizeBetweenPixels, (71, 62)),
        (3, wholeSize, (120, 90)),
        (3, halfSize, (101, 100)),
        (3, quarterSize, (100, 100)),
        (3, sizeBetweenPixels, (143, 125)),
      ].map { (density: CGFloat, size: CGSize, pixels: (Int, Int)) in
        BoxOnScreen(corner: wholeCorner, size: size, density: density, pixels: pixels)
      }

      static let all = retinaScreen + otherScreens

      /// In a window, where Core Animation smooths the edge of a layer that ends between two pixels:
      /// each edge is at most half a pixel from its place, and a step of a colour's 255 more.
      func isFilled(by painted: CGRect) -> Bool {
        let reach = 0.5 + 1.0 / 255
        return abs(painted.minX - pixels.minX) <= reach && abs(painted.minY - pixels.minY) <= reach
          && abs(painted.maxX - pixels.maxX) <= reach && abs(painted.maxY - pixels.maxY) <= reach
      }

      var testDescription: String {
        "\(points.width)x\(points.height) from \(points.minX), \(density) pixels a point"
      }
    }

    /// Paints one rectangle of its own and nothing else.
    private final class RedMark: NSView {
      private let mark: CGRect

      init(_ mark: CGRect) {
        self.mark = mark
        super.init(frame: ImagePlacementDocument.pageFrame)
        wantsLayer = true
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { nil }

      override var isFlipped: Bool { true }

      override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext,
          let red = CGColor(
            colorSpace: PlacementBitmap.colourSpace, components: [1, 0, 0, 1])
        else { return }
        context.setFillColor(red)
        context.fill(mark)
      }
    }
  }
#endif
