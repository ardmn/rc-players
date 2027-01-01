#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// A picture whose page leaves its window, and comes into the same or another one.
  extension NativeAppKitImagePlacementTests {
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

    /// A drawing empties the layer, and its window has the same pixels as the one on the screen.
    @Test func aPictureShowsAgainOnceItIsBackFromTheWindowOfADrawing() throws {
      let box = Self.boxOfAnUnevenPicture
      let picture = CountedPicture(Self.unevenPicture)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let drawing = NativeAppKitWindowController.offscreenWindow(contentRect: box)
      let window = OffscreenWindow(
        contentSize: box.size, pixelsPerPoint: drawing.backingScaleFactor)
      view.place(in: box)
      window.contentView?.addSubview(view)
      let isShownAtFirst = view.layer?.contents != nil

      drawing.contentView?.addSubview(view)
      let isShownInTheDrawing = view.layer?.contents != nil
      window.contentView?.addSubview(view)

      #expect(isShownAtFirst)
      #expect(!isShownInTheDrawing)
      #expect(view.layer?.contents != nil)
      #expect(picture.drawCount == 1)
    }

    /// 90 points across it is 0.9 high: a pixel of the finer drawing, none of this window's.
    @Test func aDrawingLeavesNothingInTheLayerOfAPictureWithoutAPixel() throws {
      let box = CGRect(x: 0, y: 0, width: 90, height: 90)
      let picture = CountedPicture(BitmapSize(width: 1000, height: 10))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 1)
      let content = try #require(window.contentView)
      content.addSubview(view)
      view.place(in: box)

      let drawn = try PlacementWindow.bitmap(of: content, shown: box, pixelsPerPoint: 2)

      #expect(drawn.paintedBounds(pixelsPerPoint: 2) != nil)
      #expect(view.layer?.contents == nil)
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

    /// Changed and changed back, it is where it was in the window.
    @Test func aPictureThatChangesOutOfTheWindowStaysInThePixelsOfTheWindow() throws {
      let box = Self.boxOfAnUnevenPicture
      let picture = CountedPicture(Self.unevenPicture)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 2)
      try #require(window.contentView).addSubview(view)
      view.place(in: box)
      view.removeFromSuperview()

      view.update(image: picture.image, draw: drawCommand(.fillWidth), alpha: 1)
      view.update(image: picture.image, draw: drawCommand(.fit), alpha: 1)

      #expect(view.frame.height == 11.5)
      #expect(picture.drawCount == 1)
    }

    /// 90 points wide it is 0.9 high, less than a pixel of the window: it has a height only outside,
    /// and in the window the view keeps the whole box.
    @Test func aPictureWithoutAPixelOfItsWindowIsGoneAgainOnceItIsBack() throws {
      let box = CGRect(x: 0, y: 0, width: 90, height: 90)
      let picture = CountedPicture(BitmapSize(width: 1000, height: 10))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 1)
      let content = try #require(window.contentView)
      content.addSubview(view)
      view.place(in: box)
      let frameInWindow = view.frame

      view.removeFromSuperview()
      let frameOutside = view.frame
      content.addSubview(view)

      #expect(frameInWindow == box)
      #expect(abs(frameOutside.height - 0.9) < Self.roundingOfPart)
      #expect(view.frame == box)
    }

    /// A picture of 60 x 40 points in a box of 40 x 40 shows its middle two thirds.
    @Test func aNewLayerShowsThePartThatTheOldOneShowed() throws {
      let box = CGRect(x: 0, y: 0, width: 40, height: 40)
      let picture = CountedPicture(BitmapSize(width: 60, height: 40))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.none), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size)
      let content = try #require(window.contentView)
      content.addSubview(view)
      view.place(in: box)
      view.removeFromSuperview()

      view.wantsLayer = false
      view.wantsLayer = true
      content.addSubview(view)

      let part = try #require(view.layer).contentsRect
      #expect(abs(part.minX - 1 / 6) < Self.roundingOfPart)
      #expect(abs(part.width - 2 / 3) < Self.roundingOfPart)
      #expect(picture.drawCount > 0)
    }

    /// A picture of 60 x 40 points is four times as large as its box: smaller than half needs
    /// `.trilinear`.
    @Test func aNewLayerInTheSameWindowShowsThePictureAsTheOldOne() throws {
      let box = CGRect(x: 0, y: 0, width: 15, height: 10)
      let picture = CountedPicture(BitmapSize(width: 60, height: 40))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: box.size, pixelsPerPoint: 1)
      try #require(window.contentView).addSubview(view)
      view.place(in: box)
      let oldLayer = try #require(view.layer)
      let oldContents = try #require(oldLayer.contents) as AnyObject

      view.wantsLayer = false
      view.wantsLayer = true

      let newLayer = try #require(view.layer)
      #expect(newLayer !== oldLayer)
      #expect(newLayer.contents as AnyObject === oldContents)
      #expect(newLayer.minificationFilter == .trilinear)
      #expect(picture.drawCount == 1)
    }

    /// A crop is painted, and 90 points wide the other one is 0.9 high, less than a pixel.
    @Test(arguments: [(ImageScale.crop, 200), (.fit, 90)] as [(ImageScale, CGFloat)])
    func aNewLayerOfAPictureThatDoesNotShowItsBitmapIsEmpty(
      scale: ImageScale, side: CGFloat
    ) throws {
      let shownBox = CGRect(x: 0, y: 0, width: 200, height: 200)
      let picture = CountedPicture(BitmapSize(width: 1000, height: 10))
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(contentSize: shownBox.size, pixelsPerPoint: 1)
      try #require(window.contentView).addSubview(view)
      view.place(in: shownBox)
      let wasShown = view.layer?.contents != nil
      view.update(image: picture.image, draw: drawCommand(scale), alpha: 1)
      view.place(in: CGRect(x: 0, y: 0, width: side, height: side))

      view.wantsLayer = false
      view.wantsLayer = true

      #expect(wasShown)
      #expect(try #require(view.layer).contents == nil)
    }

    private static let roundingOfPart: CGFloat = 1e-9
  }
#endif
