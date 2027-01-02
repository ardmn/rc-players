#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// Pictures side by side in boxes whose edges are between two pixels.
  extension NativeAppKitImagePlacementTests {
    /// As three of `Image.resizable()` in an `HStack` without spacing: SwiftUI leaves no line of the
    /// background between them.
    @Test(
      arguments: [CGFloat(100), 140, 160],
      [(.fillBounds, 1), (.fillBounds, 2), (.fit, 1), (.fit, 2)]
        as [(ImageScale, CGFloat)])
    func picturesThatShareAnEdgeLeaveNoLineBetweenThem(
      rowWidth: CGFloat, drawn: (scale: ImageScale, density: CGFloat)
    ) throws {
      let (count, height) = (3, CGFloat(50))
      let image = try NSImage.ofFiveColours(.landscape)
      let width = rowWidth / CGFloat(count)

      for output in DensityOutput.allCases {
        let row = PictureRow()
        for index in 0..<count {
          let picture = NativeMacImageView(image: image, draw: drawCommand(drawn.scale), alpha: 1)
          row.addSubview(picture)
          picture.place(in: CGRect(x: CGFloat(index) * width, y: 0, width: width, height: height))
        }

        let shown = try output.pixels(of: row, density: drawn.density)

        try #require(shown.width >= Int(rowWidth * drawn.density))
        let middle = Int(height / 2 * drawn.density)
        let empty = (0..<Int(rowWidth * drawn.density)).filter { shown.isPage(x: $0, y: middle) }
        #expect(empty.isEmpty, "\(output): \(empty)")
      }
    }

    /// The boxes have whole points, and the bitmap a pixel more than its page has points: 512.25
    /// pixels across and 1.0005 down for each.
    @Test(arguments: [ImageScale.fit, .inside, .fillHeight, .fillWidth, .fillBounds])
    func picturesOfTheProportionOfTheirBoxLeaveNoLine(scale: ImageScale) throws {
      let boxSize = CGSize(width: 512, height: 1)
      let page = CGSize(width: 2048, height: 100)
      let image = try NSImage.ofFiveColours(BitmapSize(width: 1024, height: 2))
      let row = PictureRow(frame: CGRect(origin: .zero, size: page))
      let count = 3
      for index in 0..<count {
        let picture = NativeMacImageView(image: image, draw: drawCommand(scale), alpha: 1)
        row.addSubview(picture)
        let corner = CGPoint(x: CGFloat(index) * boxSize.width, y: 0)
        picture.place(in: CGRect(origin: corner, size: boxSize))
      }

      // The window gives its size to the view in it: the page has another one.
      let content = NSView()
      content.addSubview(row)
      let shown = try PlacementWindow.showing(content) {
        try DensityDrawing(
          of: row, pixelsWide: Int(page.width) + 1, pixelsHigh: Int(page.height)
        ).pixels
      }

      let empty = (0..<Int(boxSize.width) * count).filter { shown.isPage(x: $0, y: 0) }
      #expect(empty.isEmpty, "\(empty)")
    }

    /// The proportions differ by the last digits of a `Float`, which a density may round away.
    @Test(arguments: [true, false])
    func thePixelsOfABitmapDoNotDecideWhichSideFillsItsBox(isAcross: Bool) throws {
      let length: CGFloat = 128
      let depth: CGFloat = 1.998046875
      let scene = ImageViewPage.Content(
        box: isAcross
          ? CGRect(x: 0, y: 0, width: length, height: depth)
          : CGRect(x: 0, y: 0, width: depth, height: length),
        bitmap: isAcross
          ? BitmapSize(width: 1025, height: 16) : BitmapSize(width: 16, height: 1025),
        scale: .fit)
      let page = try ImageViewPage(scene)

      let wrong = try PlacementWindow.showing(page.view) {
        let points = Int(page.view.bounds.width)
        return try (points...2 * points).filter { pixels in
          let density = CGFloat(pixels) / CGFloat(points)
          let shown = try DensityDrawing(of: page.view, pixelsWide: pixels, pixelsHigh: pixels)
            .pixels
          // Colours mixed across two columns look like a share of the page.
          let painted = try #require(shown.paintedBounds(pixelsPerPoint: 1)?.integral)
          // The place that the other tests of this target work out.
          let worked = ImagePlace(scene.bitmap, in: scene.box, scene.scale, density: density)
            .reachingTheEdges(scaledBy: scene.scale, ofBoxInPoints: scene.box.size)
            .onWholePixels.picture
          return [painted, worked].contains {
            (isAcross ? $0.width : $0.height) != (length * density).rounded()
          }
        }
      }

      #expect(wrong.isEmpty, "\(wrong)")
    }

    /// The side that decides the scale ends with the box; the free one, and a picture of its own
    /// size, are in the whole pixels of ImageScaling.java:134-232.
    @Test(arguments: PictureInABox.all)
    func onlyASideThatFillsItsBoxEndsWithIt(scene: PictureInABox) throws {
      let corner = CGPoint(x: 10, y: 10)
      let place = scene.place?.offsetBy(dx: corner.x, dy: corner.y)

      for scale in scene.scales {
        for output in DensityOutput.allCases {
          let box = CGRect(origin: corner, size: scene.boxSize)
          let page = try ImageViewPage(.init(box: box, bitmap: scene.bitmap, scale: scale))

          let shown = try output.pixels(of: page.view, density: 1)

          let painted = shown.paintedBounds(pixelsPerPoint: 1)?.integral
          #expect(painted == place, "\(scale), \(output)")
        }
      }
    }

    /// The places that the other tests of this target work out.
    @Test(arguments: PictureInABox.all)
    func theExpectedPlaceOfAPictureIsTheWrittenOne(scene: PictureInABox) {
      let box = CGRect(origin: .zero, size: scene.boxSize)

      for scale in scene.scales {
        let expected = ImagePlace(scene.bitmap, in: box, scale, pixelsPerPoint: 1)
          .reachingTheEdges(scaledBy: scale, ofBoxInPoints: box.size).onWholePixels

        #expect(expected.visiblePicture == scene.place, "\(scale)")
      }
    }

    /// A picture, and its place from the corner of its box; nil when it has no pixel.
    struct PictureInABox: CustomTestStringConvertible {
      let bitmap: BitmapSize
      let scales: [ImageScale]
      let boxSize: CGSize
      let place: CGRect?

      private init(_ bitmap: BitmapSize, _ scales: [ImageScale], in box: CGSize, at place: CGRect?)
      {
        (self.bitmap, self.scales, boxSize, self.place) = (bitmap, scales, box, place)
      }

      private static let scenesAcross = [
        // As wide and as high as its box.
        PictureInABox(
          BitmapSize(width: 80, height: 20), [.fit, .inside, .fillWidth, .fillHeight],
          in: CGSize(width: 35, height: 8.75), at: CGRect(x: 0, y: 0, width: 35, height: 9)),
        // Of the proportion of its box, but for the last digits of a `Float`.
        PictureInABox(
          BitmapSize(width: 80, height: 20), [.fit, .inside],
          in: CGSize(width: 35.00001, height: 8.75), at: CGRect(x: 0, y: 0, width: 35, height: 9)),
        PictureInABox(
          BitmapSize(width: 1025, height: 16), [.fit, .inside],
          in: CGSize(width: 128, height: 1.998046875), at: CGRect(x: 0, y: 0, width: 128, height: 2)
        ),
        // Nearly of the proportion of its box: 75.999 rows, and 139.99 columns from a cut row.
        PictureInABox(
          BitmapSize(width: 1216, height: 915), [.fit, .inside, .fillWidth],
          in: CGSize(width: 101, height: 76), at: CGRect(x: 0, y: 0, width: 101, height: 75)),
        PictureInABox(
          BitmapSize(width: 160, height: 2), [.fit, .inside, .fillHeight],
          in: CGSize(width: 140.01, height: 1.75), at: CGRect(x: 30, y: 0, width: 80, height: 2)),
        // Its free side is as long as the whole pixels of the box.
        PictureInABox(
          BitmapSize(width: 80, height: 1), [.fit, .fillWidth],
          in: CGSize(width: 80, height: 1.75), at: CGRect(x: 0, y: 0, width: 80, height: 1)),
        // Of its own size.
        PictureInABox(
          BitmapSize(width: 60, height: 40), [.inside],
          in: CGSize(width: 60.75, height: 90), at: CGRect(x: 0, y: 25, width: 60, height: 40)),
        PictureInABox(
          BitmapSize(width: 60, height: 40), [.fillBounds],
          in: CGSize(width: 0.75, height: 80), at: nil),
      ]

      static let all = scenesAcross + scenesAcross.map(\.turned)

      private var turned: PictureInABox {
        PictureInABox(
          BitmapSize(width: bitmap.height, height: bitmap.width),
          scales.map { [.fillWidth: .fillHeight, .fillHeight: .fillWidth][$0] ?? $0 },
          in: CGSize(width: boxSize.height, height: boxSize.width),
          at: place.map { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) })
      }

      var testDescription: String { "\(bitmap) in \(boxSize)" }
    }

    private final class PictureRow: NSView {
      override var isFlipped: Bool { true }
    }
  }
#endif
