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
  }
#endif
