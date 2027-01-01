#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing
  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A picture whose box, bitmap, scale type or alpha changes while the document plays.
  extension NativeAppKitImagePlacementTests {
    @Test func aHostThatLoadsAnotherImageDrawsItInItsPlace() throws {
      let host = NativeMacRepresentableHost()
      for (step, scene) in ImagePlacementScene.reloads.enumerated() {
        let places = try placesOnPixels(scene)
        let player = RemoteComposeNativePlayerRepresentable(
          data: try ImagePlacementDocument.data(scene))
        host.load(
          data: player.data, policy: player.compatibilityPolicy,
          executionLimits: player.executionLimits)

        let painted = try PlacementWindow.pixels(of: host)

        #expect(painted.difference(from: places) == nil, "step \(step): \(scene.testDescription)")
      }
    }

    @Test(arguments: ImageScale.allCases)
    func aResizedPictureIsScaledAgain(scale: ImageScale) throws {
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.filling(.landscape, scale))
      for (step, content) in ImagePlacementScene.resizes.enumerated() {
        let scene = ImagePlacementScene(
          surroundings: .exact(content), scale: scale,
          bitmaps: [.landscape])
        let places = try placesOnPixels(scene)

        let painted = try PlacementWindow.pixels(
          of: player, width: content.width + 2 * ImagePlacementDocument.inset,
          height: content.height + 2 * ImagePlacementDocument.inset)

        #expect(painted.difference(from: places) == nil, "step \(step): \(scene.testDescription)")
      }
    }

    /// A picture drawn inside an image component can name its bitmap by a variable.
    @Test func anUpdatedViewShowsItsNewPictureInItsPlace() throws {
      let box = CGRect(x: 0, y: 0, width: 60, height: 60)
      let (portrait, square) = (try picture(.portrait), try picture(.square))
      let view = NativeMacImageView(
        image: try picture(.landscape), draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow()
      window.contentView?.addSubview(view)
      view.place(in: box)
      view.displayIfNeeded()

      view.update(image: portrait, draw: drawCommand(.fit), alpha: 1)
      view.place(in: box)
      view.displayIfNeeded()
      let portraitPlace = view.frame
      let portraitContents = try shownBitmap(of: view)
      view.update(image: square, draw: drawCommand(.none), alpha: 1)
      view.place(in: box)
      view.displayIfNeeded()

      #expect(portraitPlace == CGRect(x: 10, y: 0, width: 40, height: 60))
      #expect(portraitContents == .portrait)
      #expect(view.frame == CGRect(x: 14, y: 14, width: 32, height: 32))
      #expect(try shownBitmap(of: view) == .square)
    }

    /// Only a fixed scale multiplies by the factor (`ImageScaling.java:214-216`). A document can work
    /// out any number for it.
    @Test(arguments: ImageScale.allCases.filter { $0 != .fixedScale }, [Float.infinity, .nan, 3])
    func aFactorThatTheScaleTypeDoesNotUseChangesNothing(
      scale: ImageScale, scaleFactor: Float
    ) throws {
      let box = CGRect(x: 0, y: 0, width: 90, height: 90)
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(scale), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 1)
      let content = try #require(window.contentView)
      content.addSubview(view)
      view.place(in: box)
      let (frame, drawing) = (view.frame, try PlacementWindow.bitmap(of: content, shown: box))

      let command = drawCommand(scale, scaleFactor: scaleFactor)
      view.update(image: picture.image, draw: command, alpha: 1)
      let drawingAfter = try PlacementWindow.bitmap(of: content, shown: box)

      #expect(view.frame == frame)
      #expect(drawing.paintedBounds(pixelsPerPoint: 1) != nil)
      #expect(
        drawingAfter.paintedBounds(pixelsPerPoint: 1) == drawing.paintedBounds(pixelsPerPoint: 1))
    }

    /// A crop is painted and any other picture is its layer's, in the same view.
    @Test func aPictureThatBecomesACropAndBackIsShownEachTime() throws {
      let surroundings = ImageSurroundings.exact(.square)
      let fit = ImagePlacementScene(
        surroundings: surroundings, scale: .fit, bitmaps: [.landscape])
      let host = NativeMacRepresentableHost()
      let document = RemoteComposeNativePlayerRepresentable(
        data: try ImagePlacementDocument.data(fit))
      host.load(
        data: document.data, policy: document.compatibilityPolicy,
        executionLimits: document.executionLimits)
      _ = try PlacementWindow.pixels(of: host)
      let view = try #require(imageView(in: host))

      for scale in [ImageScale.crop, .fit, .crop] {
        view.update(image: view.image, draw: drawCommand(scale), alpha: 1)
        view.superview?.needsLayout = true
        let painted = try PlacementWindow.pixels(of: host)

        let scene = ImagePlacementScene(
          surroundings: surroundings, scale: scale, bitmaps: [.landscape])
        #expect(painted.difference(from: try placesOnPixels(scene)) == nil, "\(scale)")
      }
    }

    /// The layer cuts its picture: a box of another size does not need the bitmap again.
    @Test func anotherPartOfThePictureIsNotDrawnAgain() throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.none), alpha: 1)
      let window = OffscreenWindow(contentSize: CGSize(width: 60, height: 60))
      window.contentView?.addSubview(view)
      view.place(in: CGRect(x: 0, y: 0, width: 60, height: 20))
      view.layer?.displayIfNeeded()
      let firstCount = picture.drawCount

      view.place(in: CGRect(x: 0, y: 0, width: 30, height: 20))
      view.layer?.displayIfNeeded()

      #expect(firstCount == 1)
      #expect(picture.drawCount == firstCount)
      #expect(
        view.layer?.contentsRect == CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    /// A document lays its hidden pictures out too: they stay as cheap as an empty view.
    @Test(arguments: [ImageScale.fit, .crop])
    func aPictureThatIsNotShownDoesNotNeedItsBitmap(scale: ImageScale) throws {
      let (first, second) = (CountedPicture(.landscape), CountedPicture(.square))

      let view = NativeMacImageView(image: first.image, draw: drawCommand(scale), alpha: 1)
      view.update(image: second.image, draw: drawCommand(scale), alpha: 1)
      view.place(in: .zero)

      #expect(first.drawCount == 0)
      #expect(second.drawCount == 0)
    }

    /// Its height in the box, 0.9 points, holds no pixel of a density of 1.
    private static let tooThin = (
      bitmap: BitmapSize(width: 1000, height: 10), box: CGRect(x: 0, y: 0, width: 90, height: 90)
    )

    @Test(arguments: [ImageScale.fit, .inside])
    func anotherPictureWithoutAPixelDoesNotNeedItsBitmap(scale: ImageScale) throws {
      let thin = CountedPicture(Self.tooThin.bitmap)
      let view = NativeMacImageView(
        image: try picture(.square), draw: drawCommand(scale), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.tooThin.box.size)
      window.contentView?.addSubview(view)
      view.place(in: Self.tooThin.box)
      #expect(view.layer?.contents != nil)

      view.update(image: thin.image, draw: drawCommand(scale), alpha: 1)

      #expect(thin.drawCount == 0)
      #expect(view.layer?.contents == nil)
    }

    @Test(arguments: [ImageScale.fit, .inside])
    func aDrawingWithoutAPixelOfThePictureDoesNotNeedItsBitmap(scale: ImageScale) throws {
      let thin = CountedPicture(Self.tooThin.bitmap)
      let view = NativeMacImageView(image: thin.image, draw: drawCommand(scale), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.tooThin.box.size)
      window.contentView?.addSubview(view)
      view.place(in: Self.tooThin.box)

      let coarse = try DensityDrawing(of: window.contentView, density: 1)
      let countOfTheCoarse = thin.drawCount
      let fine = try DensityDrawing(of: window.contentView, density: 2)

      #expect(coarse.paintedArea() == 0)
      #expect(countOfTheCoarse == 0)
      #expect(fine.paintedArea() > 0)
      #expect(thin.drawCount == 1)
    }

    /// A crop is painted for its box, and the layer then shows all of what is painted.
    @Test func aCropIsDrawnForEachBox() throws {
      let wide = ImageViewPage.Content(
        box: CGRect(x: 0, y: 0, width: 60, height: 20), bitmap: .landscape, scale: .none)
      var wideCrop = wide
      wideCrop.scale = .crop
      var narrowCrop = wideCrop
      narrowCrop.box.size.width = 30
      let page = try ImageViewPage(wide)

      try PlacementWindow.showing(page.view) {
        for content in [wide, wideCrop, narrowCrop] {
          try page.show(content)
          let shown = try ImageDrawingOutput.layer.pixels(of: page.view)

          #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil)
        }
      }

      #expect(page.imageView.layer?.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The box is lower than the picture and as wide: some scale types cut it and some make it small.
    @Test(arguments: ImageScale.allCases)
    func aMovedBoxTakesItsPictureAlong(scale: ImageScale) throws {
      var content = ImageViewPage.Content(
        box: CGRect(x: 0, y: 0, width: 60, height: 20), bitmap: .landscape, scale: scale)
      let page = try ImageViewPage(content)

      try PlacementWindow.showing(page.view) {
        for corner in [CGPoint(x: 30, y: 50), CGPoint(x: 5, y: 0)] {
          content.box.origin = corner
          try page.show(content)
          let shown = try ImageDrawingOutput.layer.pixels(of: page.view)

          #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil, "\(corner)")
        }
      }
    }

    @Test(arguments: ImageScale.allCases)
    func aNewAlphaLeavesThePictureInItsPlace(scale: ImageScale) throws {
      let places = try placesOnPixels(
        ImagePlacementScene(
          surroundings: .exact(.square), scale: scale, bitmaps: [.landscape]))
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.fading(.landscape, scale))
      let opaque = try PlacementWindow.pixels(of: player)

      #expect(try image(in: player).accessibilityPerformPress())
      let faded = try PlacementWindow.pixels(of: player)

      #expect(opaque.difference(from: places) == nil)
      #expect(faded.difference(from: places, alpha: ImagePlacementDocument.fadedAlpha) == nil)
    }
  }
#endif
