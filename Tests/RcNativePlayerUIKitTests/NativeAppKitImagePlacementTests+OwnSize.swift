#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing
  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A picture that is drawn at its own size.
  extension NativeAppKitImagePlacementTests {
    /// Lengths of a box and of a picture as large as it is drawn, and the picture's offset from the
    /// box, `((int) width - dw) / 2` of ImageScaling.java:154-156.
    private nonisolated static let unscaledOffsets:
      [(room: CGFloat, length: CGFloat, offset: CGFloat)] = [
        // The middle is a whole point, or between two.
        (room: 76, length: 32, offset: 22), (room: 77, length: 32, offset: 22),
        (room: 31, length: 32, offset: 0), (room: 20, length: 32, offset: -6),
        (room: 29, length: 32, offset: -1),
        // A room a hundred-thousandth off is a whole one that was rounded.
        (room: 75.99999, length: 32, offset: 22), (room: 76.00001, length: 32, offset: 22),
        (room: 76.99999, length: 32, offset: 22), (room: 77.00001, length: 32, offset: 22),
        (room: 28.99999, length: 32, offset: -1), (room: 29.00001, length: 32, offset: -1),
        // 2000 filled by 0.97 less 40, by 0.92 less 48 and by 0.97: 1649 with AndroidX's rounding.
        (room: 1649.000130459312, length: 32, offset: 808),
        // The fraction of a room does not count.
        (room: 32.75, length: 32, offset: 0), (room: 33.5, length: 32, offset: 0),
        (room: 35.9, length: 32, offset: 1), (room: 31.5, length: 33, offset: -1),
        // A thousandth of a point is a fraction, not a rounding.
        (room: 28.999, length: 32, offset: -2), (room: 29.001, length: 32, offset: -1),
        (room: 76.999, length: 32, offset: 22), (room: 77.001, length: 32, offset: 22),
      ]

    /// Between two pixels each of the picture's own would be a mixture of two.
    @Test(arguments: unscaledOffsets, [CGPoint.zero, CGPoint(x: 0.75, y: 10.25)])
    func aPictureOfItsOwnSizeIsWholePointsFromItsBox(
      lengths: (room: CGFloat, length: CGFloat, offset: CGFloat), corner: CGPoint
    ) throws {
      let size = BitmapSize(width: Int(lengths.length), height: Int(lengths.length))
      let box = CGRect(origin: corner, size: CGSize(width: lengths.room, height: lengths.room))
      let view = NativeMacImageView(image: try picture(size), draw: drawCommand(.none), alpha: 1)
      let window = OffscreenWindow(pixelsPerPoint: 1)
      window.contentView?.addSubview(view)

      view.place(in: box)

      let whole = CGRect(
        x: corner.x + lengths.offset, y: corner.y + lengths.offset, width: lengths.length,
        height: lengths.length)
      let shown = whole.intersection(box)
      #expect(view.frame == shown)
      #expect(
        view.layer?.contentsRect.origin
          == CGPoint(
            x: (shown.minX - whole.minX) / whole.width, y: (shown.minY - whole.minY) / whole.height)
      )
    }

    @Test(arguments: FractionalImage.unscaledStarts, [ImageScale.none, .inside, .fixedScale])
    func aPictureOfItsOwnSizeInAShareIsWhereAndroidXPutsIt(
      placed: (frames: [[ImageModifier]], bitmap: BitmapSize, start: CGPoint), scale: ImageScale
    ) throws {
      let image = FractionalImage(frames: placed.frames, bitmap: placed.bitmap, scale: scale)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(image))

      let painted = try PlacementWindow.pixels(of: player)

      let size = CGSize(width: image.bitmap.width, height: image.bitmap.height)
      #expect(painted.paintedBounds(pixelsPerPoint: 1) == CGRect(origin: placed.start, size: size))
    }

    /// Its room is as wide as the picture, but for the rounding of a share less a padding.
    @Test(arguments: [ImageScale.inside, .fit, .fillWidth])
    func aPictureInARoomOfItsOwnWidthIsOnWholePoints(scale: ImageScale) throws {
      let bitmap = BitmapSize.landscape
      let room: [ImageModifier] = [
        .widthShare(0.7), .height(77), .sidePadding(left: 0, right: 24),
      ]
      let image = FractionalImage(frames: [room], bitmap: bitmap, scale: scale)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(image))

      let painted = try PlacementWindow.pixels(of: player)

      let place = CGRect(x: 20, y: 38, width: bitmap.width, height: bitmap.height)
      #expect(painted.paintedBounds(pixelsPerPoint: 1) == place)
    }

    /// The same for a room as high as the picture.
    @Test(arguments: [ImageScale.inside, .fit, .fillHeight])
    func aPictureInARoomOfItsOwnHeightIsOnWholePoints(scale: ImageScale) throws {
      let picture = NSImage(size: NSSize(width: 60, height: 40))
      let roundingOfAShare: CGFloat = 1 / 16_384
      let view = NativeMacImageView(image: picture, draw: drawCommand(scale), alpha: 1)

      view.place(in: CGRect(x: 0, y: 0, width: 100, height: 40 - roundingOfAShare))

      #expect(view.frame.width == picture.size.width)
    }

    /// The room is 0.99999 points wide, which would make the picture 79.9995 points high.
    @Test(arguments: [ImageScale.inside, .fit, .fillWidth])
    func aLineInARoomOfItsOwnWidthKeepsItsRows(scale: ImageScale) throws {
      let bitmap = BitmapSize.line
      let room: [ImageModifier] = [
        .widthShare(0.9), .height(81), .sidePadding(left: 16.2, right: 90.8),
      ]
      let image = FractionalImage(frames: [room], bitmap: bitmap, scale: scale)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(image))

      let painted = try PlacementWindow.pixels(of: player).paintedBounds(pixelsPerPoint: 1)

      let firstRow: CGFloat = 20
      #expect(painted?.minY == firstRow)
      #expect(painted?.height == CGFloat(bitmap.height))
    }
  }
#endif
