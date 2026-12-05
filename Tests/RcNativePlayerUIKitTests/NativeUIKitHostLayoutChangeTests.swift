#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A host change that moves the layout (a resize, a layout trait) lands at once, while a change
  /// the content itself caused lets a running animation go on.
  @MainActor @Suite struct NativeUIKitHostLayoutChangeTests {
    @Test func aResizeOfAWrappingPlayerLandsAtOnce() async throws {
      let resized = sizeAnimationResizedViewport
      let player = try await settledWrappingPlayer()

      player.frame = CGRect(origin: .zero, size: resized)
      player.layoutIfNeeded()

      #expect(
        player.componentView(showing: NativeTestDocuments.boxID)?.frame.height == resized.height)
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    /// A wrapping player's height follows its document, so a host that resizes it to its new
    /// measured height mid-animation has not changed the layout itself: the animation goes on.
    @Test func aWrappingPlayerResizedToItsNewHeightKeepsAnimating() async throws {
      // Any height other than the box's initial one.
      let writtenBoxHeight: Float = 40
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxWithAHostHeight())
      player.contentSizing = .wrapContent
      player.resizeToItsMeasuredSize()
      try await player.writeHostValue(writtenBoxHeight, named: Documents.boxHeightName)

      player.resizeToItsMeasuredSize()

      #expect(player.frame.height == CGFloat(writtenBoxHeight), "the host follows the content")
      #expect(await player.requestsNextFrameOnceDemandSettles(), "the animation is still running")
    }

    /// A host that probes other proposals before laying a wrapping player out at its measured
    /// height still follows the document: the animation goes on.
    @Test func aWrappingPlayerProbedBeforeItsLayoutKeepsAnimating() async throws {
      // Any height other than the box's initial one, and a proposal shorter than both.
      let writtenBoxHeight: Float = 40
      let probedHeight: CGFloat = 1
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxWithAHostHeight())
      player.contentSizing = .wrapContent
      player.resizeToItsMeasuredSize()
      try await player.writeHostValue(writtenBoxHeight, named: Documents.boxHeightName)

      let measured = player.sizeThatFits(CGSize(width: player.bounds.width, height: 0))
      let probed = player.sizeThatFits(CGSize(width: player.bounds.width, height: probedHeight))
      player.frame.size = measured
      player.layoutIfNeeded()

      #expect(probed != measured, "the probe reports another size")
      #expect(await player.requestsNextFrameOnceDemandSettles(), "the animation is still running")
    }

    @Test func aSameSizeProbeDoesNotLandAWidthAnimation() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxWithAHostWidthFillingTheHeight())
      player.contentSizing = .wrapContent
      player.layoutIfNeeded()
      try await player.writeHostValue(
        UIKitSizeAnimation.otherWrittenWidth, named: Documents.measuredBoxWidthName)

      try #require(await player.requestsNextFrameOnceDemandSettles())
      let viewport = player.bounds.size
      #expect(player.sizeThatFits(viewport) == viewport)
      player.setNeedsLayout()
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

      #expect(await player.requestsNextFrameOnceDemandSettles())
    }

    /// A host that pins a wrapping player's height instead of taking its measured one changed the
    /// layout itself when it changes that height: it lands at once, as a width change does.
    @Test func aPinnedHeightChangeOfAWrappingPlayerLandsAtOnce() async throws {
      let pinnedHeight = sizeAnimationResizedViewport.height
      let player = try await settledWrappingPlayer()

      player.frame.size.height = pinnedHeight
      player.layoutIfNeeded()

      #expect(
        player.componentView(showing: NativeTestDocuments.boxID)?.frame.height == pinnedHeight)
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    /// A wrapping player at the document size whose box fills its height, after a write has
    /// landed: the next pass belongs to a frame that already laid the box out, so only a host
    /// change can land a new height there.
    private func settledWrappingPlayer() async throws -> RemoteComposeNativePlayerView {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxWithAHostWidthFillingTheHeight())
      player.contentSizing = .wrapContent
      player.layoutIfNeeded()
      try await player.writeHostValue(
        UIKitSizeAnimation.otherWrittenWidth, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)
      return player
    }

    typealias Documents = NativeSizeAnimationTestDocuments

    /// Dark Mode only repaints; text size, display scale, direction and bold text move the layout,
    /// and so does the first trait collection.
    @Test func onlyATraitThatMovesTheLayoutCountsAsAHostLayoutChange() {
      // A display scale other than the simulator's.
      let otherDisplayScale: CGFloat = 7
      let light = UITraitCollection(userInterfaceStyle: .light)
      let darkMode = UITraitCollection(userInterfaceStyle: .dark)
      let layoutTraits = [
        UITraitCollection(preferredContentSizeCategory: .extraExtraLarge),
        UITraitCollection(displayScale: otherDisplayScale),
        UITraitCollection(layoutDirection: .rightToLeft),
        UITraitCollection(legibilityWeight: .bold),
      ]

      #expect(!NativeLayoutAnimations.changesLayout(from: light, to: darkMode))
      for trait in layoutTraits {
        #expect(NativeLayoutAnimations.changesLayout(from: light, to: trait), "\(trait)")
      }
      #expect(NativeLayoutAnimations.changesLayout(from: nil, to: light))
    }

    /// A trait change that moves the layout lands a running animation on the next frame.
    @Test func aTextSizeChangeMidAnimationLandsIt() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: 1)

      try animated.player.shownDocumentView().traitCollectionDidChange(
        UITraitCollection(preferredContentSizeCategory: .extraExtraLarge))
      _ = try await animated.renderAnimationFrames(count: 1, fromStep: 1)

      #expect(try animated.showsTheWrittenWidth())
    }
  }
#endif
