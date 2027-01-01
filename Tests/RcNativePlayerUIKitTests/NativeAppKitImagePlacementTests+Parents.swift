#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// A picture in a parent that is zoomed, hidden or exchanged for another.
  extension NativeAppKitImagePlacementTests {
    /// One row high, which half as large is none: a crop is painted for the pixels of the zoomed
    /// window, and `ImageScaling.java:189-209` counts in whole numbers.
    private static let cropOfOneRow = ImageViewPage.Content(
      box: CGRect(x: 40, y: 60, width: 80, height: 1), bitmap: BitmapSize(width: 80, height: 1),
      scale: .crop)

    @Test(arguments: ImageDrawingDensityTests.ZoomedParent.allCases)
    func aCropWithoutAPixelOfAZoomedOutWindowIsNotPainted(
      parent: ImageDrawingDensityTests.ZoomedParent
    ) throws {
      let atFullSize = try ImageViewPage(Self.cropOfOneRow)
      let zoomedOut = try ImageViewPage(Self.cropOfOneRow)

      let painted = try [(atFullSize, CGFloat(1)), (zoomedOut, 0.5)].map { page, zoom in
        let root = parent.root(around: page.view)
        return try PlacementWindow.showing(root) {
          parent.zoom(root, to: zoom)
          return try ImageDrawingOutput.layer.pixels(of: root).paintedBounds(pixelsPerPoint: 1)
        }
      }

      #expect(painted[0]?.height == 1)
      #expect(painted[1] == nil)
    }

    /// Drawing the same picture again changes nothing.
    @Test(arguments: ImageDrawingDensityTests.ZoomedParent.allCases)
    func aCropWithoutAPixelStaysAwayWhenItIsDrawnAgain(
      parent: ImageDrawingDensityTests.ZoomedParent
    ) throws {
      let page = try ImageViewPage(Self.cropOfOneRow)
      let root = parent.root(around: page.view)

      let painted = try PlacementWindow.showing(root) {
        parent.zoom(root, to: 0.5)
        return try (1...3).map { _ in
          page.imageView.needsDisplay = true
          return try ImageDrawingOutput.layer.pixels(of: root).paintedBounds(pixelsPerPoint: 1)
        }
      }

      #expect(painted == [nil, nil, nil])
    }

    /// 33 points wide it is 1.2 high, one row. AndroidX knows nothing of a parent's zoom, so the row
    /// only gets smaller with everything else.
    @Test(arguments: ImageDrawingDensityTests.ZoomedParent.allCases)
    func aPictureOfOneRowStaysInAZoomedOutParent(
      parent: ImageDrawingDensityTests.ZoomedParent
    ) throws {
      let page = try ImageViewPage(
        ImageViewPage.Content(
          box: CGRect(x: 60, y: 60, width: 33, height: 45),
          bitmap: BitmapSize(width: 200, height: 7), scale: .fit))
      let root = parent.root(around: page.view)

      let painted = try PlacementWindow.showing(root) {
        parent.zoom(root, to: 0.5)
        return try ImageDrawingOutput.layer.pixels(of: root).paintedBounds(pixelsPerPoint: 1)
      }

      #expect(painted != nil)
    }

    /// A host can draw the layers of a player that stands in a hidden parent.
    @Test(arguments: ImageScale.allCases)
    func aPictureInAHiddenParentShowsWhenItsLayersAreDrawn(scale: ImageScale) throws {
      let content = ImageViewPage.Content(
        box: CGRect(x: 0, y: 0, width: 60, height: 40), bitmap: .landscape, scale: scale)
      let page = try ImageViewPage(content)
      let root = NSView(frame: ImagePlacementDocument.pageFrame)
      let parent = NSView(frame: root.frame)
      page.view.frame = root.frame
      parent.isHidden = true
      root.addSubview(parent)
      parent.addSubview(page.view)

      let shown = try PlacementWindow.showing(root) {
        // A window that is never on a screen gives its views their layers only here.
        CATransaction.flush()
        return try ImageDrawingOutput.pixels(ofLayersWithoutWindow: page.view)
      }

      #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil)
    }

    /// 33 by 45 points give a picture of 33 by 24.75, which AndroidX cuts to 24 at any zoom of a
    /// parent: it counts in the units of the document (`ImageScaling.java:189-209`).
    @Test(arguments: ImageDrawingDensityTests.ZoomedParent.allCases, [CGFloat(0.25), 0.5, 1.5, 3])
    func aZoomLeavesAPictureInItsPlace(
      parent: ImageDrawingDensityTests.ZoomedParent, zoomed: CGFloat
    ) throws {
      let (width, height) = (CGFloat(33), CGFloat(45))
      let page = try ImageViewPage(
        ImageViewPage.Content(
          box: CGRect(x: 60, y: 60, width: width, height: height),
          bitmap: BitmapSize(width: 128, height: 96), scale: .fit))
      let root = parent.root(around: page.view)

      try PlacementWindow.showing(root) {
        for zoom in [1, zoomed, 1] {
          parent.zoom(root, to: zoom)

          #expect(page.imageView.frame == CGRect(x: 60, y: 70, width: width, height: 24))
        }
      }
    }

    /// AppKit tells a view nothing about a move between two parents of one window.
    @Test(arguments: ImageScale.allCases.filter { $0 != .crop })
    func aPictureMovedOutOfAZoomedParentIsInItsPlace(scale: ImageScale) throws {
      let content = ImageViewPage.Content(
        box: CGRect(x: 10, y: 10, width: 90, height: 70), bitmap: .landscape, scale: scale)
      let page = try ImageViewPage(content)
      let root = NSView(frame: ImagePlacementDocument.pageFrame)
      let zoomed = ImageDrawingDensityTests.ZoomedParent.boundsOfAView.root(around: page.view)
      root.addSubview(zoomed)

      let shown = try PlacementWindow.showing(root) {
        ImageDrawingDensityTests.ZoomedParent.boundsOfAView.zoom(zoomed, to: 0.1)
        root.addSubview(page.view)
        root.layoutSubtreeIfNeeded()
        return try ImageDrawingOutput.layer.pixels(of: root)
      }

      #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil)
    }
  }
#endif
