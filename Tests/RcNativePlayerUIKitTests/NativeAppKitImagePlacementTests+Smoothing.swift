#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing
  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// How a picture smaller or larger than its bitmap is smoothed.
  extension NativeAppKitImagePlacementTests {
    /// The filters of an `NSImageView` with its own scaling on macOS 27, which changes them where a
    /// pixel of the screen stands for more than two of the picture.
    @Test(
      arguments: [
        (pixelsPerPoint: 1, bitmap: BitmapSize(width: 200, height: 200), filter: .linear),
        (1, BitmapSize(width: 201, height: 201), .trilinear),
        (2, BitmapSize(width: 400, height: 400), .linear),
        (2, BitmapSize(width: 401, height: 401), .trilinear),
        // The larger reduction counts.
        (2, BitmapSize(width: 401, height: 300), .trilinear),
        (2, BitmapSize(width: 300, height: 401), .trilinear),
      ] as [(pixelsPerPoint: CGFloat, bitmap: BitmapSize, filter: CALayerContentsFilter)])
    func aReducedPictureIsSmoothedAsAnImageViewsIs(
      reduced: (pixelsPerPoint: CGFloat, bitmap: BitmapSize, filter: CALayerContentsFilter)
    ) throws {
      let view = NativeMacImageView(
        image: try picture(reduced.bitmap), draw: drawCommand(.fillBounds), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: reduced.pixelsPerPoint)
      window.contentView?.addSubview(view)

      view.place(in: Self.boxOfAReducedPicture)

      #expect(view.layer?.minificationFilter == reduced.filter)
    }

    /// The smoothing of the same picture in an upright parent, however the turn rounds.
    @Test(
      arguments: [
        (bitmap: BitmapSize(width: 150, height: 150), filter: .linear),
        (BitmapSize(width: 200, height: 200), .linear),
        (BitmapSize(width: 201, height: 201), .trilinear),
      ] as [(bitmap: BitmapSize, filter: CALayerContentsFilter)], [CGFloat(10), 44, 45, 60, 90])
    func aTurnedParentLeavesTheSmoothingAsItIs(
      reduced: (bitmap: BitmapSize, filter: CALayerContentsFilter), degrees: CGFloat
    ) throws {
      let view = NativeMacImageView(
        image: try picture(reduced.bitmap), draw: drawCommand(.fillBounds), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: 1)
      let parent = NSView(frame: Self.boxOfAReducedPicture)
      parent.frameRotation = degrees
      parent.addSubview(view)
      window.contentView?.addSubview(parent)

      view.place(in: Self.boxOfAReducedPicture)

      #expect(view.layer?.minificationFilter == reduced.filter)
    }

    @Test(
      arguments: [
        (scale: CGSize(width: 1, height: 2), bitmap: BitmapSize(width: 150, height: 300), .linear),
        (CGSize(width: 2, height: 1), BitmapSize(width: 300, height: 150), .linear),
        (CGSize(width: 1, height: 2), BitmapSize(width: 300, height: 150), .trilinear),
        (CGSize(width: 2, height: 1), BitmapSize(width: 150, height: 300), .trilinear),
      ] as [(scale: CGSize, bitmap: BitmapSize, filter: CALayerContentsFilter)])
    func eachSideIsSmoothedByItsOwnScale(
      reduced: (scale: CGSize, bitmap: BitmapSize, filter: CALayerContentsFilter)
    ) throws {
      let view = NativeMacImageView(
        image: try picture(reduced.bitmap), draw: drawCommand(.fillBounds), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: 1)
      let parent = NSView(frame: Self.boxOfAReducedPicture)
      parent.scaleUnitSquare(to: reduced.scale)
      parent.addSubview(view)
      window.contentView?.addSubview(parent)

      view.place(in: Self.boxOfAReducedPicture)

      #expect(view.layer?.minificationFilter == reduced.filter)
    }

    @Test func theSmoothingFollowsTheScreenAndThePicture() throws {
      let (small, large) = (BitmapSize(width: 90, height: 90), BitmapSize(width: 300, height: 300))
      let view = NativeMacImageView(image: try picture(large), draw: drawCommand(.fit), alpha: 1)
      let windows = [1, 2].map { OffscreenWindow(pixelsPerPoint: $0) }
      view.place(in: Self.boxOfAReducedPicture)

      let onScreens = windows.map { window in
        window.contentView?.addSubview(view)
        return view.layer?.minificationFilter
      }
      windows.first?.contentView?.addSubview(view)
      view.update(image: try picture(small), draw: drawCommand(.fit), alpha: 1)
      view.place(in: Self.boxOfAReducedPicture)

      #expect(onScreens == [.trilinear, .linear])
      #expect(view.layer?.minificationFilter == .linear)
    }

    /// AppKit tells a view nothing about a move between two parents of one window, so the picture
    /// finds the zoom of the new one when it moves.
    @Test(
      arguments: [
        (
          zoom: 0.5, bitmap: BitmapSize(width: 150, height: 150), zoomed: .trilinear, moved: .linear
        ),
        (2, BitmapSize(width: 300, height: 300), .linear, .trilinear),
      ]
        as [(
          zoom: CGFloat, bitmap: BitmapSize, zoomed: CALayerContentsFilter,
          moved: CALayerContentsFilter
        )])
    func aPictureThatMovesInAnotherParentIsSmoothedByItsZoom(
      reduced: (
        zoom: CGFloat, bitmap: BitmapSize, zoomed: CALayerContentsFilter,
        moved: CALayerContentsFilter
      )
    ) throws {
      let view = NativeMacImageView(
        image: try picture(reduced.bitmap), draw: drawCommand(.fillBounds), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: 1)
      let parent = NSView(frame: Self.boxOfAReducedPicture)
      parent.scaleUnitSquare(to: CGSize(width: reduced.zoom, height: reduced.zoom))
      window.contentView?.addSubview(parent)
      parent.addSubview(view)
      view.place(in: Self.boxOfAReducedPicture)
      let zoomed = view.layer?.minificationFilter

      window.contentView?.addSubview(view)
      view.place(in: Self.boxOfAReducedPicture.offsetBy(dx: 1, dy: 0))

      #expect(zoomed == reduced.zoomed)
      #expect(view.layer?.minificationFilter == reduced.moved)
    }

    @Test func aNewLayerIsSmoothedAsTheOneBeforeIt() throws {
      let bitmap = BitmapSize(width: 300, height: 300)
      let view = NativeMacImageView(image: try picture(bitmap), draw: drawCommand(.fit), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: 1)
      window.contentView?.addSubview(view)
      view.place(in: Self.boxOfAReducedPicture)
      let firstLayer = try #require(view.layer)

      view.wantsLayer = false
      view.wantsLayer = true
      view.update(image: try picture(bitmap), draw: drawCommand(.fit), alpha: 1)

      let newLayer = try #require(view.layer)
      try #require(newLayer !== firstLayer)
      #expect(newLayer.minificationFilter == .trilinear)
    }

    /// Only a small part of it shows, but each of its pixels does as it is.
    @Test func aPictureOfItsOwnSizeInASmallBoxIsNotReduced() {
      let picture = NSImage(size: NSSize(width: 100, height: 100))
      let view = NativeMacImageView(image: picture, draw: drawCommand(.none), alpha: 1)

      view.place(in: CGRect(x: 0, y: 0, width: 20, height: 20))

      #expect(view.layer?.minificationFilter == .linear)
    }

    private static let boxOfAReducedPicture = CGRect(x: 0, y: 0, width: 100, height: 100)
  }
#endif
