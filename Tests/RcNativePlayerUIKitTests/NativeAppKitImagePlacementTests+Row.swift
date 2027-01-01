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

    /// The side that decides the scale ends with the box; the free one is cut to whole pixels by
    /// ImageScaling.java:134-232.
    @Test(
      arguments: [
        // As wide and as high as its box.
        (
          BitmapSize(width: 80, height: 20), [.fit, .inside, .fillWidth, .fillHeight],
          CGSize(width: 35, height: 8.75), CGSize(width: 35, height: 9)
        ),
        (
          BitmapSize(width: 20, height: 80), [.fit, .inside, .fillWidth, .fillHeight],
          CGSize(width: 8.75, height: 35), CGSize(width: 9, height: 35)
        ),
        (
          BitmapSize(width: 1, height: 80), [.fit, .fillHeight],
          CGSize(width: 1.75, height: 80), CGSize(width: 1, height: 80)
        ),
        (
          BitmapSize(width: 80, height: 1), [.fit, .fillWidth],
          CGSize(width: 80, height: 1.75), CGSize(width: 80, height: 1)
        ),
        (BitmapSize(width: 60, height: 40), [.fillBounds], CGSize(width: 0.75, height: 80), nil),
        (BitmapSize(width: 60, height: 40), [.fillBounds], CGSize(width: 80, height: 0.75), nil),
      ] as [(BitmapSize, [ImageScale], CGSize, CGSize?)])
    func onlyASideThatFillsItsBoxEndsWithIt(
      bitmap: BitmapSize, scales: [ImageScale], boxSize: CGSize, painted: CGSize?
    ) throws {
      let corner = CGPoint(x: 10, y: 10)

      for scale in scales {
        for output in DensityOutput.allCases {
          let page = try ImageViewPage(
            .init(box: CGRect(origin: corner, size: boxSize), bitmap: bitmap, scale: scale))

          let shown = try output.pixels(of: page.view, density: 1)

          let expected = painted.map { CGRect(origin: corner, size: $0) }
          let bounds = shown.paintedBounds(pixelsPerPoint: 1)
          #expect(bounds?.integral == expected, "\(scale), \(output)")
        }
      }
    }

    private final class PictureRow: NSView {
      override var isFlipped: Bool { true }
    }
  }
#endif
