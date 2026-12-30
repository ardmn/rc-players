#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// A picture where a point is not one or two whole pixels, and in a turned or zoomed parent.
  @MainActor @Suite(.serialized) struct ImageDrawingDensityTests {
    @Test(arguments: Scene.ofEveryScale)
    func aPictureKeepsItsProportionAtEveryDensity(scene: Scene) throws {
      let differences = try Self.differencesInBitmaps(of: scene)
      #expect(differences == [])
    }

    /// Its box has whole pixels at each of these densities, and ImageScaling.java works in them.
    @Test(arguments: [ImageScale.fit, .crop, .fillBounds, .fillWidth, .fillHeight])
    func aReducedPictureFillsWholePixels(scale: ImageScale) throws {
      let scene = Scene(.landscape, scale, in: CGRect(x: 20, y: 20, width: 100, height: 80))
      let page = try ImageViewPage(scene.content)

      // Each makes whole pixels of 20, 80 and 100 points.
      let reducingDensities: [CGFloat] = [1 / 4, 1 / 2, 3 / 4, 4 / 5]
      for density in reducingDensities {
        let drawing = try PlacementWindow.showing(page.view) {
          try DensityDrawing(of: page.view, density: density)
        }

        let expected = scene.place(density: density).visiblePicture
        #expect(
          drawing.pixels.paintedBounds(pixelsPerPoint: 1) == expected,
          "\(density) pixels a point")
      }
    }

    @Test(arguments: Scene.ofThinAndSmallPictures)
    func aThinOrSmallPictureDoesNotVanish(scene: Scene) throws {
      let differences = try Self.differencesInBitmaps(of: scene)
      #expect(differences == [])
    }

    @Test(arguments: Scene.ofThinAndSmallPictures + Scene.ofCutPictures)
    func aWindowOfOneAndAHalfPixelsAPointShowsThePictureInItsPlace(scene: Scene) throws {
      let density: CGFloat = 1.5
      let page = try ImageViewPage(scene.content)
      let shown = try DensityDrawing.window(showing: page.view, density: density)

      #expect(Self.difference(of: shown, from: scene.place(density: density)) == nil)
    }

    @Test(arguments: Turn.allCases, [CGFloat(0), 44, 90])
    func aTurnedParentShowsTheWholeLine(turn: Turn, degrees: CGFloat) throws {
      for line in Scene.lines {
        let page = try ImageViewPage(line.content)

        let areas = try PlacementWindow.showing(turn.root(turning: page.view, by: degrees)) {
          try Self.densitiesOfTurnedParents.map { density in
            (density, try DensityDrawing(of: page.view.superview, density: density).paintedArea)
          }
        }

        for (density, area) in areas {
          let expected = Self.areas(around: line.place(density: density).picture)
          #expect(expected.contains(area), "\(line.scale), \(density) pixels a point")
        }
      }
    }

    @Test(arguments: ZoomedParent.allCases, [ImageDrawingOutput.layer, .bitmap])
    func aCropDrawnZoomedOutFillsItsBoxAtFullSize(
      parent: ZoomedParent, output: ImageDrawingOutput
    ) throws {
      for scene in Scene.croppedInAZoomedParent {
        for scale in Self.scalesOfZoomedParents {
          let root = parent.root(around: try ImageViewPage(scene.content).view)

          let (zoomedOut, atFullSize) = try PlacementWindow.showing(root) {
            parent.zoom(root, to: scale)
            let zoomedOut = try output.pixels(of: root)
            parent.zoom(root, to: 1)
            return (zoomedOut, try output.pixels(of: root))
          }

          let row = Comment("\(scene.testDescription), zoomed to \(scale)")
          #expect(zoomedOut.paintedBounds(pixelsPerPoint: 1) != nil, row)
          #expect(atFullSize.paintedBounds(pixelsPerPoint: 1) == scene.box, row)
          #expect(Self.difference(of: atFullSize, from: scene.place(density: 1)) == nil, row)
        }
      }
    }
  }

  // MARK: - The comparison

  extension ImageDrawingDensityTests {
    private static let densities: [CGFloat] = [0.25, 0.5, 0.75, 1.25, 1.5, 2.5]
    private static let scalesOfZoomedParents: [CGFloat] = [0.25, 0.5]
    private static let densitiesOfTurnedParents: [CGFloat] = [0.5, 1, 1.5, 2, 2.5]
    /// A place is cut to whole pixels. Below density 1 a pixel is also more than a point.
    private static let pixelOfTheCut: CGFloat = 1

    private static func differencesInBitmaps(of scene: Scene) throws -> [String] {
      let page = try ImageViewPage(scene.content)
      return try PlacementWindow.showing(page.view) {
        try densities.compactMap { density in
          let drawing = try DensityDrawing(of: page.view, density: density)
          return difference(of: drawing.pixels, from: scene.place(density: density))
            .map { "\(density) pixels a point: \($0)" }
        }
      }
    }

    /// How the painted edges and the parts of the picture differ from `place`, which is in pixels.
    private static func difference(of page: PlacementPixels, from place: ImagePlace) -> String? {
      guard let expected = place.visiblePicture else { return "the row expects no picture" }
      guard let painted = page.paintedBounds(pixelsPerPoint: 1) else {
        return "nothing is painted, expected \(expected)"
      }
      let edges = [
        painted.minX - expected.minX, painted.minY - expected.minY,
        painted.maxX - expected.maxX, painted.maxY - expected.maxY,
      ]
      guard edges.allSatisfy({ abs($0) <= pixelOfTheCut }) else {
        return "\(painted) is painted, expected \(expected)"
      }
      let part = page.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: pixelOfTheCut)
      return part.wrong == 0 ? nil : "wrong part of the picture: \(part.wrong) px"
    }

    /// Half a pixel more or less along the edge, and half of the area at least.
    private static func areas(around picture: CGRect) -> ClosedRange<CGFloat> {
      let area = picture.width * picture.height
      let halfAPixelAlongTheEdge = picture.width + picture.height
      return max(area / 2, area - halfAPixelAlongTheEdge)...(area + halfAPixelAlongTheEdge)
    }
  }

  /// A view drawn into a bitmap of any number of pixels a point.
  @MainActor private struct DensityDrawing {
    let pixels: PlacementPixels
    let paintedArea: CGFloat  // In pixels, each counted by its alpha.

    init(of drawnView: NSView?, density: CGFloat) throws {
      let view = try #require(drawnView)
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * density),
          pixelsHigh: Int(view.bounds.height * density), bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0))
      bitmap.size = view.bounds.size
      view.cacheDisplay(in: view.bounds, to: bitmap)

      pixels = try PlacementPixels(#require(bitmap.cgImage), edgeSmoothing: .none)
      paintedArea = (0..<bitmap.pixelsHigh).reduce(0) { area, y in
        (0..<bitmap.pixelsWide).reduce(area) { area, x in
          area + (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0)
        }
      }
    }

    /// What a window of `density` pixels a point shows: its layers, composed that much larger.
    static func window(showing page: NSView, density: CGFloat) throws -> PlacementPixels {
      page.frame = ImageDrawingDensityTests.pageFrame
      let screen = NSView(
        frame: page.frame.applying(CGAffineTransform(scaleX: density, y: density)))
      screen.wantsLayer = true
      screen.addSubview(page)
      let window = OffscreenWindow(contentSize: screen.frame.size, pixelsPerPoint: density)
      window.contentView = screen
      defer {
        window.contentView = nil
        window.close()
        CATransaction.flush()
      }
      screen.layer?.sublayerTransform = CATransform3DMakeScale(density, density, 1)
      return try ImageDrawingOutput.layer.pixels(of: screen)
    }
  }

  // MARK: - The rows

  extension ImageDrawingDensityTests {
    fileprivate static let pageFrame = CGRect(
      x: 0, y: 0, width: ImagePlacementDocument.side, height: ImagePlacementDocument.side)

    struct Scene: CustomTestStringConvertible {
      let bitmap: BitmapSize
      let scale: ImageScale
      let box: CGRect

      init(_ bitmap: BitmapSize, _ scale: ImageScale, in box: CGRect) {
        self.bitmap = bitmap
        self.scale = scale
        self.box = box
      }

      /// In a box from the inset of the page, a whole number of pixels at every density.
      init(_ bitmap: BitmapSize, _ scale: ImageScale, in size: ContentSize) {
        let inset = ImagePlacementDocument.inset
        self.init(
          bitmap, scale, in: CGRect(x: inset, y: inset, width: size.width, height: size.height))
      }

      static let ofEveryScale = ImageScale.allCases.filter { $0 != .fixedScale }.flatMap { scale in
        [BitmapSize.landscape, .portrait, .odd].flatMap { bitmap in
          [ContentSize.square, .tall, .small].map { Scene(bitmap, scale, in: $0) }
        }
      }

      private static let upright = BitmapSize(width: 1, height: 64)
      private static let short = BitmapSize(width: 1, height: 8)
      private static let narrow = ContentSize(width: 10, height: 100)

      static let ofThinAndSmallPictures = [
        Scene(upright, .fillBounds, in: .square),
        Scene(BitmapSize(width: 64, height: 1), .fillBounds, in: .square),
        Scene(upright, .crop, in: .square),
        Scene(BitmapSize(width: 3, height: 2), .fit, in: .square),
        Scene(short, .fit, in: narrow),
        Scene(short, .fillBounds, in: narrow),
      ]

      static let ofCutPictures = [
        Scene(.landscape, .crop, in: .square), Scene(.odd, .none, in: .small),
      ]

      static let lines = [ImageScale.none, .inside, .fixedScale, .fit].map {
        Scene(.line, $0, in: CGRect(x: 30, y: 30, width: 100, height: 100))
      }

      static let croppedInAZoomedParent = [BitmapSize(width: 160, height: 160), .landscape].map {
        Scene($0, .crop, in: CGRect(x: 10, y: 10, width: 80, height: 80))
      }

      var testDescription: String { "\(bitmap) \(scale) in \(box.width)x\(box.height)" }

      var content: ImageViewPage.Content {
        ImageViewPage.Content(box: box, bitmap: bitmap, scale: scale)
      }

      func place(density: CGFloat) -> ImagePlace {
        ImagePlace(bitmap, in: box, scale, density: density)
      }
    }

    /// How a parent is turned about the centre of the page.
    enum Turn: CaseIterable {
      case frame, bounds

      @MainActor func root(turning page: NSView, by degrees: CGFloat) -> NSView {
        let root = NSView(frame: pageFrame)
        page.frame = pageFrame
        root.addSubview(page)
        switch self {
        case .frame: page.frameCenterRotation = degrees
        case .bounds:
          page.translateOrigin(to: CGPoint(x: pageFrame.midX, y: pageFrame.midY))
          page.rotate(byDegrees: degrees)
          page.translateOrigin(to: CGPoint(x: -pageFrame.midX, y: -pageFrame.midY))
        }
        return root
      }
    }

    enum ZoomedParent: CaseIterable {
      case scrollView, boundsOfAView

      @MainActor func root(around page: NSView) -> NSView {
        page.frame = pageFrame
        switch self {
        case .scrollView:
          let scrollView = NSScrollView(frame: page.frame)
          scrollView.drawsBackground = false
          scrollView.allowsMagnification = true
          scrollView.documentView = page
          return scrollView
        case .boundsOfAView:
          let parent = NSView(frame: page.frame)
          parent.addSubview(page)
          return parent
        }
      }

      @MainActor func zoom(_ root: NSView, to scale: CGFloat) {
        switch self {
        case .scrollView: (root as? NSScrollView)?.magnification = scale
        case .boundsOfAView:
          root.setBoundsSize(
            CGSize(width: root.frame.width / scale, height: root.frame.height / scale))
        }
        root.layoutSubtreeIfNeeded()
      }
    }
  }

  extension ImagePlace {
    /// In pixels: from `ImageScaling` in them, or in whole points where that leaves less than one.
    fileprivate init(_ bitmap: BitmapSize, in box: CGRect, _ scale: ImageScale, density: CGFloat) {
      let toPixels = CGAffineTransform(scaleX: density, y: density)
      let boxInPixels = box.applying(toPixels)
      let ownSize = BitmapSize(
        width: Int(CGFloat(bitmap.width) * density), height: Int(CGFloat(bitmap.height) * density))
      let isSmallerThanBox =
        ownSize.width < Int(boxInPixels.width) && ownSize.height < Int(boxInPixels.height)
      let picture =
        switch scale {
        // Scaled to the box, by the proportion of the bitmap and not of its size in pixels.
        case .inside where !isSmallerThanBox:
          AndroidXImageScaling.picture(bitmap, in: boxInPixels.size, .fit)
        case .none, .inside, .fixedScale:
          ownSize.width == 0 || ownSize.height == 0
            ? .zero : AndroidXImageScaling.picture(ownSize, in: boxInPixels.size, .none)
        default: AndroidXImageScaling.picture(bitmap, in: boxInPixels.size, scale)
        }
      guard density >= 1 || !picture.isEmpty else {
        let inPoints = AndroidXImageScaling.picture(bitmap, in: box.size, scale)
          .offsetBy(dx: box.minX, dy: box.minY)
        self.init(bitmap: bitmap, box: boxInPixels, picture: inPoints.applying(toPixels))
        return
      }

      self.init(
        bitmap: bitmap, box: boxInPixels,
        picture: picture.offsetBy(dx: boxInPixels.minX, dy: boxInPixels.minY))
    }
  }
#endif
