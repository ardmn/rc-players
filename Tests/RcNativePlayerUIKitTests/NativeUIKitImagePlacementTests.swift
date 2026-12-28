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

    /// AndroidX adds paddings as `float`s: 0.2 and 0.8 are 1, so a size of 3 leaves one point.
    @Test func fractionalPaddingsLeaveTheWholePointAndroidXDraws() {
      let side: CGFloat = 3
      /// In `CGFloat` these two come out slightly above 1.
      let paddingsOfOnePoint: [Float] = [0.2, 0.8]
      var node = NativeLayoutNode(kind: .image)
      node.layoutModifiers = paddingsOfOnePoint.map { edge in
        .padding(left: edge, top: edge, right: edge, bottom: edge)
      }

      node.takeSizeAndPaddingOfChain()
      let content = NativeLayoutEngine(context: NativeLayoutContext()).contentRect(
        of: node, in: CGRect(x: 0, y: 0, width: side, height: side))

      #expect(content == CGRect(x: 1, y: 1, width: 1, height: 1))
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
