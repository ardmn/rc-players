#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The UIKit player draws the picture of an image component by its scale type in the box inside
  /// its padding, and nothing outside that box.
  @MainActor @Suite(.serialized) struct NativeUIKitImagePlacementTests {
    @Test(arguments: ImagePlacementScene.scaling)
    func aPictureIsScaledByItsScaleType(scene: ImagePlacementScene) async throws {
      let places = try scene.places()
      let player = try await openedPlayer(ImagePlacementDocument.data(scene))

      let painted = try pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    @Test(arguments: ImagePlacementScene.padding)
    func aPictureStaysInsideItsPadding(scene: ImagePlacementScene) async throws {
      let places = try scene.places()
      let player = try await openedPlayer(ImagePlacementDocument.data(scene))

      let painted = try pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    /// A length that is a fraction, or that `float` and `Double` sums leave a little apart, costs
    /// the picture nothing.
    @Test(arguments: FractionalImage.all)
    func aPictureOfAFractionalLengthIsNotCut(image: FractionalImage) async throws {
      let pixelsPerPoint = 8
      let player = try await openedPlayer(ImagePlacementDocument.data(image))

      let painted = try pixels(of: player, enlargedBy: pixelsPerPoint, scale: 1)

      #expect(try image.difference(from: painted, pixelsPerPoint: CGFloat(pixelsPerPoint)) == nil)
    }

    /// UIKit itself draws a turned picture in whole points only.
    @Test(arguments: StoredOrientation.allCases, FractionalImage.photos)
    func aPhotoOfAFractionalLengthKeepsToItsBox(
      orientation: StoredOrientation, image: FractionalImage
    ) async throws {
      let pixelsPerPoint = 8
      let photo = try ImagePlacementDocument.data(image, stored: orientation)
      let player = try await openedPlayer(photo)

      let painted = try pixels(of: player, enlargedBy: pixelsPerPoint, scale: 1)

      #expect(try image.difference(from: painted, pixelsPerPoint: CGFloat(pixelsPerPoint)) == nil)
    }

    /// The part a photo is cut to is the part seen, not the same corner of its stored pixels.
    @Test(arguments: StoredOrientation.allCases, ImageScale.allCases)
    func aPhotoStoredTurnedIsCutAsItIsSeen(
      orientation: StoredOrientation, scale: ImageScale
    ) async throws {
      for content in [ContentSize.square, .wide, .tall] {
        let scene = ImagePlacementScene(
          surroundings: .exact(content), scale: scale, bitmaps: [.landscape])
        let places = try scene.places()
        let player = try await openedPlayer(
          ImagePlacementDocument.photo(orientation, content: content, scale))

        let painted = try pixels(of: player)

        #expect(painted.difference(from: places) == nil, "\(content)")
      }
    }

    /// Before measure version 5 the scale type is not read: a picture is stretched over its frame,
    /// one stored turned too.
    @Test(arguments: StoredOrientation.allCases)
    func aPhotoInAnOldDocumentFillsItsFrame(orientation: StoredOrientation) async throws {
      let places = try ImagePlacementScene(
        surroundings: .exact(.wide), scale: .fillBounds, bitmaps: [.landscape]
      ).places()
      let player = try await openedPlayer(
        ImagePlacementDocument.photo(
          orientation, content: .wide, .crop,
          measureVersion: NativeSwiftMeasureVersion.enforceConstraints))

      let painted = try pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    /// A picture one point too large for its box loses half a point at each end, as it is seen.
    @Test(arguments: StoredOrientation.allCases)
    func theOddPointIsCutOffHalfAtEachEnd(orientation: StoredOrientation) async throws {
      let places = try ImagePlacementScene.oddPoint.places()
      let player = try await openedPlayer(
        ImagePlacementDocument.photo(orientation, of: .odd, content: .even, .none))

      let painted = try pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    @Test(arguments: ImageScale.allCases)
    func aDocumentOnALargerScreenEnlargesItsPictureWithIt(scale: ImageScale) async throws {
      let scene = ImagePlacementScene(
        surroundings: .exact(.square), scale: scale, bitmaps: [.landscape])
      let places = try scene.places()
      let player = try await openedPlayer(ImagePlacementDocument.data(scene))

      let painted = try pixels(of: player, enlargedBy: 2)

      #expect(painted.difference(from: places) == nil)
    }

    @Test func aPlayerThatLoadsAnotherImageDrawsItInItsPlace() async throws {
      let player = try await openedPlayer(
        ImagePlacementDocument.data(ImagePlacementScene.reloads[0]))
      for (step, scene) in ImagePlacementScene.reloads.enumerated() {
        let places = try scene.places()
        player.load(try ImagePlacementDocument.data(scene))
        try await settled(player)

        let painted = try pixels(of: player)

        #expect(painted.difference(from: places) == nil, "step \(step): \(scene.testDescription)")
      }
    }

    /// The view of a picture outlives a document, whatever measure version either declares.
    @Test func aPlayerThatLoadsAnotherMeasureVersionDrawsAsAPlayerOpenedWithIt() async throws {
      let scene = ImagePlacementScene(
        surroundings: .exact(.square), scale: .crop, bitmaps: [.landscape])
      let places = try scene.places()
      let version4 = try ImagePlacementDocument.data(
        scene, measureVersion: NativeSwiftMeasureVersion.enforceConstraints)
      let version5 = try ImagePlacementDocument.data(scene)
      let openedInVersion4 = try pixels(of: try await openedPlayer(version4))
      let player = try await openedPlayer(version5)

      player.load(version4)
      try await settled(player)
      let inVersion4 = try pixels(of: player)
      player.load(version5)
      try await settled(player)
      let inVersion5 = try pixels(of: player)

      #expect(inVersion4 == openedInVersion4)
      #expect(inVersion5.difference(from: places) == nil)
      withKnownIssue("Measure version 4 stretches a picture and does not scale it") {
        #expect(inVersion4.difference(from: places) == nil)
      }
    }

    @Test func aStretchedPictureShowsAllOfItAfterACrop() {
      let wide = CGRect(x: 0, y: 0, width: 80, height: 40)
      let bitmap = UIGraphicsImageRenderer(bounds: wide).image { _ in }
      let crop = NativeImageDraw(
        imageID: 0, source: wide, destination: wide,
        scaleType: ImageScale.crop.rawValue, scaleFactor: 1, contentDescription: nil)
      let picture = NativeImageView(image: bitmap, draw: crop, alpha: 1)
      let box = CGRect(x: 0, y: 0, width: 80, height: 80)
      picture.place(in: box, isScaled: true)
      #expect(picture.layer.contentsRect == CGRect(x: 0.25, y: 0, width: 0.5, height: 1))

      picture.place(in: box, isScaled: false)

      #expect(picture.frame == box)
      #expect(picture.layer.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test(arguments: ImageScale.allCases)
    func aResizedPictureIsScaledAgain(scale: ImageScale) async throws {
      let player = try await openedPlayer(ImagePlacementDocument.sized(.landscape, scale))
      for (step, content) in ImagePlacementScene.resizes.enumerated() {
        let scene = ImagePlacementScene(
          surroundings: .exact(content), scale: scale,
          bitmaps: [.landscape])
        let places = try scene.places()

        for (name, length) in [
          (ImagePlacementDocument.widthName, content.width),
          (ImagePlacementDocument.heightName, content.height),
        ] {
          #expect(await player.setFloat(Float(length), for: name))
        }
        let painted = try pixels(of: player)

        #expect(painted.difference(from: places) == nil, "step \(step): \(scene.testDescription)")
      }
    }

    @Test(arguments: ImageScale.allCases)
    func aNewAlphaLeavesThePictureInItsPlace(scale: ImageScale) async throws {
      let places = try ImagePlacementScene(
        surroundings: .exact(.square), scale: scale, bitmaps: [.landscape]
      ).places()
      let player = try await openedPlayer(ImagePlacementDocument.fading(.landscape, scale))
      let opaque = try pixels(of: player)

      #expect(
        await player.setFloat(
          ImagePlacementDocument.fadedAlpha, for: ImagePlacementDocument.alphaName))
      let faded = try pixels(of: player)

      #expect(opaque.difference(from: places) == nil)
      #expect(faded.difference(from: places, alpha: ImagePlacementDocument.fadedAlpha) == nil)
    }

    @Test(arguments: ImageScale.allCases)
    func theImageKeepsItsLabelAndTrait(scale: ImageScale) async throws {
      let player = try await openedPlayer(ImagePlacementDocument.labelled(.landscape, scale))
      _ = try pixels(of: player)

      let element = try #require(
        accessibilityElements(in: player).first {
          $0.accessibilityLabel == ImagePlacementDocument.label
        })

      #expect(element.accessibilityTraits.contains(.image))
    }

    private func openedPlayer(_ document: Data) async throws -> RemoteComposeNativePlayerView {
      var failure: RemoteComposeNativePlayerError?
      let player = RemoteComposeNativePlayerView(
        data: document, resourceResolver: nil, onError: { failure = $0 })
      try await settled(player)
      if let failure { throw failure }
      return player
    }

    private func settled(_ player: RemoteComposeNativePlayerView) async throws {
      try await waitUntil("the document opens") { !player.isOpeningDocument && !player.isBusy }
    }

    /// What `player` paints on a screen `factor` times the document's size, `scale` pixels for each
    /// of the screen's points; one for each of the document's by default.
    private func pixels(
      of player: UIView, enlargedBy factor: Int = 1, scale: CGFloat? = nil
    ) throws -> PlacementPixels {
      let side = ImagePlacementDocument.side * factor
      player.frame = CGRect(x: 0, y: 0, width: side, height: side)
      player.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = scale ?? 1 / CGFloat(factor)
      let image = UIGraphicsImageRenderer(bounds: player.bounds, format: format).image {
        player.layer.render(in: $0.cgContext)
      }
      return try PlacementPixels(renderedLayer: #require(image.cgImage))
    }

    /// Every element VoiceOver visits in `container`, in order.
    private func accessibilityElements(in container: NSObject) -> [NSObject] {
      if container.isAccessibilityElement { return [container] }
      let listed = container.accessibilityElements?.compactMap { $0 as? NSObject }
      return (listed ?? (container as? UIView)?.subviews ?? []).flatMap(accessibilityElements)
    }
  }
#endif
