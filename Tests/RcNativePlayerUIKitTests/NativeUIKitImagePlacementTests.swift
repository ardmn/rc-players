#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The UIKit player draws the picture of an image component where AndroidX's player draws it:
  /// scaled by its scale type in the box inside its padding, and nothing outside that box.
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

    /// A picture is cut to whole points of what AndroidX's `float` sums leave of its image.
    @Test(arguments: FractionalImage.all)
    func aPictureIsCutToWholePointsAsInAndroidX(image: FractionalImage) async throws {
      let player = try await openedPlayer(ImagePlacementDocument.data(image))

      let painted = try pixels(of: player)

      let start = CGFloat(ImagePlacementDocument.inset) + image.start
      let side = CGFloat(image.pictureSide)
      let picture = CGRect(x: start, y: start, width: side, height: side)
      // A picture that starts within a pixel paints a part of it.
      #expect(painted.paintedBounds == (picture.isEmpty ? nil : picture.integral))
    }

    /// The part a photo is cut to is the part seen, not the same corner of its stored pixels.
    @Test(arguments: StoredOrientation.allCases, ImageScale.allCases)
    func aPhotoStoredTurnedIsCutAsItIsSeen(
      orientation: StoredOrientation, scale: ImageScale
    ) async throws {
      for content in [ContentSize.wide, .tall] {
        let scene = ImagePlacementScene(
          surroundings: .exact(content), scale: scale, bitmaps: [.landscape])
        let places = try scene.places()
        let player = try await openedPlayer(
          ImagePlacementDocument.photo(orientation, content: content, scale))

        let painted = try pixels(of: player)

        #expect(painted.difference(from: places) == nil, "\(content)")
      }
    }

    /// AndroidX cuts the odd point off the end of the picture (ImageScaling.java:163-221), so the
    /// edge between its colours, in the 16th column and row, does not move.
    @Test(arguments: StoredOrientation.allCases)
    func theOddPointIsCutOffTheEndSeen(orientation: StoredOrientation) async throws {
      let player = try await openedPlayer(
        ImagePlacementDocument.photo(orientation, of: .odd, content: .even, .none))
      let start = Int(ImagePlacementDocument.inset)
      let half = BitmapSize.odd.width / 2

      let painted = try pixels(of: player)

      #expect(painted.colour(x: start + half - 1, y: start) == .topLeft)
      #expect(painted.colour(x: start + half, y: start) == .topRight)
      #expect(painted.colour(x: start, y: start + half - 1) == .topLeft)
      #expect(painted.colour(x: start, y: start + half) == .bottomLeft)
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
      withKnownIssue("Measure version 4 stretches a picture; AndroidX scales it") {
        #expect(inVersion4.difference(from: places) == nil)
      }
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

    /// What `player` paints on a screen `factor` times the document's size, one pixel for each of
    /// the document's points.
    private func pixels(of player: UIView, enlargedBy factor: Int = 1) throws -> PlacementPixels {
      let side = ImagePlacementDocument.side * factor
      player.frame = CGRect(x: 0, y: 0, width: side, height: side)
      player.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1 / CGFloat(factor)
      let image = UIGraphicsImageRenderer(bounds: player.bounds, format: format).image {
        player.layer.render(in: $0.cgContext)
      }
      return try PlacementPixels(#require(image.cgImage))
    }

    /// Every element VoiceOver visits in `container`, in order.
    private func accessibilityElements(in container: NSObject) -> [NSObject] {
      if container.isAccessibilityElement { return [container] }
      let listed = container.accessibilityElements?.compactMap { $0 as? NSObject }
      return (listed ?? (container as? UIView)?.subviews ?? []).flatMap(accessibilityElements)
    }
  }
#endif
