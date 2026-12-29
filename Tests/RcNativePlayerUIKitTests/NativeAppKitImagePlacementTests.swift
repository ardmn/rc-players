#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit player draws the picture of an image component by its scale type in the box inside
  /// its padding, and nothing outside that box.
  @MainActor @Suite(.serialized) struct NativeAppKitImagePlacementTests {
    @Test(arguments: ImagePlacementScene.scaling)
    func aPictureIsScaledByItsScaleType(scene: ImagePlacementScene) throws {
      let places = try placesOnPixels(scene)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene))

      let painted = try PlacementWindow.pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    @Test(arguments: ImagePlacementScene.padding)
    func aPictureStaysInsideItsPadding(scene: ImagePlacementScene) throws {
      let places = try placesOnPixels(scene)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene))

      let painted = try PlacementWindow.pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    /// A length that is a fraction, or that `float` and `Double` sums leave a little apart, costs
    /// the picture nothing.
    @Test(arguments: FractionalImage.all)
    func aPictureOfAFractionalLengthIsNotCut(image: FractionalImage) throws {
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(image))

      let painted = try PlacementWindow.pixels(
        of: player, on: image.page(), edgeSmoothing: image.scale == .crop ? .once : .none)

      let difference = try image.difference(from: painted)
      #expect(difference == nil)
    }

    /// The scale type counts in every measure version.
    @Test(arguments: ImageScale.allCases)
    func aPictureInAnOldDocumentIsScaledByItsScaleType(scale: ImageScale) throws {
      let scene = ImagePlacementScene(
        surroundings: .exact(.square), scale: scale, bitmaps: [.landscape])
      let places = try placesOnPixels(scene)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(
          scene, measureVersion: NativeSwiftMeasureVersion.enforceConstraints))

      let painted = try PlacementWindow.pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    /// A picture's own size is its pixels: a screenshot of a Retina screen names 144 pixels an inch.
    @Test(arguments: [ImageSurroundings.exact(.square), .wrapped], [72, 144, 300])
    func aPicturesOwnSizeIsItsPixels(
      surroundings: ImageSurroundings, pixelsPerInch: Int
    ) throws {
      let scene = ImagePlacementScene(
        surroundings: surroundings, scale: .none, bitmaps: [.landscape])
      let places = try placesOnPixels(scene)
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene, pixelsPerInch: pixelsPerInch))

      let painted = try PlacementWindow.pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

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
        #expect(painted.difference(from: try scene.places()) == nil, "\(scale)")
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

    /// A crop is painted for its box, and the layer then shows all of what is painted.
    @Test func aCropIsDrawnForEachBox() throws {
      let picture = CountedPicture(.landscape)
      let view = NativeMacImageView(image: picture.image, draw: drawCommand(.none), alpha: 1)
      let window = OffscreenWindow(contentSize: CGSize(width: 60, height: 60))
      window.contentView?.addSubview(view)
      let (wide, narrow) = (
        CGRect(x: 0, y: 0, width: 60, height: 20), CGRect(x: 0, y: 0, width: 30, height: 20)
      )
      view.place(in: wide)
      view.layer?.displayIfNeeded()

      view.update(image: picture.image, draw: drawCommand(.crop), alpha: 1)
      view.place(in: wide)
      view.layer?.displayIfNeeded()
      let countAsACrop = picture.drawCount
      view.place(in: narrow)
      view.layer?.displayIfNeeded()

      #expect(countAsACrop == 2)
      #expect(picture.drawCount == 3)
      #expect(view.layer?.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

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

    private static let boxOfAReducedPicture = CGRect(x: 0, y: 0, width: 100, height: 100)

    /// Lengths of a box and of a picture as large as it is drawn, and the picture's offset from the
    /// box: the whole number nearest to the middle, and between two the one nearer to zero.
    private nonisolated static let unscaledOffsets:
      [(room: CGFloat, length: CGFloat, offset: CGFloat)] = [
        // The middle is a whole point, or between two.
        (76, 32, 22), (77, 32, 22), (31, 32, 0), (20, 32, -6), (29, 32, -1),
        // A room a hundred-thousandth off is a whole one that was rounded.
        (75.99999, 32, 22), (76.00001, 32, 22), (76.99999, 32, 22), (77.00001, 32, 22),
        (28.99999, 32, -1), (29.00001, 32, -1),
        // 2000 filled by 0.97 less 40, by 0.92 less 48 and by 0.97: 1649 with AndroidX's rounding.
        (1649.000130459312, 32, 808),
        // The middle is nearer to one of two points.
        (32.75, 32, 0), (33.5, 32, 1), (35.9, 32, 2), (31.5, 33, -1),
        // So it is by a thousandth of a point.
        (28.999, 32, -2), (29.001, 32, -1), (76.999, 32, 22), (77.001, 32, 23),
      ]

    /// Between two pixels each of the picture's own would be a mixture of two.
    @Test(arguments: unscaledOffsets, [CGPoint.zero, CGPoint(x: 0.75, y: 10.25)])
    func aPictureOfItsOwnSizeIsWholePointsFromItsBox(
      lengths: (room: CGFloat, length: CGFloat, offset: CGFloat), corner: CGPoint
    ) throws {
      let size = BitmapSize(width: Int(lengths.length), height: Int(lengths.length))
      let box = CGRect(origin: corner, size: CGSize(width: lengths.room, height: lengths.room))
      let view = NativeMacImageView(image: try picture(size), draw: drawCommand(.none), alpha: 1)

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

    /// A crop cuts itself as it paints; its layer would cut it once more on the screen.
    @Test func aCropIsNotCutByItsLayer() throws {
      let view = NativeMacImageView(
        image: try picture(.landscape), draw: drawCommand(.crop), alpha: 1)

      view.place(in: CGRect(x: 0, y: 0, width: 30, height: 30))

      #expect(view.layer?.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The longer side is the one that ImageScaling.java:200-209 takes with the fractions of the box.
    @Test(arguments: [
      (BitmapSize(width: 60, height: 15), CGSize(width: 51.501, height: 12.875)),
      (BitmapSize(width: 15, height: 60), CGSize(width: 12.875, height: 51.501)),
      (BitmapSize(width: 100, height: 1), CGSize(width: 110.01, height: 1.1)),
      (BitmapSize(width: 1, height: 100), CGSize(width: 1.1, height: 110.01)),
      // So near to a whole length that a rounded one would choose the other side.
      (BitmapSize(width: 80, height: 1), CGSize(width: 100.000244140625, height: 1.25)),
      (BitmapSize(width: 60, height: 15), CGSize(width: 51.000244140625, height: 12.75)),
    ])
    func aCropFillsTheWholePixelsOfItsBox(bitmap: BitmapSize, box: CGSize) throws {
      let painted = try paintedSize(
        ofACropOf: bitmap, in: box, scaledBy: CGSize(width: 1, height: 1))

      #expect(painted == CGSize(width: Int(box.width), height: Int(box.height)))
    }

    @Test(arguments: [CGSize(width: 2, height: 1), CGSize(width: 3, height: 2)])
    func aCropFillsItsBoxAlsoWhereTheAxesHaveOtherScales(scales: CGSize) throws {
      let side: CGFloat = 50

      let painted = try paintedSize(
        ofACropOf: .landscape, in: CGSize(width: side, height: side), scaledBy: scales)

      #expect(painted == CGSize(width: side * scales.width, height: side * scales.height))
    }

    /// A turned square of 50 points keeps its area, but for its smooth edge.
    @Test(arguments: [CGFloat(44), 45, 46, 90])
    func aCropKeepsItsSizeInATurnedParent(degrees: CGFloat) throws {
      let side: CGFloat = 50
      let paper = Int(2 * side)
      let view = NativeMacImageView(
        image: redPicture(.landscape), draw: drawCommand(.crop), alpha: 1)
      view.place(in: CGRect(x: 0, y: 0, width: side, height: side))
      let context = try bitmapContext(width: paper, height: paper)
      context.translateBy(x: side, y: 0)
      context.rotate(by: degrees * .pi / 180)

      draw(view, in: context)

      #expect(try abs(paintedArea(of: context) - side * side) <= 2 * side)
    }

    /// In pixels; one that is half transparent counts as a half.
    private func paintedArea(of context: CGContext) throws -> CGFloat {
      let bytesPerPixel = context.bitsPerPixel / context.bitsPerComponent
      let alphaOffset = bytesPerPixel - 1
      let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
      let alphas = (0..<context.height).flatMap { row in
        (0..<context.width).map { column in
          bytes[row * context.bytesPerRow + column * bytesPerPixel + alphaOffset]
        }
      }
      return alphas.reduce(0) { $0 + CGFloat($1) } / CGFloat(UInt8.max)
    }

    /// In pixels, of which a point has `scales` along each axis.
    private func paintedSize(
      ofACropOf bitmap: BitmapSize, in box: CGSize, scaledBy scales: CGSize
    ) throws -> CGSize? {
      let view = NativeMacImageView(image: redPicture(bitmap), draw: drawCommand(.crop), alpha: 1)
      view.place(in: CGRect(origin: .zero, size: box))
      let context = try bitmapContext(
        width: Int((box.width * scales.width).rounded(.up)),
        height: Int((box.height * scales.height).rounded(.up)))
      context.scaleBy(x: scales.width, y: scales.height)

      draw(view, in: context)

      return try PlacementPixels(#require(context.makeImage()), edgeSmoothing: .none)
        .paintedBounds(pixelsPerPoint: 1)?.size
    }

    private func redPicture(_ bitmap: BitmapSize) -> NSImage {
      NSImage(size: NSSize(width: bitmap.width, height: bitmap.height), flipped: false) { rect in
        NSColor.red.setFill()
        rect.fill()
        return true
      }
    }

    private func bitmapContext(width: Int, height: Int) throws -> CGContext {
      try #require(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func draw(_ view: NSView, in context: CGContext) {
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      view.draw(view.bounds)
    }

    /// A picture one point larger than its box loses its last row and column, not its first.
    @Test func aPictureThatIsCutOnOneSideShowsItsTopLeft() throws {
      let view = NativeMacImageView(image: try picture(.odd), draw: drawCommand(.none), alpha: 1)

      view.place(in: CGRect(x: 0, y: 0, width: 30, height: 30))

      let shownShare = 30.0 / 31.0
      #expect(
        view.layer?.contentsRect == CGRect(x: 0, y: 0, width: shownShare, height: shownShare))
      #expect(view.isFlipped)
    }

    /// The picture of a file does not depend on the screen of the machine that renders it.
    @Test func aRenderedFileHasAnUnscaledPictureOnWholePixels() throws {
      let scene = ImagePlacementScene(
        surroundings: .exact(.tall), scale: .none, bitmaps: [.landscape])
      let side = ImagePlacementDocument.side

      let png = try NativeAppKitWindowController.renderPNG(
        data: try ImagePlacementDocument.data(scene), pixelWidth: side, pixelHeight: side,
        density: 1)

      let painted = try PlacementPixels(
        #require(NSBitmapImageRep(data: png)?.cgImage), edgeSmoothing: .none)
      #expect(painted.difference(from: try placesOnPixels(scene)) == nil)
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

    @Test(arguments: ImageScale.allCases)
    func theImageKeepsItsLabelAndRole(scale: ImageScale) throws {
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.labelled(.landscape, scale))
      _ = try PlacementWindow.pixels(of: player)

      let element = try image(in: player)

      #expect(element.accessibilityRole() == .image)
    }

    @Test func aPicturesNameFollowsItsCommand() throws {
      let picture = try picture(.landscape)
      let (first, second) = (
        drawCommand(.fit, of: 1, described: "Mountains"),
        drawCommand(.fit, of: 2, described: "Sea")
      )
      let view = NativeMacImageView(image: picture, draw: first, alpha: 1)

      let firstNames = [view.accessibilityIdentifier(), view.accessibilityLabel()]
      view.update(image: picture, draw: second, alpha: 1)
      let secondNames = [view.accessibilityIdentifier(), view.accessibilityLabel()]
      view.update(image: picture, draw: drawCommand(.fit), alpha: 1)

      #expect(firstNames == ["rc-native-image-1", "Mountains"])
      #expect(secondNames == ["rc-native-image-2", "Sea"])
      #expect(!view.isAccessibilityElement())
    }

    /// Where the pictures of `scene` belong: a crop, and one that is not scaled, are a whole number
    /// of points long and from their box, `((int) width - dw) / 2` of ImageScaling.java:175.
    private func placesOnPixels(_ scene: ImagePlacementScene) throws -> [ImagePlace] {
      try scene.places().map { place in
        let bitmapSize = CGSize(width: place.bitmap.width, height: place.bitmap.height)
        guard scene.scale == .crop || place.picture.size == bitmapSize else { return place }
        let (width, height) = (Int(place.picture.width), Int(place.picture.height))
        var whole = place
        whole.picture = CGRect(
          x: place.box.minX + CGFloat((Int(place.box.width) - width) / 2),
          y: place.box.minY + CGFloat((Int(place.box.height) - height) / 2),
          width: CGFloat(width), height: CGFloat(height))
        return whole
      }
    }

    private func imageView(in view: NSView) -> NativeMacImageView? {
      view as? NativeMacImageView ?? view.subviews.lazy.compactMap(imageView(in:)).first
    }

    private func picture(_ size: BitmapSize) throws -> NSImage {
      let context = try #require(
        CGContext(
          data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      return NSImage(
        cgImage: try #require(context.makeImage()),
        size: NSSize(width: size.width, height: size.height))
    }

    private func drawCommand(
      _ scale: ImageScale, of imageID: Int = 1, described description: String? = nil
    ) -> NativeSwiftImageDrawSnapshot {
      NativeSwiftImageDrawSnapshot(
        imageID: imageID, sourceLeft: 0, sourceTop: 0, sourceRight: 0, sourceBottom: 0,
        destinationLeft: 0, destinationTop: 0, destinationRight: 0, destinationBottom: 0,
        scaleType: scale.rawValue, scaleFactor: 1, contentDescription: description,
        sourceIsWholeBitmap: true)
    }

    /// The size of the bitmap that `view`'s layer holds.
    private func shownBitmap(of view: NSView) throws -> BitmapSize {
      let contents = try #require(view.layer?.contents as CFTypeRef?)
      try #require(CFGetTypeID(contents) == CGImage.typeID)
      let bitmap = unsafeDowncast(contents, to: CGImage.self)
      return BitmapSize(width: bitmap.width, height: bitmap.height)
    }

    /// The accessibility element with the image's label.
    private func image(in player: NSView) throws -> any NSAccessibilityProtocol {
      try #require(
        (player.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == ImagePlacementDocument.label })
    }
  }

  /// A picture that counts how often it is drawn.
  @MainActor private final class CountedPicture {
    private(set) var drawCount = 0
    private(set) lazy var image: NSImage = {
      let image = NSImage(size: size, flipped: false) { [unowned self] rect in
        MainActor.assumeIsolated { drawCount += 1 }
        NSColor.red.setFill()
        rect.fill()
        return true
      }
      image.cacheMode = .never
      return image
    }()
    private let size: NSSize

    init(_ bitmap: BitmapSize) { size = NSSize(width: bitmap.width, height: bitmap.height) }
  }

  /// Deferred and never shown, so WindowServer has none.
  private final class OffscreenWindow: NSWindow {
    private let pixelsPerPoint: CGFloat

    init(contentSize: CGSize = .zero, pixelsPerPoint: CGFloat = 1) {
      self.pixelsPerPoint = pixelsPerPoint
      super.init(
        contentRect: CGRect(origin: .zero, size: contentSize), styleMask: .borderless,
        backing: .buffered, defer: true)
      isReleasedWhenClosed = false
    }

    override var backingScaleFactor: CGFloat { pixelsPerPoint }
  }

  /// The one window every scene is drawn in.
  @MainActor private enum PlacementWindow {
    private static let window = OffscreenWindow()

    /// What `player` paints at `width`×`height`, one pixel a point.
    static func pixels(
      of player: NSView, width: Int = ImagePlacementDocument.side,
      height: Int = ImagePlacementDocument.side
    ) throws -> PlacementPixels {
      let size = CGSize(width: width, height: height)
      return try pixels(of: player, sized: size, shown: CGRect(origin: .zero, size: size))
    }

    /// The part of the document `page` shows. A document has its own size in a view of any size, so
    /// it is the bitmap that has more pixels a point.
    /// Only a picture that is painted, a crop, has smoothed edges.
    static func pixels(
      of player: NSView, on page: PageScale, edgeSmoothing: EdgeSmoothing
    ) throws -> PlacementPixels {
      let document = CGFloat(ImagePlacementDocument.side)
      let shown = CGFloat(page.side)
      return try pixels(
        of: player, sized: CGSize(width: document, height: document),
        shown: CGRect(
          x: 0, y: player.isFlipped ? 0 : document - shown, width: shown, height: shown),
        pixelsPerPoint: page.pixelsPerPoint, edgeSmoothing: edgeSmoothing)
    }

    private static func pixels(
      of player: NSView, sized size: CGSize, shown: CGRect, pixelsPerPoint: Int = 1,
      edgeSmoothing: EdgeSmoothing = .none
    ) throws -> PlacementPixels {
      window.setContentSize(size)
      window.contentView = player
      defer { window.contentView = nil }
      player.frame = CGRect(origin: .zero, size: size)
      player.layoutSubtreeIfNeeded()
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(shown.width) * pixelsPerPoint,
          pixelsHigh: Int(shown.height) * pixelsPerPoint,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      bitmap.size = shown.size
      player.cacheDisplay(in: shown, to: bitmap)
      return try PlacementPixels(#require(bitmap.cgImage), edgeSmoothing: edgeSmoothing)
    }
  }
#endif
