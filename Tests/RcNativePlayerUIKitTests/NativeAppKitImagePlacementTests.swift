#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit player draws the picture of an image component where AndroidX's player draws it:
  /// scaled by its scale type in the box inside its padding, and nothing outside that box.
  @MainActor @Suite(.serialized) struct NativeAppKitImagePlacementTests {
    @Test(arguments: ImagePlacementScene.scaling)
    func aPictureIsScaledByItsScaleType(scene: ImagePlacementScene) throws {
      let places = try scene.places()
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene))

      let painted = try PlacementWindow.pixels(of: player)

      #expect(painted.difference(from: places) == nil)
    }

    @Test(arguments: ImagePlacementScene.padding)
    func aPictureStaysInsideItsPadding(scene: ImagePlacementScene) throws {
      let places = try scene.places()
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene))

      let painted = try PlacementWindow.pixels(of: player)

      withKnownIssue("Measure version 4 leaves padding before a size out of the component's size") {
        #expect(painted.difference(from: places) == nil)
      } when: {
        scene.hasAnotherSizeInThePlayers
      }
    }

    @Test func aHostThatLoadsAnotherImageDrawsItInItsPlace() throws {
      let host = NativeMacRepresentableHost()
      for (step, scene) in ImagePlacementScene.reloads.enumerated() {
        let places = try scene.places()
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
        let places = try scene.places()

        let painted = try PlacementWindow.pixels(
          of: player, width: content.width + 2 * ImagePlacementDocument.inset,
          height: content.height + 2 * ImagePlacementDocument.inset)

        #expect(painted.difference(from: places) == nil, "step \(step): \(scene.testDescription)")
      }
    }

    @Test(arguments: ImageScale.allCases)
    func aNewAlphaLeavesThePictureInItsPlace(scale: ImageScale) throws {
      let places = try ImagePlacementScene(
        surroundings: .exact(.square), scale: scale, bitmaps: [.landscape]
      ).places()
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

    /// The accessibility element with the image's label.
    private func image(in player: NSView) throws -> any NSAccessibilityProtocol {
      try #require(
        (player.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == ImagePlacementDocument.label })
    }
  }

  /// The one window every scene is drawn in: deferred and never shown, so WindowServer has none.
  @MainActor private enum PlacementWindow {
    private static let window: NSWindow = {
      let window = NSWindow(
        contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      return window
    }()

    /// What `player` paints at `width`×`height`, one pixel a point.
    static func pixels(
      of player: NSView, width: Int = ImagePlacementDocument.side,
      height: Int = ImagePlacementDocument.side
    ) throws -> PlacementPixels {
      let size = CGSize(width: width, height: height)
      window.setContentSize(size)
      window.contentView = player
      defer { window.contentView = nil }
      player.frame = CGRect(origin: .zero, size: size)
      player.layoutSubtreeIfNeeded()
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0))
      bitmap.size = size
      player.cacheDisplay(in: player.bounds, to: bitmap)
      return try PlacementPixels(#require(bitmap.cgImage))
    }
  }
#endif
