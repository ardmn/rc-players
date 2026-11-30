#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// The UIKit player plays the session's bounds animations through its frame pump. A write's own
  /// frame starts its motion at time 0, so the frames rendered after it, 100 ms apart, show oracle
  /// frames 4-6. A host resize lands at once.
  @MainActor @Suite struct NativeUIKitSizeAnimationTests {
    @Test func aHostWriteAnimatesOnTheUIKitViewsAndAsksForFramesUntilItLands() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())

      try await write(Self.firstWrittenWidth(oracle), to: player)
      let writeFrame = try #require(shownWidth(in: player))
      let writeFrameRequestsMore = await requestsNextFrame(player)
      let widths = try await frameWidths(player, count: Self.animationFrames.count)

      let motionOrigin = try #require(
        oracle.expectedBounds[Self.oracleMotionStartFrame - 1][Self.componentID])
      #expect(abs(writeFrame - motionOrigin.width) <= sizeAnimationBoundsTolerance)
      #expect(writeFrameRequestsMore)
      expectWidths(widths, match: oracle, frames: Self.animationFrames)
      #expect(await !requestsNextFrame(player), "the write has landed")
    }

    @Test func reloadingTheSameBytesMidAnimationDoesNotRestartIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let documentBytes = try oracle.documentData()
      let player = try await openedPlayer(documentBytes)
      try await write(Self.firstWrittenWidth(oracle), to: player)
      let started = try await frameWidths(player, count: Self.framesBeforeUpdate)

      // What SwiftUI's `updateUIView` does on any update of the enclosing view.
      player.load(documentBytes)
      player.setNeedsLayout()
      player.layoutIfNeeded()
      let rest = try await frameWidths(
        player, count: Self.animationFrames.count - Self.framesBeforeUpdate,
        from: Self.framesBeforeUpdate)

      expectWidths(started + rest, match: oracle, frames: Self.animationFrames)
    }

    @Test func anotherDocumentMidAnimationIsShownWithoutAnimating() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      try await write(Self.firstWrittenWidth(oracle), to: player)
      _ = try await frameWidths(player, count: Self.framesBeforeUpdate)

      player.load(try NativeSizeAnimationOracle.documentData(named: sizeAnimationNextDocumentName))
      try await waitUntil("the new document opens") { !player.isBusy }
      player.layoutIfNeeded()

      let newDocument = try NativeSizeAnimationOracle.load(sizeAnimationNewDocumentOracle)
      let shown = try #require(shownWidth(in: player))
      let expected = try #require(
        newDocument.expectedBounds[sizeAnimationHostChangeFrame - 1][Self.componentID])
      #expect(abs(shown - expected.width) <= sizeAnimationBoundsTolerance)
      #expect(await !requestsNextFrame(player))
    }

    @Test func aResizeOfAWrappingPlayerLandsAtOnce() async throws {
      let resized = sizeAnimationResizedViewport
      let player = try await openedPlayer(NativeTestDocuments.fillingBox())
      player.contentSizing = .wrapContent
      player.layoutIfNeeded()

      player.frame = CGRect(origin: .zero, size: resized)
      player.layoutIfNeeded()

      #expect(componentView(NativeTestDocuments.boxID, in: player)?.frame.size == resized)
      #expect(await !requestsNextFrame(player))
    }

    /// A wrapping player's height follows its document, so a host that resizes it to a new content
    /// height mid-animation has not changed the layout itself: the animation goes on.
    @Test func aWrappingPlayerResizedToItsNewHeightKeepsAnimating() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      player.contentSizing = .wrapContent
      player.layoutIfNeeded()
      try await write(Self.firstWrittenWidth(oracle), to: player)
      _ = try await frameWidths(player, count: 1)

      // Any change of the height: the content's own, not the host's.
      let contentHeightChange: CGFloat = 20
      player.frame.size.height += contentHeightChange
      player.layoutIfNeeded()

      #expect(await requestsNextFrame(player), "the animation is still running")
    }

    /// Off screen nothing drives frames, so unless the host renders them a write shows at once, as
    /// it did before size animations.
    @Test func aWriteToAPlayerWithoutAWindowOrRenderedFramesShowsAtOnce() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false)
      let written = try Self.firstWrittenWidth(oracle)

      try await write(written, to: player)

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
      #expect(await !requestsNextFrame(player))
    }

    /// A host's frames drive the document they render: after another document loads, a write
    /// shows at once until the host renders that document, instead of waiting for frames that may
    /// never come.
    @Test func aWriteToAnotherDocumentAnimatesOnlyOnceTheHostRendersIt() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.textWithAHostWidth(alignment: .left))
      player.load(Documents.textWithAHostWidth(alignment: .center))
      try await waitUntil("the other document opens") {
        !player.isOpeningDocument && !player.isBusy
      }
      player.layoutIfNeeded()

      try await write(Self.otherWrittenWidth, to: player, name: Documents.measuredBoxWidthName)
      let writeBeforeTheHostsFrameWaits = await requestsNextFrame(player)
      try await renderFrame(Self.settledFrame, on: player)
      try await write(
        Documents.initialMeasuredBoxWidth, to: player, name: Documents.measuredBoxWidthName)
      let writeAfterTheHostsFrameWaits = await requestsNextFrame(player)

      #expect(!writeBeforeTheHostsFrameWaits, "the first write shows at once")
      #expect(writeAfterTheHostsFrameWaits, "a write after the host's frame waits for the next")
    }

    /// A host whose frame was the last one the document took finishes a running animation over
    /// its frames after the player leaves its window, as `renderFrame(at:)` promises.
    @Test func aHostThatRendersFramesKeepsAnimatingAfterThePlayerLeavesItsWindow() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let clock = NativeManualPlayerClock()
      let player = try await openedPlayer(oracle.documentData(), clock: clock)
      let window = Self.window(showing: player)
      defer { window.isHidden = true }
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)

      // No suspension between the two, so no display-link frame comes in between.
      player.renderFrame(at: Self.oracleStepSeconds)
      player.removeFromSuperview()
      try await waitUntil("the host's frame is installed") { !player.isBusy }
      player.layoutIfNeeded()

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) > sizeAnimationBoundsTolerance, "still animating")
      #expect(await requestsNextFrame(player))
    }

    /// A host that rendered one frame and then left the frames to the player's display link does
    /// not drive them: leaving the window lands a running animation.
    @Test func aPlayerWhoseDisplayLinkTookOverLandsAnAnimationOnLeavingItsWindow() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      let window = Self.window(showing: player)
      defer { window.isHidden = true }
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)
      try await waitUntil("a display-link frame is taken") { !player.hostRendersFrames }

      player.removeFromSuperview()
      player.layoutIfNeeded()

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
    }

    /// The player's own display-link frames do not make it host-driven: once it leaves its
    /// window, the next write shows at once, as for a player that never had one.
    @Test func aPlayerThatAnimatedInAWindowShowsAWriteAtOnceAfterLeavingIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false)
      let window = UIWindow(frame: CGRect(origin: .zero, size: sizeAnimationDocumentSize))
      window.addSubview(player)
      window.isHidden = false
      try await write(Self.firstWrittenWidth(oracle), to: player)
      try await waitUntil("the display link plays the animation out") {
        !player.frameSchedule.requestsNextFrame && !player.isBusy
      }
      player.removeFromSuperview()
      window.isHidden = true

      try await write(Self.otherWrittenWidth, to: player)

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(Self.otherWrittenWidth)) <= sizeAnimationBoundsTolerance)
    }

    /// Dark Mode only repaints; text size, display scale, direction and bold text move the layout,
    /// and so does the first trait collection.
    @Test func onlyATraitThatMovesTheLayoutCountsAsAHostLayoutChange() {
      let light = UITraitCollection(userInterfaceStyle: .light)
      let layoutTraits = [
        UITraitCollection(preferredContentSizeCategory: .extraExtraLarge),
        UITraitCollection(displayScale: Self.otherDisplayScale),
        UITraitCollection(layoutDirection: .rightToLeft),
        UITraitCollection(legibilityWeight: .bold),
      ]

      #expect(!NativeLayoutAnimations.changesLayout(from: light, to: Self.darkMode))
      for trait in layoutTraits {
        #expect(NativeLayoutAnimations.changesLayout(from: light, to: trait), "\(trait)")
      }
      #expect(NativeLayoutAnimations.changesLayout(from: nil, to: light))
    }

    /// A trait change that moves the layout lands a running animation on the next frame.
    @Test func aTextSizeChangeMidAnimationLandsIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)
      _ = try await frameWidths(player, count: 1)
      let documentView = try shownDocumentView(player)

      documentView.traitCollectionDidChange(
        UITraitCollection(preferredContentSizeCategory: .extraExtraLarge))
      let nextFrame = try await frameWidths(player, count: 1, from: 1)

      let shown = try #require(nextFrame.first)
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
    }

    /// AndroidX reads a measured size from layout's target, so a box bound to another box's width
    /// animates with it frame for frame on UIKit as on AppKit.
    @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.boxFollowingAMeasuredWidth())

      #expect(await player.setFloat(Self.otherWrittenWidth, for: Documents.measuredBoxWidthName))
      try await waitUntil("the write's frame is installed") { !player.isBusy }
      player.layoutIfNeeded()
      var widths: [(box: CGFloat, following: CGFloat)] = []
      for frame in Self.animationFrames {
        player.renderFrame(at: TimeInterval(frame) / Self.framesPerSecond)
        try await waitUntil("frame \(frame) is installed") { !player.isBusy }
        player.layoutIfNeeded()
        let box = try #require(componentView(NativeTestDocuments.boxID, in: player)?.frame.width)
        let following = try #require(
          componentView(Documents.followingBoxID, in: player)?.frame.width)
        widths.append((box, following))
      }

      #expect(widths.allSatisfy { $0.box == $0.following }, "\(widths)")
      #expect(widths.contains { $0.box != CGFloat(Self.otherWrittenWidth) }, "it animated")
    }

    /// Another session over reused views hands its animations to every view, a view no layout
    /// placed in it (a gone box) included, so none keeps the closed session's.
    @Test func aSessionOverReusedViewsGivesEveryViewItsAnimations() async throws {
      let player = try await openedPlayer(NativeTestDocuments.shownBox())
      #expect(
        await player.setInteger(NativeSwiftVisibility.visible, for: NativeTestDocuments.shownName))
      try await renderFrame(1, on: player)
      let box = try #require(componentView(NativeTestDocuments.boxID, in: player))
      let closedSessions = try #require(box.layoutAnimations, "the placed box has animations")

      player.load(NativeTestDocuments.shownBox(variableName: Self.otherVariableName))
      try await waitUntil("the other session opens") {
        !player.isOpeningDocument && !player.isBusy
      }
      player.layoutIfNeeded()

      let reused = try #require(componentView(NativeTestDocuments.boxID, in: player))
      try #require(reused === box, "the views are reused")
      #expect(box.isHidden, "the new session's box is gone, so no layout places it")
      let sessions = try #require(shownDocumentView(player).layoutAnimations)
      #expect(sessions !== closedSessions)
      #expect(box.layoutAnimations === sessions)
    }

    /// The injected Reduce Motion reader turns animations off as the system setting does: a write
    /// shows on its own frame without animating (AndroidX with animations off, Component.java:777).
    @Test func underReduceMotionAWriteShowsOnItsOwnFrame() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      player.reducesMotion = { true }
      let written = try Self.firstWrittenWidth(oracle)

      try await write(written, to: player)
      let shown = try #require(shownWidth(in: player))

      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
      #expect(await !requestsNextFrame(player))
    }

    /// Reduce Motion pauses the document clock, which would never end a running animation: it
    /// lands on the next frame, as on AppKit.
    @Test func turningReduceMotionOnMidAnimationLandsIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)
      _ = try await frameWidths(player, count: Self.framesBeforeUpdate)

      player.reducesMotion = { true }
      let nextFrame = try await frameWidths(player, count: 1, from: Self.framesBeforeUpdate)

      #expect(
        nextFrame.count == 1 && abs(nextFrame[0] - CGFloat(written)) <= sizeAnimationBoundsTolerance
      )
      #expect(await !requestsNextFrame(player))
    }

    /// A write after an idle spell longer than its motion still animates: its motion starts when
    /// it is shown, not at the last frame's time before the idle spell.
    @Test func aWriteAfterAnIdleSpellAnimatesFromWhenItIsShown() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let clock = NativeManualPlayerClock()
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false, clock: clock)
      let window = Self.window(showing: player)
      defer { window.isHidden = true }
      let origin = try #require(shownWidth(in: player))
      clock.advance(by: Self.idleSpellSeconds)

      try await write(Self.firstWrittenWidth(oracle), to: player)
      clock.advance(by: Self.oracleStepSeconds)
      try await waitUntil("a display-link frame moves the box") {
        shownWidth(in: player) != origin && !player.isBusy
      }

      let firstMovedWidth = try #require(shownWidth(in: player))
      let oracleFrame100MillisIn = Self.oracleMotionStartFrame + 1
      expectWidths(
        [firstMovedWidth], match: oracle, frames: oracleFrame100MillisIn...oracleFrame100MillisIn)
    }

    /// A host that renders every frame at one time does not hold a motion: it ends on the system
    /// clock, as AndroidX times motions (RemoteComposeView.java:1351, RemoteComposePlayer.kt:232).
    @Test func aHostRenderingAtOneTimeStillEndsAMotion() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let clock = NativeManualPlayerClock()
      let player = try await openedPlayer(oracle.documentData(), clock: clock)
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)

      clock.advance(by: Self.defaultMotionSeconds)
      try await renderFrame(0, on: player)

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
      #expect(await !requestsNextFrame(player))
    }

    /// The frame a motion lands on asks for no other: the layout pass that ends it drops the
    /// demand, so the display link resolves no frame after it.
    @Test func theFrameAMotionLandsOnAsksForNoOther() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())
      try await write(Self.firstWrittenWidth(oracle), to: player)
      await drainMainQueue()
      let writeFrameRequestsMore = player.frameSchedule.requestsNextFrame

      try await renderFrame(Self.settledFrame, on: player)

      #expect(writeFrameRequestsMore)
      #expect(!player.frameSchedule.requestsNextFrame)
    }

    /// Leaving the window stops the clock a running animation needs: it lands on the next frame
    /// instead of resuming half-way.
    @Test func leavingTheWindowMidAnimationLandsIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let clock = NativeManualPlayerClock()
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false, clock: clock)
      let window = Self.window(showing: player)
      defer { window.isHidden = true }
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)

      player.removeFromSuperview()
      player.renderFrame(at: Self.oracleStepSeconds)
      try await waitUntil("the host's frame is installed") { !player.isBusy }
      player.layoutIfNeeded()

      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
    }

    /// Leaving the window lands a running animation on the next layout pass, without waiting for a
    /// frame.
    @Test func leavingTheWindowMidAnimationLandsItWithoutAFrame() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let clock = NativeManualPlayerClock()
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false, clock: clock)
      let window = Self.window(showing: player)
      defer { window.isHidden = true }
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)
      let midAnimation = try #require(shownWidth(in: player))

      player.removeFromSuperview()
      player.layoutIfNeeded()

      let shown = try #require(shownWidth(in: player))
      #expect(abs(midAnimation - CGFloat(written)) > sizeAnimationBoundsTolerance)
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
    }

    /// Leaving the window mid-animation releases the display link, paused or not; back in a
    /// window, a new one plays the animation out.
    @Test func aDetachedPlayerReleasesItsDisplayLinkAndWakesOnReattach() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData(), rendersFrames: false)
      let window = UIWindow(frame: CGRect(origin: .zero, size: sizeAnimationDocumentSize))
      window.isHidden = false
      defer { window.isHidden = true }
      window.addSubview(player)
      let written = try Self.firstWrittenWidth(oracle)
      try await write(written, to: player)
      await drainMainQueue()
      weak let animatingLink = player.displayLink
      try #require(animatingLink != nil, "the write asks the display link for frames")

      player.removeFromSuperview()
      await drainMainQueue()
      let releasedWhileDetached = animatingLink == nil && player.displayLink == nil
      window.addSubview(player)
      try await waitUntil("the display link plays the animation out") {
        !player.frameSchedule.requestsNextFrame && !player.isBusy
      }

      #expect(releasedWhileDetached)
      let shown = try #require(shownWidth(in: player))
      #expect(abs(shown - CGFloat(written)) <= sizeAnimationBoundsTolerance)
    }

    /// A FitBox in which nothing fits hides itself in its own layout; shown again, it appears at
    /// its new width at once rather than animating from where it hid.
    @Test func aFitBoxThatHidItselfShowsAgainAtItsNewWidthAtOnce() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.fitBoxWithAHostWidth())
      try await write(
        Documents.fitBoxContentWidth / 2, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(Self.settledFrame, on: player)
      let fitBox = try #require(componentView(Documents.fitBoxID, in: player))
      try #require(fitBox.isHidden, "nothing fits, so the FitBox hides itself")

      try await write(Self.fitBoxWidthAfterHiding, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(Self.settledFrame + 1, on: player)

      #expect(!fitBox.isHidden)
      let expectedWidth = CGFloat(Self.fitBoxWidthAfterHiding)
      #expect(abs(fitBox.frame.width - expectedWidth) <= sizeAnimationBoundsTolerance)
    }

    /// AndroidX lays a text's lines out in its target size (TextLayout.java:520-540) and animates
    /// only the box painted around them, so its lines do not reflow mid-animation.
    @Test func aSizeAnimatingTextBreaksItsLinesAtTheTargetWidth() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.textWithAHostWidth())

      try await write(Self.otherWrittenWidth, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(1, on: player)
      let midAnimation = try await textAndLabel(in: player, atFrame: Self.midAnimationFrame)
      let settled = try await textAndLabel(in: player, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width > settled.text.width, "the text's box still animates")
      #expect(midAnimation.label.size == settled.label.size)
    }

    /// AndroidX aligns a size-animating text's lines in the box it is animating through and clips
    /// them to it (TextLayout.java:339-367, CoreText.java:533-567).
    @Test func aSizeAnimatingTextIsAlignedAndClippedInItsAnimatedBox() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.textWithAHostWidth(alignment: .center))

      try await write(Self.otherWrittenWidth, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(1, on: player)
      let midAnimation = try await textAndLabel(in: player, atFrame: Self.midAnimationFrame)
      let settled = try await textAndLabel(in: player, atFrame: Self.settledFrame)

      // TextLayout centres the block by half the content width it does not fill.
      let centringShift = (midAnimation.text.width - settled.text.width) / 2
      let shift = midAnimation.label.minX - settled.label.minX
      #expect(abs(shift - centringShift) <= sizeAnimationBoundsTolerance, "shift \(shift)")
      let clip = try #require(midAnimation.clip, "the text clips to its animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
      #expect(settled.clip == nil, "settled text clips to its label only")
    }

    /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
    /// and clips it to that box (TextLayout.java:339-361).
    @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(Documents.textWithAHostWidth(alignment: .right))

      try await write(Self.grownWidth, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(1, on: player)
      let midAnimation = try await textAndLabel(in: player, atFrame: Self.midAnimationFrame)
      let settled = try await textAndLabel(in: player, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width < settled.text.width, "the text's box still grows")
      let shift = midAnimation.label.maxX - settled.label.maxX
      let shownWidthShortfall = midAnimation.text.width - settled.text.width
      #expect(abs(shift - shownWidthShortfall) <= sizeAnimationBoundsTolerance, "shift \(shift)")
      let clip = try #require(midAnimation.clip, "the text clips to its animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
    }

    /// AndroidX clips a text it paints as one run wider than its animated box even when its
    /// overflow is visible (TextLayout.java:368-378, CoreText.java:562-572).
    @Test func aSizeAnimatingVisibleOverflowTextClipsItsOneRunToItsAnimatedBox() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(
        Documents.textWithAHostWidth(overflow: NativeSwiftTextOverflow.visible, maximumLines: 1))

      try await write(Self.otherWrittenWidth, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(1, on: player)
      let midAnimation = try await textAndLabel(in: player, atFrame: Self.midAnimationFrame)
      let settled = try await textAndLabel(in: player, atFrame: Self.settledFrame)

      let clip = try #require(midAnimation.clip, "the run clips to the animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
      #expect(settled.clip == nil, "a settled visible overflow stays unclipped")
    }

    /// AndroidX leaves a visible-overflow text it lays out as wrapping lines unclipped while its
    /// box animates (TextLayout.java:355-366, CoreText.java:549-560).
    @Test func aSizeAnimatingVisibleOverflowTextKeepsItsWrappedLinesUnclipped() async throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let player = try await openedPlayer(
        Documents.textWithAHostWidth(overflow: NativeSwiftTextOverflow.visible))

      try await write(Self.otherWrittenWidth, to: player, name: Documents.measuredBoxWidthName)
      try await renderFrame(1, on: player)
      let midAnimation = try await textAndLabel(in: player, atFrame: Self.midAnimationFrame)
      let settled = try await textAndLabel(in: player, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width > settled.text.width, "the text's box still animates")
      #expect(midAnimation.clip == nil)
    }

    /// A FitBox width its content fits in, other than the one it opened at, inside the document.
    private static let fitBoxWidthAfterHiding: Float = 90
    /// A width other than the oracle's writes, for a second write.
    private static let otherWrittenWidth: Float = 40
    /// A width wider than `NativeSizeAnimationTestDocuments.initialMeasuredBoxWidth` that the
    /// document still holds.
    private static let grownWidth = Float(sizeAnimationDocumentSize.width)
    /// A display scale other than the simulator's.
    private static let otherDisplayScale: CGFloat = 7
    private static let darkMode = UITraitCollection(userInterfaceStyle: .dark)
    private static let framesPerSecond: TimeInterval = 60

    /// Whether the player asks for another frame once the layout pass's demand change (re-decided
    /// on the main queue after the pass) has been applied.
    private func requestsNextFrame(_ player: RemoteComposeNativePlayerView) async -> Bool {
      await drainMainQueue()
      return player.frameSchedule.requestsNextFrame
    }

    private static let oracleName = sizeAnimationWidthOracle
    /// The oracles' clock step: 100 ms, a third of the default motion.
    private static let oracleStepSeconds = defaultMotionSeconds / 3
    /// The default spec's motion duration (`AnimationSpec.java`), in seconds.
    private static let defaultMotionSeconds =
      TimeInterval(NativeSwiftAnimationSpec.default.motionDuration) / millisecondsPerSecond
    private static let millisecondsPerSecond: TimeInterval = 1_000
    /// An idle spell well past the default motion.
    private static let idleSpellSeconds = 10 * defaultMotionSeconds

    /// A shown window holding `player`.
    private static func window(showing player: UIView) -> UIWindow {
      let window = UIWindow(frame: CGRect(origin: .zero, size: sizeAnimationDocumentSize))
      window.addSubview(player)
      window.isHidden = false
      return window
    }
    /// The box the oracle documents resize, as `NativeTestDocuments` numbers it too.
    private static let componentID = NativeTestDocuments.boxID
    /// The oracle frame its first motion starts on, at its origin.
    private static let oracleMotionStartFrame = 3
    /// The oracle frames from 100 ms into that motion to its end.
    private static let animationFrames = (oracleMotionStartFrame + 1)...6
    /// How many animation frames play before the mid-animation update.
    private static let framesBeforeUpdate = 2

    private static func firstWrittenWidth(_ oracle: NativeSizeAnimationOracle) throws -> Float {
      let frame = try #require(oracle.hostValueWrites.keys.min())
      return try #require(oracle.hostValueWrites[frame])
    }

    /// A window-less player showing `documentBytes`, whose host drives frames with
    /// `renderFrame(at:)` when `rendersFrames`; `clock` also stands in for the system clock.
    private func openedPlayer(
      _ documentBytes: Data, rendersFrames: Bool = true,
      clock: NativeManualPlayerClock = NativeManualPlayerClock()
    ) async throws -> RemoteComposeNativePlayerView {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = RemoteComposeNativePlayerView(
        data: documentBytes, resourceResolver: nil, clock: clock,
        onError: { errors.append($0) })
      player.layoutAnimationSystemSeconds = { clock.now() }
      player.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      try await waitUntil("the document opens") { !player.isOpeningDocument && !player.isBusy }
      player.layoutIfNeeded()
      if rendersFrames {
        player.renderFrame(at: 0)
        try await waitUntil("the first rendered frame is installed") { !player.isBusy }
        player.layoutIfNeeded()
      }
      try #require(errors.isEmpty, "\(errors)")
      return player
    }

    /// Writes the host value `name` and lays out the frame the write produces.
    private func write(
      _ value: Float, to player: RemoteComposeNativePlayerView,
      name: String = sizeAnimationHostValueName
    ) async throws {
      #expect(await player.setFloat(value, for: name))
      try await waitUntil("the write's frame is installed") { !player.isBusy }
      player.layoutIfNeeded()
    }

    /// Renders `count` frames at the oracle's clock, the first at oracle frame `firstStep + 3`
    /// (the write's own frame is oracle frame 3, where the motion starts), and returns the box's width on each.
    private func frameWidths(
      _ player: RemoteComposeNativePlayerView, count: Int, from firstStep: Int = 0
    ) async throws -> [CGFloat] {
      let clockSeconds = try NativeSizeAnimationOracle.load(Self.oracleName).documentClockSeconds
      var widths: [CGFloat] = []
      for step in firstStep..<(firstStep + count) {
        player.renderFrame(at: clockSeconds[step + Self.firstFrameAfterWriteIndex])
        try await waitUntil("frame \(step + 1) is installed") { !player.isBusy }
        player.layoutIfNeeded()
        widths.append(try #require(shownWidth(in: player)))
      }
      return widths
    }

    /// Renders and lays out 60 Hz frame `frame`.
    private func renderFrame(_ frame: Int, on player: RemoteComposeNativePlayerView) async throws {
      player.renderFrame(at: TimeInterval(frame) / Self.framesPerSecond)
      try await waitUntil("frame \(frame) is installed") { !player.isBusy }
      player.layoutIfNeeded()
    }

    /// A frame after any default-spec animation started on frame 1 has ended.
    private static let settledFrame = Int(framesPerSecond)
    /// A 60 Hz frame two frames into a default-spec motion started on frame 1, as on AppKit.
    private static let midAnimationFrame = 3
    /// A variable name other than `NativeTestDocuments.shownName`: other bytes, the same views.
    private static let otherVariableName = "other"

    /// Renders frame `frame` and returns `NativeSizeAnimationTestDocuments.textID`'s frame, its
    /// label's frame, and the label's clip beyond its own bounds in the text's coordinates.
    private func textAndLabel(
      in player: RemoteComposeNativePlayerView, atFrame frame: Int
    ) async throws -> (text: CGRect, label: CGRect, clip: CGRect?) {
      try await renderFrame(frame, on: player)
      let text = try #require(componentView(NativeSizeAnimationTestDocuments.textID, in: player))
      let label = try #require(text.subviews.lazy.compactMap { $0 as? NativeTextLabel }.first)
      let clip = label.layer.mask.map { label.convert($0.frame, to: text) }
      return (text.frame, label.frame, clip)
    }

    /// The document view `player` shows.
    private func shownDocumentView(_ player: RemoteComposeNativePlayerView) throws
      -> NativeDocumentView
    {
      try #require(player.subviews.lazy.compactMap { $0 as? NativeDocumentView }.first)
    }

    /// Returns once the main queue has run everything queued before this call.
    private func drainMainQueue() async {
      await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
      }
    }

    /// The oracle clock's index the first render after the write reads: 100 ms after the write's
    /// own frame at time 0, which starts the motion.
    private static let firstFrameAfterWriteIndex = 1

    /// The box's width as the views show it.
    private func shownWidth(in player: RemoteComposeNativePlayerView) -> CGFloat? {
      componentView(Self.componentID, in: player)?.frame.width
    }

    /// The view showing component `componentID`.
    private func componentView(_ componentID: Int, in player: UIView) -> NativeComponentView? {
      var pending: [UIView] = [player]
      while let view = pending.popLast() {
        if let component = view as? NativeComponentView,
          component.layoutNode.componentID == componentID
        {
          return component
        }
        pending.append(contentsOf: view.subviews)
      }
      return nil
    }

    private func expectWidths(
      _ widths: [CGFloat], match oracle: NativeSizeAnimationOracle, frames: ClosedRange<Int>,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let expected = frames.compactMap { oracle.expectedBounds[$0 - 1][Self.componentID]?.width }
      let differs = zip(expected, widths).contains { abs($0 - $1) > sizeAnimationBoundsTolerance }
      #expect(
        widths.count == expected.count && !differs, "expected \(expected), shown \(widths)",
        sourceLocation: sourceLocation)
    }
  }

  /// A player clock that moves only when a test moves it; its seconds are guarded by a lock, as
  /// the player reads them from its pump.
  final class NativeManualPlayerClock: RemoteComposeNativePlayerClock, @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval = 0

    func now() -> TimeInterval { lock.withLock { seconds } }

    func advance(by interval: TimeInterval) { lock.withLock { seconds += interval } }
  }
#endif
