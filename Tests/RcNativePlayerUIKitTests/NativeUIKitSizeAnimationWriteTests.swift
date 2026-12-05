#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// A host write animates the UIKit views through the frame pump: the write's own frame starts
  /// the motion at time 0, and the frames rendered after it, 100 ms apart, show oracle frames 4-6.
  @MainActor @Suite struct NativeUIKitSizeAnimationWriteTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    @Test func aHostWriteAnimatesOnTheUIKitViewsAndAsksForFramesUntilItLands() async throws {
      let animated = try await WidthOraclePlayer.opened()

      try await animated.writeTheOracleWidth()
      let writeFrameWidth = try #require(animated.player.shownBoxWidth)
      let writeFrameRequestsMore = await animated.player.requestsNextFrameOnceDemandSettles()
      let widths = try await animated.renderAnimationFrames(
        count: UIKitSizeAnimation.animationFrames.count)

      let motionOrigin = try animated.oracleBoxWidth(
        onFrame: UIKitSizeAnimation.oracleMotionStartFrame)
      #expect(abs(writeFrameWidth - motionOrigin) <= sizeAnimationBoundsTolerance)
      #expect(writeFrameRequestsMore)
      animated.expectBoxWidths(widths, matchOracleFrames: UIKitSizeAnimation.animationFrames)
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles(), "the write has landed")
    }

    @Test func reloadingTheSameBytesMidAnimationDoesNotRestartIt() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      let framesBeforeUpdate = UIKitSizeAnimation.framesBeforeUpdate
      let started = try await animated.renderAnimationFrames(count: framesBeforeUpdate)

      // What SwiftUI's `updateUIView` does on any update of the enclosing view.
      animated.player.load(try animated.oracle.documentData())
      animated.player.setNeedsLayout()
      animated.player.layoutIfNeeded()
      let rest = try await animated.renderAnimationFrames(
        count: UIKitSizeAnimation.animationFrames.count - framesBeforeUpdate,
        fromStep: framesBeforeUpdate)

      animated.expectBoxWidths(
        started + rest, matchOracleFrames: UIKitSizeAnimation.animationFrames)
    }

    @Test func anotherDocumentMidAnimationIsShownWithoutAnimating() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: UIKitSizeAnimation.framesBeforeUpdate)

      animated.player.load(
        try NativeSizeAnimationOracle.documentData(named: sizeAnimationNextDocumentName))
      try await animated.player.waitUntilTheDocumentOpens()

      let newDocument = try NativeSizeAnimationOracle.load(sizeAnimationNewDocumentOracle)
      let shown = try #require(animated.player.shownBoxWidth)
      let expected = try #require(
        newDocument.expectedBounds[sizeAnimationHostChangeFrame - 1][UIKitSizeAnimation.componentID]
      )
      #expect(abs(shown - expected.width) <= sizeAnimationBoundsTolerance)
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles())
    }

    /// A measured size is read from layout's target, so a box bound to another box's width animates
    /// with it frame for frame on UIKit as on AppKit.
    @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxFollowingAMeasuredWidth())

      try await player.writeHostValue(
        UIKitSizeAnimation.otherWrittenWidth, named: Documents.measuredBoxWidthName)
      var widths: [(box: CGFloat, following: CGFloat)] = []
      for frame in UIKitSizeAnimation.animationFrames {
        try await player.renderSixtyHertzFrame(frame)
        let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
        let following = try #require(player.componentView(showing: Documents.followingBoxID))
        widths.append((box.frame.width, following.frame.width))
      }

      #expect(widths.allSatisfy { $0.box == $0.following }, "\(widths)")
      #expect(
        widths.contains { $0.box != CGFloat(UIKitSizeAnimation.otherWrittenWidth) }, "it animated")
    }

    /// Another session over reused views hands its animations to every view, a view no layout
    /// placed in it (a gone box) included, so none keeps the closed session's.
    @Test func aSessionOverReusedViewsGivesEveryViewItsAnimations() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: NativeTestDocuments.shownBox())
      #expect(
        await player.setInteger(NativeSwiftVisibility.visible, for: NativeTestDocuments.shownName))
      try await player.renderSixtyHertzFrame(1)
      let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let closedSessions = try #require(box.layoutAnimations, "the placed box has animations")

      // A variable name other than `shownName`: other bytes, the same views.
      let otherVariableName = "other"
      player.load(NativeTestDocuments.shownBox(variableName: otherVariableName))
      try await player.waitUntilTheDocumentOpens()

      let reused = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      try #require(reused === box, "the views are reused")
      #expect(box.isHidden, "the new session's box is gone, so no layout places it")
      let sessions = try #require(player.shownDocumentView().layoutAnimations)
      #expect(sessions !== closedSessions)
      #expect(box.layoutAnimations === sessions)
    }

    /// A FitBox in which nothing fits hides itself in its own layout; shown again, it appears at
    /// its new width at once rather than animating from where it hid.
    @Test func aFitBoxThatHidItselfShowsAgainAtItsNewWidthAtOnce() async throws {
      // A FitBox width its content fits in, other than the one it opened at.
      let widthAfterHiding: Float = 90
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.fitBoxWithAHostWidth())
      try await player.writeHostValue(
        Documents.fitBoxContentWidth / 2, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)
      let fitBox = try #require(player.componentView(showing: Documents.fitBoxID))
      try #require(fitBox.isHidden, "nothing fits, so the FitBox hides itself")

      try await player.writeHostValue(widthAfterHiding, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame + 1)

      #expect(!fitBox.isHidden)
      #expect(abs(fitBox.frame.width - CGFloat(widthAfterHiding)) <= sizeAnimationBoundsTolerance)
    }
  }
#endif
