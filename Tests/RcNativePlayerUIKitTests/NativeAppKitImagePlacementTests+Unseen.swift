#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// A picture that nobody can see is not asked for its bitmap: finding it costs.
  extension NativeAppKitImagePlacementTests {
    private static let unseenBox = CGRect(x: 0, y: 0, width: 60, height: 40)

    @Test func aPictureIsAskedForItsBitmapOnlyInAWindow() throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.unseenBox.size)

      view.place(in: Self.unseenBox)
      let countWithoutWindow = picture.drawCount
      window.contentView?.addSubview(view)

      #expect(countWithoutWindow == 0)
      #expect(picture.drawCount == 1)
      #expect(view.layer?.contents != nil)
    }

    @Test(arguments: ImageScale.allCases)
    func aPicturePlacedWithoutAWindowShowsInItsPlaceThere(scale: ImageScale) throws {
      let content = ImageViewPage.Content(box: Self.unseenBox, bitmap: .landscape, scale: scale)
      let page = try ImageViewPage(content)

      let shown = try PlacementWindow.showing(page.view) {
        try ImageDrawingOutput.layer.pixels(of: page.view)
      }

      #expect(shown.difference(from: [content.place(pixelsPerPoint: 1)]) == nil)
    }

    /// A host can draw the layers of a player that it puts into no window. AppKit puts them into
    /// each other at its first drawing into a bitmap.
    @Test(arguments: ImageScale.allCases)
    func aPictureShowsInLayersThatStandInNoWindow(scale: ImageScale) throws {
      // No scale puts an edge of it between two points: nobody knows the pixels to round for.
      let scene = ImagePlacementScene(
        surroundings: .exact(.square), scale: scale, bitmaps: [.square])
      let place = try #require(placesOnPixels(scene).first)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene))
      player.frame = ImagePlacementDocument.pageFrame
      player.wantsLayer = true

      _ = try ImageDrawingOutput.bitmap.pixels(of: player)
      let shown = try ImageDrawingOutput.pixels(ofLayersWithoutWindow: player)

      #expect(shown.paintedBounds(pixelsPerPoint: 1) == place.visiblePicture)
      // A crop's layer has more pixels than the page, which smooths the colours once more.
      let part = shown.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: 0)
      #expect(part.judged > 0)
      #expect(part.wrong == 0)
    }

    @Test func aCropIsNotPaintedIntoALayerOfADrawing() throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.crop), alpha: 1)
      let window = NativeMacDrawingWindow(
        contentRect: Self.unseenBox, styleMask: .borderless, backing: .buffered, defer: true)
      try #require(window.contentView).addSubview(view)
      view.place(in: Self.unseenBox)
      let layer = try #require(view.layer)

      layer.setNeedsDisplay()
      layer.displayIfNeeded()

      #expect(picture.drawCount == 0)
    }

    /// The drawing puts the layers into each other, and they stay so when the page leaves. The picture
    /// is 0.18 points high: no row at one pixel a point, nor at two.
    @Test func theEndOfADrawingAsksForNoBitmap() throws {
      let picture = CountedPicture(BitmapSize(width: 1000, height: 2))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let side: CGFloat = 90
      let window = NativeMacDrawingWindow(
        contentRect: CGRect(x: 0, y: 0, width: side, height: side), styleMask: .borderless,
        backing: .buffered, defer: true)
      let page = try #require(window.contentView)
      page.addSubview(view)
      view.place(in: CGRect(x: 0, y: 0, width: side, height: side))
      _ = try ImageDrawingOutput.bitmap.pixels(of: page)

      window.contentView = nil

      #expect(picture.drawCount == 0)
    }

    /// 90 points wide it is 0.9 high: no row of the window, and a pale one without it, as on a page
    /// that never had a window.
    @Test func aPictureWithoutAPixelOfItsWindowShowsOnceItHasLeftIt() throws {
      let content = ImageViewPage.Content(
        box: CGRect(x: 20, y: 20, width: 90, height: 90),
        bitmap: BitmapSize(width: 1000, height: 10), scale: .fit)
      let page = try ImageViewPage(content)

      let inWindow = try PlacementWindow.showing(page.view) {
        try ImageDrawingOutput.layer.pixels(of: page.view).paintedBounds(pixelsPerPoint: 1)
      }
      page.view.removeFromSuperview()
      let outside = try ImageDrawingOutput.pixels(ofLayersWithoutWindow: page.view)

      #expect(inWindow == nil)
      #expect(outside.paintedBounds(pixelsPerPoint: 1) != nil)
    }

    /// 15 points wide the picture is 11.625 high, cut to whole pixels: 23 of 2 a point, or 11 of one.
    private static let boxOfAnUnevenPicture = CGRect(x: 0, y: 0, width: 15, height: 15)
    private static let unevenPicture = BitmapSize(width: 400, height: 310)

    @Test func aPictureThatHasItsPlaceKeepsItOutOfTheWindowAndBack() throws {
      let box = Self.boxOfAnUnevenPicture
      let picture = CountedPicture(Self.unevenPicture)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 2)
      let content = try #require(window.contentView)
      content.addSubview(view)
      view.place(in: box)
      let frameInWindow = view.frame

      view.removeFromSuperview()
      let frameOutside = view.frame
      content.addSubview(view)

      #expect(frameInWindow.height == 11.5)
      #expect(frameOutside == frameInWindow)
      #expect(view.frame == frameInWindow)
      #expect(picture.drawCount == 1)
    }

    @Test(arguments: [(from: 1, to: 2), (from: 2, to: 1)] as [(from: CGFloat, to: CGFloat)])
    func aPictureTakesItsPlaceAnewInAWindowOfAnotherDensity(
      pixelsPerPoint: (from: CGFloat, to: CGFloat)
    ) throws {
      let box = Self.boxOfAnUnevenPicture
      let picture = CountedPicture(Self.unevenPicture)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let first = OffscreenWindow(contentSize: box.size, pixelsPerPoint: pixelsPerPoint.from)
      let second = OffscreenWindow(contentSize: box.size, pixelsPerPoint: pixelsPerPoint.to)
      try #require(first.contentView).addSubview(view)
      view.place(in: box)

      try #require(second.contentView).addSubview(view)

      #expect(view.frame.height == (pixelsPerPoint.to == 2 ? 11.5 : 11))
      #expect(picture.drawCount == 1)
    }

    /// The view is hidden itself, or with its parent.
    @Test(arguments: [false, true])
    func aHiddenPictureIsAskedForItsBitmapWhenItIsShownAgain(hidesTheParent: Bool) throws {
      let (first, second) = (CountedPicture(.landscape), CountedPicture(.square))
      let view = NativeMacImageView(image: first.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.unseenBox.size)
      let parent = NSView(frame: Self.unseenBox)
      parent.addSubview(view)
      window.contentView?.addSubview(parent)
      view.place(in: Self.unseenBox)
      let hidden = hidesTheParent ? parent : view

      hidden.isHidden = true
      view.update(image: second.image, draw: drawCommand(.fit), alpha: 1)
      view.place(in: Self.unseenBox)
      let countWhileHidden = second.drawCount
      hidden.isHidden = false

      #expect(countWhileHidden == 0)
      #expect(second.drawCount == 1)
      #expect(view.layer?.contents != nil)
    }

    @Test func aNewPictureOutOfAWindowIsAskedForItsBitmapBackInOne() throws {
      let (first, second) = (CountedPicture(.landscape), CountedPicture(.square))
      let view = NativeMacImageView(image: first.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.unseenBox.size)
      window.contentView?.addSubview(view)
      view.place(in: Self.unseenBox)

      view.removeFromSuperview()
      view.update(image: second.image, draw: drawCommand(.fit), alpha: 1)
      view.place(in: Self.unseenBox)
      let countOutOfWindow = second.drawCount
      window.contentView?.addSubview(view)

      #expect(countOutOfWindow == 0)
      #expect(second.drawCount == 1)
      #expect(view.layer?.contents != nil)
    }

    /// A host draws the layers of a view that it took out of a window before the view had a size.
    @Test func aPictureWhoseLayerOutlivesTheWindowIsPaintedOnceItHasRoom() throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: Self.unseenBox.size)
      let page = NSView(frame: Self.unseenBox)
      page.wantsLayer = true
      page.addSubview(view)
      window.contentView?.addSubview(page)
      // AppKit puts the layers into each other when the window is shown.
      window.displayIfNeeded()
      CATransaction.flush()

      page.removeFromSuperview()
      let countWithoutRoom = picture.drawCount
      view.place(in: Self.unseenBox)

      #expect(countWithoutRoom == 0)
      #expect(picture.drawCount == 1)
      #expect(view.layer?.contents != nil)
    }

    @Test func aPictureThatMovesToAnotherWindowKeepsItsBitmap() {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let windows = [1, 2].map {
        OffscreenWindow(contentSize: Self.unseenBox.size, pixelsPerPoint: $0)
      }
      view.place(in: Self.unseenBox)

      for window in windows { window.contentView?.addSubview(view) }

      #expect(picture.drawCount == 1)
      #expect(view.layer?.contents != nil)
    }

    /// 90 points across it is 0.9 high: a pixel of a finer screen, none of this window's.
    @Test func aPictureWithoutAPixelOfItsWindowIsNotAskedForItsBitmap() {
      let thin = CountedPicture(BitmapSize(width: 1000, height: 10))
      let box = CGRect(x: 0, y: 0, width: 90, height: 90)
      let view = NativeMacImageView(image: thin.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 1)
      view.place(in: box)

      window.contentView?.addSubview(view)

      #expect(thin.drawCount == 0)
      #expect(view.layer?.contents == nil)
    }

    /// The alpha of the component, or of one above it, hides the picture of a drawing.
    @Test(
      arguments: [(alpha: 1, parentAlpha: 1), (0, 1), (1, 0)]
        as [(alpha: Float, parentAlpha: CGFloat)])
    func aDrawingAsksOnlyForThePictureThatItShows(
      seen: (alpha: Float, parentAlpha: CGFloat)
    ) throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(
        image: picture.image, draw: drawCommand(.fit), alpha: seen.alpha)
      let window = NativeAppKitWindowController.offscreenWindow(contentRect: Self.unseenBox)
      let parent = NSView(frame: Self.unseenBox)
      parent.wantsLayer = true
      parent.alphaValue = seen.parentAlpha
      parent.addSubview(view)
      window.contentView?.addSubview(parent)

      view.place(in: Self.unseenBox)
      let countBeforeTheDrawing = picture.drawCount
      let drawing = try DensityDrawing(of: window.contentView, density: 1)

      let isShown = seen.alpha > 0 && seen.parentAlpha > 0
      #expect(countBeforeTheDrawing == 0)
      #expect(picture.drawCount == (isShown ? 1 : 0))
      #expect((drawing.paintedArea() > 0) == isShown)
    }

    @Test(arguments: ImageScale.allCases)
    func aRenderedFileHasThePictureInItsPlace(scale: ImageScale) throws {
      let scene = ImagePlacementScene(
        surroundings: .exact(.tall), scale: scale, bitmaps: [.landscape])
      let side = ImagePlacementDocument.side

      let png = try NativeAppKitWindowController.renderPNG(
        data: try ImagePlacementDocument.data(scene), pixelWidth: side, pixelHeight: side,
        density: 1)

      let painted = try PlacementPixels(
        #require(NSBitmapImageRep(data: png)?.cgImage), edgeSmoothing: .none)
      #expect(painted.difference(from: try placesOnPixels(scene)) == nil)
    }
  }
#endif
