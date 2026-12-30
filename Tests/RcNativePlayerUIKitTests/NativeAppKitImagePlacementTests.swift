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
    func placesOnPixels(_ scene: ImagePlacementScene) throws -> [ImagePlace] {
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

    func imageView(in view: NSView) -> NativeMacImageView? {
      view as? NativeMacImageView ?? view.subviews.lazy.compactMap(imageView(in:)).first
    }

    func picture(_ size: BitmapSize) throws -> NSImage {
      let context = try #require(
        CGContext(
          data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      return NSImage(
        cgImage: try #require(context.makeImage()),
        size: NSSize(width: size.width, height: size.height))
    }

    func drawCommand(
      _ scale: ImageScale, of imageID: Int = 1, described description: String? = nil
    ) -> NativeSwiftImageDrawSnapshot {
      NativeSwiftImageDrawSnapshot(
        imageID: imageID, sourceLeft: 0, sourceTop: 0, sourceRight: 0, sourceBottom: 0,
        destinationLeft: 0, destinationTop: 0, destinationRight: 0, destinationBottom: 0,
        scaleType: scale.rawValue, scaleFactor: 1, contentDescription: description,
        sourceIsWholeBitmap: true)
    }

    /// The size of the bitmap that `view`'s layer holds.
    func shownBitmap(of view: NSView) throws -> BitmapSize {
      let contents = try #require(view.layer?.contents as CFTypeRef?)
      try #require(CFGetTypeID(contents) == CGImage.typeID)
      let bitmap = unsafeDowncast(contents, to: CGImage.self)
      return BitmapSize(width: bitmap.width, height: bitmap.height)
    }

    /// The accessibility element with the image's label.
    func image(in player: NSView) throws -> any NSAccessibilityProtocol {
      try #require(
        (player.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == ImagePlacementDocument.label })
    }
  }
#endif
