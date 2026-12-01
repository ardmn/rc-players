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
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: NativeTestDocuments.fillingBox())
      player.contentSizing = .wrapContent
      player.layoutIfNeeded()

      player.frame = CGRect(origin: .zero, size: resized)
      player.layoutIfNeeded()

      #expect(player.componentView(showing: NativeTestDocuments.boxID)?.frame.size == resized)
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    /// A wrapping player's height follows its document, so a host that resizes it to a new content
    /// height mid-animation has not changed the layout itself: the animation goes on.
    @Test func aWrappingPlayerResizedToItsNewHeightKeepsAnimating() async throws {
      // Any change of the height: the content's own, not the host's.
      let contentHeightChange: CGFloat = 20
      let animated = try await WidthOraclePlayer.opened()
      animated.player.contentSizing = .wrapContent
      animated.player.layoutIfNeeded()
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: 1)

      animated.player.frame.size.height += contentHeightChange
      animated.player.layoutIfNeeded()

      #expect(
        await animated.player.requestsNextFrameOnceDemandSettles(), "the animation is still running"
      )
    }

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
