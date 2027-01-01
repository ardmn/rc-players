#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A crop in a parent that is zoomed: a step of the zoom shows the painted picture larger or
  /// smaller, and does not paint it again.
  @MainActor @Suite(.serialized) struct ImageCropZoomTests {
    private typealias ZoomedParent = ImageDrawingDensityTests.ZoomedParent

    /// In and out, and back to the full size in between.
    private static let steps: [CGFloat] = [1.1, 1.25, 1.5, 2, 1.5, 1, 0.75, 0.5, 1]

    /// Core Animation itself asks for another painting when the parent is made smaller.
    @Test(arguments: Scene.all)
    func noStepCloserPaintsTheCrop(scene: Scene) throws {
      let closer: [CGFloat] = [1.1, 1.25, 1.5, 2, 1.5]
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let counts = Self.showing(page, in: scene) { _, zoom in
        page.display()
        let first = page.paintCount
        return [first]
          + closer.map { step in
            zoom(step)
            page.display()
            return page.paintCount
          }
      }

      #expect(counts == Array(repeating: 1, count: 1 + closer.count))
    }

    @Test(arguments: Scene.all)
    func aZoomedCropFillsItsBox(scene: Scene) throws {
      let halfAPixel = 0.5 + PlacementPixels.colourRounding
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let faults = try Self.zoomFaults(of: page, in: scene) { painted, box in
        painted.farthestEdge(from: box)
      }

      withKnownIssue("A crop between two pixels keeps its painted edges when it is zoomed") {
        #expect(faults.filter { $0.distance > halfAPixel } == [])
      } when: {
        scene.isBetweenPixels
      }
      #expect(faults.filter { $0.distance > halfAPixel * max($0.zoom, 1) + halfAPixel } == [])
    }

    /// In whole pixels of the zoomed window (`ImageScaling.java:134-232`).
    @Test(arguments: ImageDrawingDensityTests.ZoomedParent.allCases, [CGFloat(0.5), 2])
    func aCropFirstShownZoomedIsInItsPlace(
      parent: ImageDrawingDensityTests.ZoomedParent, zoomed: CGFloat
    ) throws {
      let halfAPixel = 0.5 + PlacementPixels.colourRounding
      let scene = Scene(
        parent: parent, density: 1, box: CGRect(x: 44, y: 84, width: 33.9, height: 31.9))
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let (painted, box) = try Self.showing(page, in: scene) { screen, zoom in
        zoom(zoomed)
        page.display()
        return (try Self.painted(on: screen), Self.boxOnScreen(of: page, density: scene.density))
      }

      let place = try #require(Self.place(in: box))
      #expect(painted.farthestEdge(from: place) <= halfAPixel, "\(painted), not \(place)")
    }

    /// Painted for the first zoom it is too coarse for a closer one. Painted once for the window, its
    /// edges are as far off as those of a crop that was shown before any zoom.
    @Test(arguments: Scene.all)
    func aCropFirstShownZoomedOutIsPaintedOnceMore(scene: Scene) throws {
      let halfAPixel = 0.5 + PlacementPixels.colourRounding
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let (counts, painted, box) = try Self.showing(page, in: scene) { screen, zoom in
        zoom(0.25)
        page.display()
        let first = page.paintCount
        let closer = [1.5, Self.closest].map { step in
          zoom(step)
          page.display()
          return page.paintCount - first
        }
        // A scroll view that showed the whole page small has it elsewhere when it comes closer.
        page.view.scrollToVisible(page.box)
        return (
          closer, try Self.painted(on: screen), Self.boxOnScreen(of: page, density: scene.density)
        )
      }

      #expect(counts == [1, 1])
      let place = try #require(Self.place(in: box))
      #expect(painted.farthestEdge(from: place) <= halfAPixel * Self.closest + halfAPixel)
    }

    /// The red middle of a white picture, which the box does not cut.
    @Test(arguments: Scene.all)
    func theMiddleOfAZoomedCropIsInItsPlace(scene: Scene) throws {
      let aPixel = 1 + PlacementPixels.colourRounding
      let page = ImageCommandPage(try .withARedMiddle(.landscape), in: scene.box)

      let faults = try Self.zoomFaults(of: page, in: scene) { painted, box in
        // ImageScaling.java:200-209.
        let picture = AndroidXImageScaling.picture(.landscape, in: box.size, .crop)
          .offsetBy(dx: box.minX, dy: box.minY)
        return max(abs(painted.midX - picture.midX), abs(painted.midY - picture.midY))
      }

      withKnownIssue("A crop between two pixels keeps its painted place when it is zoomed") {
        #expect(faults.filter { $0.distance > aPixel } == [])
      } when: {
        scene.isBetweenPixels && scene.density > 1
      }
      #expect(faults.filter { $0.distance > aPixel * max($0.zoom, 1) + aPixel } == [])
    }

    @Test(arguments: Scene.all)
    func aCommandThatChangesNoPixelPaintsNothingInAZoomedParent(scene: Scene) throws {
      let otherCommand = NativeSwiftImageDrawSnapshot.command(
        .crop, source: scene.box, destination: scene.box, scaleFactor: 2)
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let counts = Self.showing(page, in: scene) { _, zoom in
        zoom(Self.closest)
        page.display()
        let first = page.paintCount
        page.show(nil, otherCommand)
        page.display()
        let afterTheCommand = page.paintCount
        page.show(nil, otherCommand, alpha: 0.5)
        page.display()
        return [first, afterTheCommand, page.paintCount]
      }

      #expect(counts == [1, 1, 1])
    }

    /// Another picture and another size, each after a step of the zoom that paints nothing.
    @Test(arguments: Scene.all, [CGFloat(0.5), 2])
    func aChangeInAZoomedParentIsPaintedOnce(scene: Scene, zoomed: CGFloat) throws {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)
      let portrait = try NSImage.ofFiveColours(.portrait)

      let counts = Self.showing(page, in: scene) { _, zoom in
        page.display()
        let first = page.paintCount
        zoom(zoomed)
        page.show(portrait)
        page.display()
        let afterThePicture = page.paintCount
        page.show(in: scene.smallerBox)
        page.display()
        return [first, afterThePicture, page.paintCount]
      }

      #expect(counts == [1, 2, 3])
    }

    @Test(arguments: Scene.all, [CGFloat(0.5), 2])
    func aCropOfANewSizeInAZoomedParentIsInItsPlace(scene: Scene, zoomed: CGFloat) throws {
      let halfAPixel = 0.5 + PlacementPixels.colourRounding
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: scene.box)

      let (painted, box) = try Self.showing(page, in: scene) { screen, zoom in
        page.display()
        zoom(zoomed)
        page.show(in: scene.smallerBox)
        return (
          try Self.painted(on: screen), Self.boxOnScreen(of: page, density: scene.density)
        )
      }

      let place = try #require(Self.place(in: box))
      #expect(painted.farthestEdge(from: place) <= halfAPixel, "\(painted), not \(place)")
    }

    // MARK: - The window

    private struct ZoomFault: Equatable {
      let zoom: CGFloat
      let distance: CGFloat
    }

    /// How far, in pixels of the screen, the crop is from its place at each step of the zoom.
    private static func zoomFaults(
      of page: ImageCommandPage, in scene: Scene,
      distance: (_ painted: CGRect, _ box: CGRect) -> CGFloat
    ) throws -> [ZoomFault] {
      try showing(page, in: scene) { screen, zoom in
        page.display()
        return try steps.map { step in
          zoom(step)
          let box = boxOnScreen(of: page, density: scene.density)
          return ZoomFault(zoom: step, distance: distance(try painted(on: screen), box))
        }
      }
    }

    private static let closest: CGFloat = 2

    /// Runs `body` with the screen that shows `page` in the parent of `scene`, and with what zooms
    /// that parent.
    private static func showing<Result>(
      _ page: ImageCommandPage, in scene: Scene,
      _ body: (_ screen: NSView, _ zoom: (CGFloat) -> Void) throws -> Result
    ) rethrows -> Result {
      let root = scene.parent.root(around: page.view)
      return try DensityWindow.showing(root, density: scene.density) { screen in
        try body(screen) { scene.parent.zoom(root, to: $0) }
      }
    }

    /// The box of the picture in pixels of the screen from its top left, by AppKit's own geometry.
    private static func boxOnScreen(of page: ImageCommandPage, density: CGFloat) -> CGRect {
      guard let root = page.view.window?.contentView?.subviews.first else { return .null }
      var box = page.view.convert(page.box, to: root)
      if !root.isFlipped { box.origin.y = root.bounds.maxY - box.maxY }
      // A zoom of the bounds changes the points that `root` counts in.
      return box.scaled(by: density * root.frame.width / root.bounds.width)
    }

    /// What `ImageScaling` shows of the picture in a box given in pixels of the screen.
    private static func place(in box: CGRect) -> CGRect? {
      ImagePlace(.landscape, in: box, .crop, density: 1).visiblePicture
    }

    private static func painted(on screen: NSView) throws -> CGRect {
      try #require(
        ImageDrawingOutput.layer.pixels(of: screen).paintedBounds(pixelsPerPoint: 1))
    }
  }

  // MARK: - The rows

  extension ImageCropZoomTests {
    struct Scene: CustomTestStringConvertible {
      let parent: ImageDrawingDensityTests.ZoomedParent
      let density: CGFloat
      let box: CGRect

      /// Twice as large, each is still within the page, about the centre and from the lower left.
      private static let boxes = [
        CGRect(x: 44, y: 84, width: 32, height: 32),
        CGRect(x: 44.25, y: 84.75, width: 30, height: 31),
      ]

      static let all = ImageDrawingDensityTests.ZoomedParent.allCases.flatMap { parent in
        [CGFloat(1), 2].flatMap { density in
          boxes.map { Scene(parent: parent, density: density, box: $0) }
        }
      }

      var isBetweenPixels: Bool { box != box.integral }

      var smallerBox: CGRect {
        CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height - 10)
      }

      var testDescription: String {
        "\(parent), \(density) pixels a point, \(box.width)x\(box.height) from \(box.minX)"
      }
    }
  }
#endif
