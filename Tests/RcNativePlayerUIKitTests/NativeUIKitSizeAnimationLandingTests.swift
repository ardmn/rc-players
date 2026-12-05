#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// When the clock a running animation needs stops (Reduce Motion, leaving the window without a
  /// host that renders frames), the animation lands at its target instead of resuming half-way.
  @MainActor @Suite struct NativeUIKitSizeAnimationLandingTests {
    /// The injected Reduce Motion reader turns animations off as the system setting does: a write
    /// shows on its own frame without animating (AndroidX with animations off, Component.java:777).
    @Test func underReduceMotionAWriteShowsOnItsOwnFrame() async throws {
      let animated = try await WidthOraclePlayer.opened()
      animated.player.reducesMotion = { true }

      try await animated.writeTheOracleWidth()

      #expect(try animated.showsTheWrittenWidth())
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// Reduce Motion pauses the document clock, which would never end a running animation: it
    /// lands on the next frame, as on AppKit.
    @Test func turningReduceMotionOnMidAnimationLandsIt() async throws {
      let framesBeforeUpdate = UIKitSizeAnimation.framesBeforeUpdate
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: framesBeforeUpdate)

      animated.player.reducesMotion = { true }
      let nextFrame = try await animated.renderAnimationFrames(
        count: 1, fromStep: framesBeforeUpdate)

      #expect(nextFrame.count == 1)
      #expect(try animated.showsTheWrittenWidth())
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// Leaving the window stops the clock a running animation needs: it lands on the next frame
    /// instead of resuming half-way.
    @Test func leavingTheWindowMidAnimationLandsIt() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()

      animated.player.removeFromSuperview()
      try await animated.player.renderAndInstallFrame(
        atSeconds: UIKitSizeAnimation.oracleStepSeconds)

      #expect(try animated.showsTheWrittenWidth())
    }

    /// Leaving the window lands a running animation on the next layout pass, without waiting for a
    /// frame.
    @Test func leavingTheWindowMidAnimationLandsItWithoutAFrame() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      let landedBeforeLeaving = try animated.showsTheWrittenWidth()

      animated.player.removeFromSuperview()
      animated.player.layoutIfNeeded()

      #expect(!landedBeforeLeaving, "the write is still animating in the window")
      #expect(try animated.showsTheWrittenWidth())
    }

    /// A host that rendered one frame and then left the frames to the player's display link does
    /// not drive them: leaving the window lands a running animation.
    @Test func aPlayerWhoseDisplayLinkTookOverLandsAnAnimationOnLeavingItsWindow() async throws {
      let animated = try await WidthOraclePlayer.opened()
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      try await waitUntil("a display-link frame is taken") { !animated.player.hostRendersFrames }

      animated.player.removeFromSuperview()
      animated.player.layoutIfNeeded()

      #expect(try animated.showsTheWrittenWidth())
    }

    @Test func aRejectedHostFrameDoesNotKeepTheDetachedPlayerAnimating() async throws {
      let animated = try await WidthOraclePlayer.opened(hostRendersFrames: false)
      let player = animated.player
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()

      player.displayLinkDidFire()
      try #require(player.isBusy)
      player.renderFrame(at: UIKitSizeAnimation.oracleStepSeconds)
      let hostTookOver = player.hostRendersFrames
      player.removeFromSuperview()
      try await player.installThePendingFrame()

      #expect(!hostTookOver)
      #expect(try animated.showsTheWrittenWidth())
    }

    /// The player's own display-link frames end the host's driving, even after the host rendered a
    /// frame: once it leaves its window, the next write shows at once.
    @Test func aPlayerThatAnimatedInAWindowShowsAWriteAtOnceAfterLeavingIt() async throws {
      let animated = try await WidthOraclePlayer.opened()
      let player = animated.player
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      animated.clock.advance(by: SizeAnimationFrameClock.defaultMotionSeconds)
      try await waitUntil("the display link plays the animation out") {
        (try? animated.showsTheWrittenWidth()) == true && !player.frameSchedule.requestsNextFrame
          && !player.isBusy
      }
      player.removeFromSuperview()

      try await player.writeHostValue(UIKitSizeAnimation.otherWrittenWidth)

      #expect(try player.showsBoxWidth(UIKitSizeAnimation.otherWrittenWidth))
    }
  }
#endif
