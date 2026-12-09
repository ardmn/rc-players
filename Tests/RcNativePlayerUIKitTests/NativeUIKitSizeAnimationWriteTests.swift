#if canImport(UIKit)
  import Foundation
  @_spi(LayoutAnimation) import RcNativePlayerCore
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

    /// A box inside a container whose size never changes animates as the oracle's box, as one
    /// under the root does.
    @Test func aBoxInAFixedContainerAnimatesAsTheOraclesBox() async throws {
      let animated = try await WidthOraclePlayer.opened { oracle in
        let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID])
          .width
        return Documents.boxInAFixedBoxBesideACanvas(initialWidth: Float(initialWidth))
      }

      try await animated.writeTheOracleWidth()
      let widths = try await animated.renderAnimationFrames(
        count: UIKitSizeAnimation.animationFrames.count)

      animated.expectBoxWidths(widths, matchOracleFrames: UIKitSizeAnimation.animationFrames)
      #expect(await !animated.player.requestsNextFrameOnceDemandSettles(), "the write has landed")
    }

    @Test(arguments: [true, false], [true, false])
    func aCanvasReadsTheSizeShownOnThatFrame(
      hostRendersFrames: Bool, slowFollower: Bool
    ) async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasDrawingAMeasuredSize(slowFollower: slowFollower),
        hostRendersFrames: hostRendersFrames)
      let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let follower = try #require(player.componentView(showing: Documents.followingBoxID))
      let component = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let canvas = try #require(component.subviews.compactMap { $0 as? NativeCanvasView }.first)
      let initialSide = CGFloat(Documents.initialMeasuredBoxWidth)
      let finalSide = CGFloat(Documents.resizedMeasuredBoxSide)

      let initial = try drawnSize(of: canvas)
      #expect(initial == CGSize(width: initialSide, height: initialSide))
      try await player.writeHostValue(
        Documents.resizedMeasuredBoxSide, named: Documents.measuredBoxWidthName)
      let writeSide = hostRendersFrames ? initialSide : finalSide
      let atWrite = try drawnSize(of: canvas)
      #expect(atWrite == CGSize(width: writeSide, height: writeSide))

      if hostRendersFrames {
        let work = try #require(player.sessionWorkCount)
        let before = work.resolves
        try await player.renderAndInstallFrame(
          atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
        let shown = box.bounds.size
        #expect(shown.width > finalSide && shown.width < initialSide)
        let drawn = try drawnSize(of: canvas)
        #expect(abs(drawn.width - shown.width) <= 1 && abs(drawn.height - shown.height) <= 1)
        #expect(work.resolves - before == 1, "one target resolution for a stable layout")
        if slowFollower {
          #expect(follower.bounds.width > shown.width && follower.bounds.width < initialSide)
        } else {
          #expect(abs(follower.bounds.width - shown.width) <= sizeAnimationBoundsTolerance)
        }

        try await player.renderAndInstallFrame(
          atSeconds: TimeInterval(Documents.slowFollowerMilliseconds)
            / SizeAnimationFrameClock.millisecondsPerSecond)
      }

      let settled = try drawnSize(of: canvas)
      #expect(settled == CGSize(width: finalSide, height: finalSide))
      #expect(follower.bounds.width == finalSide)
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    @Test func anAnimatingZeroTargetStillDrawsItsVisibleSize() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasDrawingAMeasuredSize())
      let source = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let follower = try #require(player.componentView(showing: Documents.followingBoxID))
      let component = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let canvas = try #require(component.subviews.compactMap { $0 as? NativeCanvasView }.first)

      try await player.writeHostValue(0, named: Documents.measuredBoxWidthName)
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
      let shown = source.bounds.size
      #expect(shown.width > 0)
      #expect(abs(follower.bounds.width - shown.width) <= sizeAnimationBoundsTolerance)
      let drawn = try drawnSize(of: canvas)
      #expect(abs(drawn.width - shown.width) <= sizeAnimationBoundsTolerance)
      #expect(abs(drawn.height - shown.height) <= sizeAnimationBoundsTolerance)

      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)
      #expect(try drawnSize(of: canvas) == .zero)
      #expect(follower.bounds.width == 0)
    }

    @Test func aCircleTextAsLongAsTheCountedOneKeepsTheFramesAccounting() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasWritingAMeasuredWidth(.width))
      let canvas = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let threeDigitWidth: Float = 100

      let sameDigits = try Documents.circleCommands(
        .width, shownWidth: Documents.resizedMeasuredBoxSide)
      let moreDigits = try Documents.circleCommands(.width, shownWidth: threeDigitWidth)

      let accounted = canvas.accountedCommands
      #expect(NativeFrameBudget().chargesTheSame(accounted, as: sameDigits))
      #expect(!NativeFrameBudget().chargesTheSame(accounted, as: moreDigits))
    }

    /// A circle of radius 0 draws nothing, but its frame charged its text: a motion that grows the
    /// circle with text of the same length keeps that frame's accounting.
    @Test func aCircleGrowingFromRadiusZeroKeepsTheFramesAccounting() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasWritingAMeasuredWidth(
          .width, radiusGrowsAsTheBoxShrinks: true))
      let canvas = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let halfWayWidth = (Documents.initialMeasuredBoxWidth + Documents.resizedMeasuredBoxSide) / 2
      let accounted = canvas.accountedCommands
      try #require(accounted.first?.textOnCircle == nil, "the laid-out circle cannot be drawn")

      let grownCircle = try Documents.circleCommands(
        .width, shownWidth: halfWayWidth, radiusGrowsAsTheBoxShrinks: true)

      #expect(NativeFrameBudget().chargesTheSame(accounted, as: grownCircle))
    }

    /// An early frame, whose number fits the limit, shows the shown width's number; half-way the
    /// number outgrows the limit and the frame keeps the landed text.
    @Test func aCircleTextLongerMidMotionThanTheCountedOneIsRefusedOverTheTextLimit()
      async throws
    {
      let limitBytes = Documents.peakingNumberDigitsHalfWay - 1
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasWritingAMeasuredWidth(.peakingMidMotion),
        executionLimits: try RemoteComposeNativeExecutionLimits(maximumTextBytes: limitBytes))
      let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let component = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let canvas = try #require(component.subviews.compactMap { $0 as? NativeCanvasView }.first)

      try await player.writeHostValue(
        Documents.resizedMeasuredBoxSide, named: Documents.measuredBoxWidthName)
      try await player.renderAndInstallFrame(atSeconds: Self.secondsWhileThePeakingNumberFits)
      let earlyNumber = Documents.peakingNumber(atWidth: Float(box.bounds.width))
      let earlyText = try #require(circleText(of: canvas))
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

      try #require(earlyNumber >= 1 && earlyText.utf8.count <= limitBytes, "\(earlyText)")
      #expect(abs((Float(earlyText) ?? -1) - earlyNumber) <= Self.formattedNumberTolerance)
      #expect(circleText(of: canvas) == Documents.peakingNumberTextAtTheEnds)
    }

    /// The first 60 Hz frame of the motion, where the `.peakingMidMotion` number has at most two
    /// digits.
    private static let secondsWhileThePeakingNumberFits =
      SizeAnimationFrameClock.seconds(ofFrame: 1)
    /// A number formatted without decimals is off by less than one, rounded or truncated.
    private static let formattedNumberTolerance: Float = 1

    @Test func aCircleTextAsLongAsTheCountedOneIsShownMidMotion() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.canvasWritingAMeasuredWidth(.width))
      let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let component = try #require(player.componentView(showing: Documents.measuredCanvasID))
      let canvas = try #require(component.subviews.compactMap { $0 as? NativeCanvasView }.first)

      try await player.writeHostValue(
        Documents.resizedMeasuredBoxSide, named: Documents.measuredBoxWidthName)
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

      #expect(circleText(of: canvas) == String(Int(box.bounds.width)))
    }

    /// AndroidX repaints an ImageLayout each frame at its alpha of that frame
    /// (ImageLayout.java:76 and :169 at eea249910d72), which reads the box's shown width.
    @Test func anImageShowsTheAlphaOfTheShownWidthMidMotion() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.imageFadingWithAMeasuredWidth(png: try onePixelPNG()))
      let box = try #require(player.componentView(showing: NativeTestDocuments.boxID))
      let image = try fadingImageView(in: player)

      try await player.writeHostValue(
        Documents.resizedMeasuredBoxSide, named: Documents.measuredBoxWidthName)
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

      let expected = Documents.fadingImageAlpha(atBoxWidth: box.bounds.width)
      #expect(
        abs(image.alpha - expected) <= Documents.fadingImageAlphaTolerance, "shown \(image.alpha)")
    }

    @Test func anImageShowsTheAlphaOfTheTargetWidthOnceTheMotionLands() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.imageFadingWithAMeasuredWidth(png: try onePixelPNG()))
      let image = try fadingImageView(in: player)

      try await player.writeHostValue(
        Documents.resizedMeasuredBoxSide, named: Documents.measuredBoxWidthName)
      try await player.renderAndInstallFrame(
        atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
      try await player.renderSixtyHertzFrame(SizeAnimationFrameClock.settledFrame)

      let expected = Documents.fadingImageAlpha(
        atBoxWidth: CGFloat(Documents.resizedMeasuredBoxSide))
      #expect(
        abs(image.alpha - expected) <= Documents.fadingImageAlphaTolerance, "shown \(image.alpha)")
      #expect(await !player.requestsNextFrameOnceDemandSettles())
    }

    private func onePixelPNG() throws -> Data {
      let onePixel = CGSize(width: 1, height: 1)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(size: onePixel, format: format).image { _ in }
      return try #require(image.pngData())
    }

    /// The image view that shows `Documents.fadingImageID`'s bitmap.
    private func fadingImageView(
      in player: RemoteComposeNativePlayerView
    ) throws -> NativeImageView {
      let component = try #require(player.componentView(showing: Documents.fadingImageID))
      return try #require(
        component.subviews.lazy.compactMap { $0 as? NativeImageView }.first)
    }

    private func circleText(of canvas: NativeCanvasView) -> String? {
      canvas.commands.first { $0.kind == NativeSwiftDrawKind.textOnCircle }?.text
    }

    private func drawnSize(of canvas: NativeCanvasView) throws -> CGSize {
      let rect = try #require(canvas.commands.first { $0.kind == NativeSwiftDrawKind.rect })
      return CGSize(width: rect.values[2], height: rect.values[3])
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

    /// A component registered mid-motion rebuilds the views in the same session; the box keeps to
    /// the oracle's path, as the AndroidX component, not rebuilt with its view, does.
    @Test func aBoxRebuiltMidMotionKeepsToTheOraclesPath() async throws {
      let animated = try await WidthOraclePlayer.opened()
      try await animated.writeTheOracleWidth()
      // One frame in, so a frame of the motion still follows the rebuild before it lands.
      let framesBeforeUpdate = 1
      let started = try await animated.renderAnimationFrames(count: framesBeforeUpdate)
      let movingView = animated.player.componentView(showing: UIKitSizeAnimation.componentID)

      animated.player.customComponents.register(Self.registeredMidMotionName) { _ in UIView() }
      let rest = try await animated.renderAnimationFrames(
        count: UIKitSizeAnimation.animationFrames.count - framesBeforeUpdate,
        fromStep: framesBeforeUpdate)
      try #require(
        animated.player.componentView(showing: UIKitSizeAnimation.componentID) !== movingView,
        "the views are rebuilt")

      animated.expectBoxWidths(
        started + rest, matchOracleFrames: UIKitSizeAnimation.animationFrames)
    }

    /// A custom component name the document does not use.
    private static let registeredMidMotionName = "registeredMidMotion"

    /// A new document opened mid-motion on reused views shows its first layout at once, as in
    /// AndroidX (`new-doc-mid`); in a window, so frames follow and the open lands no motion itself.
    @Test func aNewDocumentOpenedMidMotionOnReusedViewsShowsItsLayoutAtOnce() async throws {
      let animated = try await WidthOraclePlayer.opened()
      let window = UIWindow.shown(holding: animated.player)
      defer { window.isHidden = true }
      try await animated.writeTheOracleWidth()
      _ = try await animated.renderAnimationFrames(count: UIKitSizeAnimation.framesBeforeUpdate)
      let movingView = animated.player.componentView(showing: UIKitSizeAnimation.componentID)

      animated.player.load(
        try NativeSizeAnimationOracle.documentData(named: sizeAnimationNextDocumentName))
      try await animated.player.waitUntilTheDocumentOpens()

      try #require(
        animated.player.componentView(showing: UIKitSizeAnimation.componentID) === movingView,
        "the views are reused")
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
