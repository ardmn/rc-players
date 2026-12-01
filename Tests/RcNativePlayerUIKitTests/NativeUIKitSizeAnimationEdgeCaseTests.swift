#if canImport(UIKit)
  import Foundation
  @testable import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Edge cases of size animation on the UIKit player: a document switch, Reduce Motion turned off
  /// again, leaving and returning to the window, a player sized by its content, graphics layers,
  /// offsets and a density change. Every motion must land exactly on its target.
  @MainActor @Suite struct NativeUIKitSizeAnimationEdgeCaseTests {
    private typealias Documents = NativeSizeAnimationTestDocuments

    private static let step = UIKitSizeAnimation.oracleStepSeconds
    /// Steps from the write's frame to one past the default motion's end.
    private static let stepsThroughTheMotion = 1...4
    private static let writtenWidth = CGFloat(UIKitSizeAnimation.otherWrittenWidth)
    private static let initialWidth = CGFloat(Documents.initialMeasuredBoxWidth)

    // MARK: - Document switch

    /// A new document is a new CoreDocument with its own components (the `new-doc-mid` oracle):
    /// it shows its own layout at once, with no motion carried from the old document.
    @Test func aDocumentLoadedMidAnimationShowsItsLayoutAtOnce() async throws {
      let switchOracle = try NativeSizeAnimationOracle.load(sizeAnimationNewDocumentOracle)
      let expectedWidth = try #require(
        switchOracle.expectedBounds[sizeAnimationHostChangeFrame - 1][
          UIKitSizeAnimation.componentID]
      ).width
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: 1)

      animated.player.load(
        try NativeSizeAnimationOracle.documentData(named: sizeAnimationNextDocumentName))
      try await animated.player.waitUntilTheDocumentOpens()
      try await animated.player.renderAndInstallFrame(atSeconds: 2 * Self.step)

      let shown = try #require(animated.player.shownBoxWidth)
      #expect(abs(shown - expectedWidth) <= sizeAnimationBoundsTolerance, "shown \(shown)")
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    // MARK: - Reduce Motion

    /// Reduce Motion snaps a write (AndroidX with animations off, Component.java:777); with it off
    /// again, the next write animates.
    @Test func turningReduceMotionOffAgainAnimatesTheNextWrite() async throws {
      let player = try await Self.openedPlayer(Documents.boxFollowingAMeasuredWidth())
      player.reducesMotion = { true }
      try await player.writeBoxWidth(UIKitSizeAnimation.otherWrittenWidth)
      let snapped = try #require(player.shownBoxWidth)

      player.reducesMotion = { false }
      try await player.writeBoxWidth(Documents.initialMeasuredBoxWidth)
      try await player.renderAndInstallFrame(atSeconds: Self.step)
      let animated = try #require(player.shownBoxWidth)

      #expect(snapped == Self.writtenWidth)
      #expect(animated > Self.writtenWidth && animated < Self.initialWidth, "\(animated)")
    }

    // MARK: - Leaving the window

    /// Leaving the window mid-motion and returning lands the box (or resumes it from where it was,
    /// never from the origin), and a later write animates again on the returned player.
    @Test func returningToTheWindowMidAnimationLandsAndAnimatesTheNextWrite() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      let midMotion = try #require(try await animated.renderAnimationFrames(count: 1).first)

      animated.player.removeFromSuperview()
      window.addSubview(animated.player)
      let afterReturn = try #require(
        try await animated.renderAnimationFrames(count: 1, fromStep: 1).first)
      _ = try await animated.renderAnimationFrames(count: 2, fromStep: 2)
      let landed = try animated.showsTheWrittenWidth()
      try await animated.player.writeHostValue(Documents.initialMeasuredBoxWidth)

      #expect(afterReturn >= midMotion && afterReturn <= CGFloat(animated.writtenWidth))
      #expect(landed)
      #expect(await animated.player.requestsNextFrameOnceDemandSettles())
    }

    // MARK: - Sized by its content

    /// A player that wraps its content animates the box's height while it follows it each frame,
    /// never measures a non-finite or negative size, and ends as tall as the written height.
    @Test func aPlayerSizedByItsContentAnimatesAndEndsAtTheWrittenHeight() async throws {
      let writtenHeight = Documents.boxHeight * Self.heightGrowth
      let player = try await Self.openedPlayer(Documents.boxWithAHostHeight())
      player.contentSizing = .wrapContent
      try await player.waitUntilTheDocumentOpens()
      player.resizeToItsMeasuredSize()

      try await player.writeHostValue(writtenHeight, named: Documents.boxHeightName)
      player.resizeToItsMeasuredSize()
      var frames: [(player: CGSize, box: CGFloat)] = []
      for step in Self.stepsThroughTheMotion {
        try await player.renderAndInstallFrame(atSeconds: TimeInterval(step) * Self.step)
        player.resizeToItsMeasuredSize()
        let box = try #require(player.componentView(showing: UIKitSizeAnimation.componentID))
        frames.append((player.frame.size, box.frame.height))
      }

      let boxHeights = frames.map(\.box)
      #expect(
        frames.allSatisfy { $0.player.height.isFinite && $0.player.height >= 0 }, "\(frames)")
      #expect(
        boxHeights.contains { $0 > CGFloat(Documents.boxHeight) && $0 < CGFloat(writtenHeight) },
        "\(boxHeights)")
      #expect(boxHeights.last == CGFloat(writtenHeight))
      #expect(frames.last?.player.height == CGFloat(writtenHeight))
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    /// How many times its first height the wrapped box grows to: any growth.
    private static let heightGrowth: Float = 4

    // MARK: - Graphics layers

    /// A graphics layer only paints, so the box's own bounds (not its rotated frame) carry the
    /// layout size: its filling child matches them every frame and both land on the written size.
    @Test func aRotatedBoxAnimatesItsBoundsAndItsChildMatchesThem() async throws {
      let quarterTurn: [Documents.GraphicsLayerAttribute] = [
        (NativeSwiftGraphicsLayerAttribute.rotationZ, Self.quarterTurnDegrees)
      ]
      let player = try await Self.openedPlayer(
        Documents.boxWithAFillingChild(graphicsLayer: quarterTurn))

      try await player.writeBoxWidth(UIKitSizeAnimation.otherWrittenWidth)
      var frames: [(box: CGSize, child: CGSize)] = []
      for step in Self.stepsThroughTheMotion {
        try await player.renderAndInstallFrame(atSeconds: TimeInterval(step) * Self.step)
        let box = try #require(player.componentView(showing: UIKitSizeAnimation.componentID))
        let child = try #require(player.componentView(showing: Documents.fillingChildID))
        frames.append((box.bounds.size, child.frame.size))
      }

      let written = CGSize(width: Self.writtenWidth, height: CGFloat(Documents.boxHeight))
      #expect(
        frames.allSatisfy {
          abs($0.box.width - $0.child.width) <= sizeAnimationBoundsTolerance
            && abs($0.box.height - $0.child.height) <= sizeAnimationBoundsTolerance
        }, "\(frames)")
      #expect(
        frames.contains { $0.box.width > Self.writtenWidth && $0.box.width < Self.initialWidth })
      #expect(frames.last?.box == written)
      #expect(frames.last?.child == written)
    }

    private static let quarterTurnDegrees: Float = 90

    // MARK: - Offsets

    /// AndroidX translates by the offset when painting (OffsetModifierOperation.java:109-117), so
    /// a written offset shows on its own frame and starts no motion.
    @Test func anOffsetWriteShowsAtOnceWithoutAMotion() async throws {
      let player = try await Self.openedPlayer(Documents.boxWithAHostWidthAndOffset())

      try await player.writeHostValue(Self.writtenOffset, named: Documents.offsetXName)

      let box = try #require(player.componentView(showing: UIKitSizeAnimation.componentID))
      #expect(abs(box.frame.minX - CGFloat(Self.writtenOffset)) <= sizeAnimationBoundsTolerance)
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    /// Any offset other than 0.
    private static let writtenOffset: Float = 15

    // MARK: - Density

    /// A host density change reloads the document, which shows its layout at once. This checks the
    /// reload only: without Android compatibility the density does not change the geometry.
    @Test func aHostDensityChangeMidAnimationReloadsAndShowsTheLayoutAtOnce() async throws {
      let midMotion = try await DensityOracleMidMotion.opened(androidCompatibility: .disabled)

      midMotion.player.configureHostDensity(midMotion.changedDensity)
      try await midMotion.player.waitUntilTheDocumentOpens()
      try await midMotion.player.renderAndInstallFrame(atSeconds: 2 * Self.step)

      #expect(try midMotion.player.showsBoxWidth(midMotion.writtenWidth))
      #expect(await !midMotion.player.requestsNextFrameOnceDemandSettles())
    }

    /// A playback density change lands a running motion. AndroidX's view reads density only with a
    /// new document or attach (RemoteComposeView.java:316-317, 361-362), and Android recreates the
    /// view on a density change, so its first layout shows the change at once (Component.java:776).
    /// The core oracle sets density mid-play, which the view never does. Here a fit player under
    /// Android compatibility is shrunk to 1/density of the document.
    @Test func aPlaybackDensityChangeMidAnimationLandsTheMotionAtOnce() async throws {
      let midMotion = try await DensityOracleMidMotion.opened(androidCompatibility: .enabled)

      let playbackScale = 1 / CGFloat(midMotion.changedDensity)
      midMotion.player.frame.size = sizeAnimationDocumentSize.applying(
        CGAffineTransform(scaleX: playbackScale, y: playbackScale))
      midMotion.player.layoutIfNeeded()
      let shownAtOnce = try #require(midMotion.player.shownBoxWidth)
      try await midMotion.player.renderAndInstallFrame(atSeconds: 2 * Self.step)

      let target = CGFloat(midMotion.widthAtTheChangedDensity)
      #expect(abs(shownAtOnce - target) <= sizeAnimationBoundsTolerance, "\(shownAtOnce)")
      #expect(try midMotion.player.showsBoxWidth(midMotion.widthAtTheChangedDensity))
      #expect(await !midMotion.player.requestsNextFrameOnceDemandSettles())
    }

    // MARK: - Helpers

    /// A window-less player showing `document`, its host rendering frame 0.
    private static func openedPlayer(_ document: Data) async throws
      -> RemoteComposeNativePlayerView
    {
      try await RemoteComposeNativePlayerView.openedWithoutAWindow(documentBytes: document)
    }
  }

  /// A player showing the `density-mid-step100` oracle's document one frame into the motion its
  /// host write starts, with the oracle's written width and changed density.
  @MainActor private struct DensityOracleMidMotion {
    let player: RemoteComposeNativePlayerView
    /// The dp width the oracle's host writes.
    let writtenWidth: Float
    /// The density the oracle changes to mid-motion.
    let changedDensity: Float
    /// The written width at the changed density: the oracle's final width.
    let widthAtTheChangedDensity: Float

    static func opened(
      androidCompatibility: RemoteComposeNativePlayerAndroidCompatibility
    ) async throws -> DensityOracleMidMotion {
      let oracle = try NativeSizeAnimationOracle.load(SizeAnimationOracleName.densityMidAnimation)
      let initialWidth = try #require(oracle.expectedBounds.first?[UIKitSizeAnimation.componentID])
        .width
      let finalWidth = try #require(oracle.expectedBounds.last?[UIKitSizeAnimation.componentID])
        .width
      let midMotion = DensityOracleMidMotion(
        player: try await RemoteComposeNativePlayerView.openedWithoutAWindow(
          documentBytes: oracle.documentData(), androidCompatibility: androidCompatibility),
        writtenWidth: try #require(oracle.hostValueWrites.min { $0.key < $1.key }?.value),
        changedDensity: try #require(oracle.densityChanges.min { $0.key < $1.key }?.value),
        widthAtTheChangedDensity: Float(finalWidth))
      try await midMotion.player.writeHostValue(midMotion.writtenWidth)
      try await midMotion.player.renderAndInstallFrame(
        atSeconds: UIKitSizeAnimation.oracleStepSeconds)

      let shown = try #require(midMotion.player.shownBoxWidth)
      try #require(
        shown > initialWidth && shown < CGFloat(midMotion.writtenWidth), "not mid-motion: \(shown)")
      return midMotion
    }
  }

  extension RemoteComposeNativePlayerView {
    /// Writes `width` to the float named `NativeSizeAnimationTestDocuments.measuredBoxWidthName`
    /// and lays out the frame the write produces.
    fileprivate func writeBoxWidth(_ width: Float) async throws {
      try await writeHostValue(width, named: NativeSizeAnimationTestDocuments.measuredBoxWidthName)
    }
  }
#endif
