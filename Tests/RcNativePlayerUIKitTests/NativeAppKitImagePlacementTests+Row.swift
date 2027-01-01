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
      arguments: [CGFloat(100), 160, 200],
      [(.fillBounds, 1), (.fillBounds, 2), (.fit, 1), (.fit, 2)] as [(ImageScale, CGFloat)])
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

        let middle = Int(height / 2 * drawn.density)
        let empty = (0..<Int(rowWidth * drawn.density)).filter { shown.isPage(x: $0, y: middle) }
        #expect(empty.isEmpty, "\(output): \(empty)")
      }
    }

    private final class PictureRow: NSView {
      override var isFlipped: Bool { true }
    }
  }
#endif
