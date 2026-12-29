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
      let window = PixelWindow(pixelsPerPoint: 2)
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

    /// A crop is painted and any other picture is its layer's, in the same place of the same view.
    @Test func aPictureThatBecomesACropAndBackIsShownEachTime() throws {
      let box = CGRect(x: 0, y: 0, width: 60, height: 40)
      let picture = try picture(.landscape)
      let view = NativeMacImageView(image: picture, draw: drawCommand(.fit), alpha: 1)
      let window = PixelWindow(pixelsPerPoint: 2)
      window.contentView?.addSubview(view)
      func isLayersPicture(as scale: ImageScale) -> Bool {
        view.update(image: picture, draw: drawCommand(scale), alpha: 1)
        view.place(in: box)
        view.displayIfNeeded()
        let contents = view.layer?.contents as CFTypeRef?
        return contents.map(CFGetTypeID) == CGImage.typeID
      }

      #expect(isLayersPicture(as: .fit))
      #expect(!isLayersPicture(as: .crop))
      #expect(isLayersPicture(as: .fit))
    }

    /// The layer cuts its picture: a box of another size does not need the bitmap again.
    @Test func anotherPartOfThePictureIsNotDrawnAgain() throws {
      let view = NativeMacImageView(
        image: try picture(.landscape), draw: drawCommand(.none), alpha: 1)
      let window = PixelWindow(pixelsPerPoint: 2)
      window.contentView?.addSubview(view)
      view.place(in: CGRect(x: 0, y: 0, width: 30, height: 20))
      view.displayIfNeeded()

      view.place(in: CGRect(x: 0, y: 0, width: 15, height: 20))

      #expect(!view.needsDisplay)
      #expect(
        view.layer?.contentsRect == CGRect(x: 0.375, y: 0.25, width: 0.25, height: 0.5))
    }

    /// Between two pixels each of the picture's own would be a mixture of two.
    @Test func aPictureOfItsOwnSizeStandsOnWholePixelsOfItsScreen() throws {
      let view = NativeMacImageView(
        image: try picture(.square), draw: drawCommand(.none), alpha: 1)
      let component = PictureComponent(view, size: CGSize(width: 77, height: 77))
      func frame(pixelsPerPoint: CGFloat) -> CGRect {
        let window = PixelWindow(pixelsPerPoint: pixelsPerPoint)
        window.contentView?.addSubview(component)
        component.layoutSubtreeIfNeeded()
        return view.frame
      }

      #expect(frame(pixelsPerPoint: 2) == CGRect(x: 22.5, y: 22.5, width: 32, height: 32))
      #expect(frame(pixelsPerPoint: 1) == CGRect(x: 23, y: 23, width: 32, height: 32))
      #expect(frame(pixelsPerPoint: 2) == CGRect(x: 22.5, y: 22.5, width: 32, height: 32))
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

    /// Where the pictures of `scene` belong on a page of one pixel a point: one that is not scaled
    /// is on whole pixels. AppKit rounds in the window's coordinates, where y goes up.
    private func placesOnPixels(_ scene: ImagePlacementScene) throws -> [ImagePlace] {
      try scene.places().map { place in
        let bitmapSize = CGSize(width: place.bitmap.width, height: place.bitmap.height)
        guard place.picture.size == bitmapSize else { return place }
        var aligned = place
        aligned.picture.origin = CGPoint(
          x: (place.picture.minX + 0.5).rounded(.down), y: (place.picture.minY - 0.5).rounded(.up))
        return aligned
      }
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

  /// Places its picture in all of its bounds, as a component does.
  private final class PictureComponent: NSView {
    private let picture: NativeMacImageView

    init(_ picture: NativeMacImageView, size: CGSize) {
      self.picture = picture
      super.init(frame: CGRect(origin: .zero, size: size))
      addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("not made from an archive")
    }

    override func layout() {
      super.layout()
      picture.place(in: bounds)
    }
  }

  /// A window on a screen of so many pixels a point, whatever screen the machine has: deferred and
  /// never shown, so WindowServer has none.
  private final class PixelWindow: NSWindow {
    private let pixelsPerPoint: CGFloat

    init(pixelsPerPoint: CGFloat) {
      self.pixelsPerPoint = pixelsPerPoint
      super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
      isReleasedWhenClosed = false
    }

    override var backingScaleFactor: CGFloat { pixelsPerPoint }
  }

  /// The one window every scene is drawn in.
  @MainActor private enum PlacementWindow {
    private static let window = PixelWindow(pixelsPerPoint: 1)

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
