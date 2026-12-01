#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Who drives an animation's frames (the host's `renderFrame(at:)` or the player's display
  /// link), on which clock, and when the player stops asking for them.
  @MainActor @Suite struct NativeUIKitSizeAnimationFrameDrivingTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// Off screen nothing drives frames, so unless the host renders them a write shows at once, as
    /// it did before size animations.
    @Test func aWriteToAPlayerWithoutAWindowOrRenderedFramesShowsAtOnce() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)

      try await animated.writeTheOracleWidth()

      #expect(try animated.showsTheWrittenWidth())
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// A host's frames drive the document they render: after another document loads, a write
    /// shows at once until the host renders that document, instead of waiting for frames that may
    /// never come.
    @Test func aWriteToAnotherDocumentAnimatesOnlyOnceTheHostRendersIt() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxFollowingAMeasuredWidth())
      player.load(Documents.boxWithAHostWidthAndVisibility())
      try await player.waitUntilTheDocumentOpens()

      try await player.writeHostValue(
        UIKitSizeAnimation.otherWrittenWidth, named: Documents.measuredBoxWidthName)
      let writeBeforeTheHostsFrameWaits = await player.requestsNextFrameOnceDemandSettles()
      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)
      try await player.writeHostValue(
        Documents.initialMeasuredBoxWidth, named: Documents.measuredBoxWidthName)
      let writeAfterTheHostsFrameWaits = await player.requestsNextFrameOnceDemandSettles()

      #expect(!writeBeforeTheHostsFrameWaits, "the first write shows at once")
      #expect(writeAfterTheHostsFrameWaits, "a write after the host's frame waits for the next")
    }

    /// A host whose frame was the last one the document took finishes a running animation over
    /// its frames after the player leaves its window, as `renderFrame(at:)` promises.
    @Test func aHostThatRendersFramesKeepsAnimatingAfterThePlayerLeavesItsWindow() async throws {
      let animated = try await WidthOraclePlayer.opened()
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()

      // No suspension between the two, so no display-link frame comes in between.
      animated.player.renderFrame(at: UIKitSizeAnimation.oracleStepSeconds)
      animated.player.removeFromSuperview()
      try await animated.player.installThePendingFrame()

      #expect(try !animated.showsTheWrittenWidth(), "still animating")
      #expect(await animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// Leaving the window mid-animation releases the display link, paused or not, and lands the
    /// animation; back in a window, the player asks a new display link for frames.
    @Test func aDetachedPlayerReleasesItsDisplayLinkAndWakesOnReattach() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let player = animated.player
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      await drainMainQueue()
      // A weak capture, so the check itself does not keep the link alive.
      let animatingLinkIsAlive = { [weak link = player.displayLink] in link != nil }
      try #require(animatingLinkIsAlive(), "the write asks the display link for frames")

      player.removeFromSuperview()
      await drainMainQueue()
      let releasedWhileDetached = !animatingLinkIsAlive() && player.displayLink == nil
      window.addSubview(player)
      let askedForFramesOnReattach = player.displayLink != nil
      try await waitUntil("the reattached player lays the landed animation out") {
        !player.frameSchedule.requestsNextFrame && !player.isBusy
      }

      #expect(releasedWhileDetached)
      #expect(askedForFramesOnReattach)
      #expect(try animated.showsTheWrittenWidth())
    }

    /// A write after an idle spell longer than its motion still animates: its motion starts when
    /// it is shown, not at the last frame's time before the idle spell.
    @Test func aWriteAfterAnIdleSpellAnimatesFromWhenItIsShown() async throws {
      let idleSpellSeconds = 10 * SizeAnimationFrameClock.defaultMotionSeconds
      let oracleFrame100MillisIn = UIKitSizeAnimation.oracleMotionStartFrame + 1
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let player = animated.player
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      let origin = try #require(player.shownBoxWidth)
      animated.clock.advance(by: idleSpellSeconds)

      try await animated.writeTheOracleWidth()
      animated.clock.advance(by: UIKitSizeAnimation.oracleStepSeconds)
      try await waitUntil("a display-link frame moves the box") {
        player.shownBoxWidth != origin && !player.isBusy
      }

      let firstMovedWidth = try #require(player.shownBoxWidth)
      animated.expectBoxWidths(
        [firstMovedWidth], matchOracleFrames: oracleFrame100MillisIn...oracleFrame100MillisIn)
    }

    /// A host that renders every frame at one time does not hold a motion: it ends on the system
    /// clock, as AndroidX times motions (RemoteComposeView.java:1351, RemoteComposePlayer.kt:232).
    @Test func aHostRenderingAtOneTimeStillEndsAMotion() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()

      animated.clock.advance(by: SizeAnimationFrameClock.defaultMotionSeconds)
      try await animated.player.renderSixtyHertzFrame(0)

      #expect(try animated.showsTheWrittenWidth())
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// The frame a motion lands on asks for no other: the layout pass that ends it drops the
    /// demand, so the display link resolves no frame after it.
    @Test func theFrameAMotionLandsOnAsksForNoOther() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      let writeFrameRequestsMore = await animated.player.requestsNextFrameOnceDemandSettles()

      try await animated.player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)

      #expect(writeFrameRequestsMore)
      // Read at once: the demand must drop in the layout pass, not on the main queue after it.
      #expect(!animated.player.frameSchedule.requestsNextFrame)
    }
  }
#endif
