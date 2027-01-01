#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// The edges of a crop in a window, where its box begins or ends between two pixels.
  @MainActor @Suite(.serialized) struct ImageCropEdgeTests {
    private nonisolated static let densities: [CGFloat] = [1, 1.5, 2, 3]

    @Test(arguments: PixelBox.betweenPixels, densities)
    func anEdgeIsAsStrongAsTheShareOfThePixelThatIsCovered(
      box: PixelBox, density: CGFloat
    ) throws {
      for bitmap in Bitmap.allCases {
        let distance = try Self.distanceOfNewCrop(of: bitmap, in: box, density: density)

        withKnownIssue("macOS 26 smooths a cut edge of a picture of its own size twice") {
          #expect(distance <= PlacementPixels.colourRounding, "\(bitmap)")
        } when: {
          bitmap == .asLargeAsTheBox && Self.isSmoothedTwice(in: box, density: density)
        }
        #expect(distance <= Self.distanceOfAnEdgeSmoothedTwice, "\(bitmap)")
      }
    }

    /// An edge of `share` smoothed twice shows `share * share`, which is a quarter less at most.
    private static let distanceOfAnEdgeSmoothedTwice = 0.25 + PlacementPixels.colourRounding

    /// How far, in pixels, the farthest edge of a crop is from where it belongs.
    private static func distanceOfNewCrop(
      of bitmap: Bitmap, in box: PixelBox, density: CGFloat
    ) throws -> CGFloat {
      let size = bitmap.size(for: box)
      let page = ImageCommandPage(try .ofFiveColours(size), in: box.points(density: density))
      let shown = try DensityOutput.window.pixels(of: page.view, density: density)
      let painted = try #require(shown.paintedBounds(pixelsPerPoint: 1))
      return painted.farthestEdge(from: box.cropOnWholePixels(of: size))
    }

    /// Only at densities that no screen of a Mac has: its windows have 1 or 2 pixels a point.
    private static func isSmoothedTwice(in box: PixelBox, density: CGFloat) -> Bool {
      if #available(macOS 27, *) { return false }
      let crop = box.cropOnWholePixels(of: Bitmap.asLargeAsTheBox.size(for: box))
      return ![1, 2].contains(density) && crop != crop.integral
    }

    @Test(arguments: densities)
    func theEdgesFollowABoxOfAnotherSize(density: CGFloat) throws {
      let distances = try Self.distancesOfEdges(in: PixelBox.ofManySizes, density: density)

      #expect(distances.filter { $0 > PlacementPixels.colourRounding } == [])
    }

    @Test(arguments: densities)
    func theEdgesFollowABoxOfTheSameSize(density: CGFloat) throws {
      let distances = try Self.distancesOfEdges(in: PixelBox.ofOneSize, density: density)

      withKnownIssue("A crop that only moves is not painted for its new part of a pixel") {
        #expect(distances.filter { $0 > PlacementPixels.colourRounding } == [])
      }
      #expect(distances.filter { $0 > Self.distanceOfAnEdgeSmoothedTwice } == [])
    }

    /// How far, in pixels, the farthest edge of a crop is from each box it is shown in by turns.
    private static func distancesOfEdges(
      in boxes: [PixelBox], density: CGFloat
    ) throws -> [CGFloat] {
      let first = try #require(boxes.first)
      let page = ImageCommandPage(
        try .ofFiveColours(.landscape), in: first.points(density: density))

      return try DensityWindow.showing(page.view, density: density) { screen in
        try boxes.map { box in
          page.show(in: box.points(density: density))
          let shown = try ImageDrawingOutput.layer.pixels(of: screen)
          let painted = try #require(shown.paintedBounds(pixelsPerPoint: 1))
          return painted.farthestEdge(from: box.cropOnWholePixels(of: .landscape))
        }
      }
    }

    // MARK: - The comparison itself

    /// Core Animation smooths the edge of a layer of one colour once, at every density.
    @Test(arguments: PixelBox.betweenPixels, densities)
    func aLayerOfOneColourHasTheEdgesOfItsBox(box: PixelBox, density: CGFloat) throws {
      let page = NSView(frame: ImagePlacementDocument.pageFrame)
      page.wantsLayer = true
      let layer = CALayer()
      layer.backgroundColor = CGColor(
        colorSpace: PlacementBitmap.colourSpace, components: [1, 0, 0, 1])
      let points = box.points(density: density)
      layer.frame = CGRect(
        x: points.minX, y: page.frame.height - points.maxY, width: points.width,
        height: points.height)
      page.layer?.addSublayer(layer)

      let shown = try DensityOutput.window.pixels(of: page, density: density)

      #expect(Self.difference(of: shown, from: box.pixels) == nil)
    }

    /// Smoothed twice, a pixel shows the square of its share: 9/16 for 3/4 and 1/16 for 1/4.
    @Test(arguments: PixelBox.betweenPixels)
    func edgesThatAreSmoothedTwiceAreFoundOut(box: PixelBox) throws {
      let once = try Self.page(with: box.pixels, smoothedTwice: false)
      let twice = try Self.page(with: box.pixels, smoothedTwice: true)

      #expect(Self.difference(of: once, from: box.pixels) == nil)
      #expect(Self.difference(of: twice, from: box.pixels) != nil)
    }

    private static func page(with box: CGRect, smoothedTwice: Bool) throws -> PlacementPixels {
      let side = ImagePlacementDocument.side
      return try PlacementPixels(width: side, height: side) { context in
        // Quartz counts from the bottom, the boxes from the top.
        context.translateBy(x: 0, y: CGFloat(side))
        context.scaleBy(x: 1, y: -1)
        for y in 0..<side {
          for x in 0..<side {
            let pixel = CGRect(x: x, y: y, width: 1, height: 1)
            let covered = pixel.intersection(box)
            guard !covered.isEmpty else { continue }
            let share = covered.width * covered.height
            context.setFillColor(
              red: 1, green: 0, blue: 0, alpha: smoothedTwice ? share * share : share)
            context.fill(pixel)
          }
        }
      }
    }

    private static func difference(of page: PlacementPixels, from box: CGRect) -> String? {
      guard let painted = page.paintedBounds(pixelsPerPoint: 1) else { return "nothing is painted" }
      guard painted.farthestEdge(from: box) > PlacementPixels.colourRounding else { return nil }
      return "\(painted.edges) is painted, not \(box.edges)"
    }
  }

  // MARK: - The rows

  extension ImageCropEdgeTests {
    enum Bitmap: CaseIterable {
      case larger, asLargeAsTheBox, smaller

      func size(for box: PixelBox) -> BitmapSize {
        switch self {
        case .larger: BitmapSize(width: 120, height: 60)
        case .asLargeAsTheBox:
          BitmapSize(width: Int(box.pixels.width), height: Int(box.pixels.height))
        case .smaller: BitmapSize(width: 20, height: 20)
        }
      }
    }

    /// A box in pixels of the screen. Each edge is a multiple of 3/4, so that at 1.5 and at 3 pixels
    /// a point it is an exact number of points too. Half a pixel is left out: it is a tie.
    struct PixelBox: CustomTestStringConvertible, CustomStringConvertible {
      let description: String
      let pixels: CGRect

      private init(
        _ description: String, from start: (x: CGFloat, y: CGFloat),
        to end: (x: CGFloat, y: CGFloat)
      ) {
        self.description = description
        pixels = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
      }

      private static let whole = PixelBox("on whole pixels", from: (18, 18), to: (60, 51))
      private static let quarter = PixelBox(
        "a quarter further", from: (20.25, 20.25), to: (62.25, 53.25))
      private static let threeQuarters = PixelBox(
        "three quarters further", from: (18.75, 18.75), to: (60.75, 51.75))
      private static let both = PixelBox(
        "a quarter to the right, three down", from: (20.25, 18.75), to: (62.25, 51.75))

      static let ofFractionalSizes = [
        PixelBox("begins at a quarter", from: (20.25, 20.25), to: (60, 48)),
        PixelBox("begins at three quarters", from: (18.75, 18.75), to: (60, 48)),
        PixelBox("ends at a quarter", from: (18, 18), to: (59.25, 47.25)),
        PixelBox("ends at three quarters", from: (18, 18), to: (60.75, 48.75)),
      ]

      /// Each of these begins and ends between two pixels.
      static let ofWholeSizes = [quarter, threeQuarters, both]
      static let betweenPixels = ofWholeSizes + ofFractionalSizes
      static let ofOneSize = [whole, quarter, threeQuarters, both, whole]
      static let ofManySizes = [
        whole, ofFractionalSizes[0], quarter, ofFractionalSizes[2], both, ofFractionalSizes[3],
        whole,
      ]

      func points(density: CGFloat) -> CGRect { pixels.scaled(by: 1 / density) }

      /// What the box shows of a picture whose corner is on the nearest whole pixel.
      func cropOnWholePixels(of bitmap: BitmapSize) -> CGRect {
        AndroidXImageScaling.picture(bitmap, in: pixels.size, .crop)
          .offsetBy(dx: pixels.minX.rounded(), dy: pixels.minY.rounded())
          .intersection(pixels)
      }

      var testDescription: String { description }
    }
  }

  extension CGRect {
    fileprivate var edges: String { "(\(minX), \(minY)) to (\(maxX), \(maxY))" }
  }
#endif
