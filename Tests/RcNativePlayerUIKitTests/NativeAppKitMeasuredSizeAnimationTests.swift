#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @_spi(Conformance) @_spi(LayoutAnimation) @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeAppKitSizeAnimationTests {
    /// AndroidX publishes the target size for layout and the visible size for canvas commands.
    @MainActor @Suite struct MeasuredSize {
      @Test(arguments: [true, false], [true, false])
      func aCanvasReadsTheSizeShownOnThatFrame(
        animatesLayout: Bool, slowFollower: Bool
      ) throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.canvasDrawingAMeasuredSize(slowFollower: slowFollower),
          inWindow: animatesLayout)
        defer { host.close() }
        let initialSide = CGFloat(Documents.initialMeasuredBoxWidth)
        let finalSide = CGFloat(Documents.resizedMeasuredBoxSide)

        #expect(try drawnSize(in: host) == CGSize(width: initialSide, height: initialSide))
        host.writeBoxWidth(Documents.resizedMeasuredBoxSide)
        try host.showFrame(atSeconds: 0)
        let writeSide = animatesLayout ? initialSide : finalSide
        #expect(try drawnSize(in: host) == CGSize(width: writeSide, height: writeSide))

        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
        let shown = try host.boxBounds().size
        if animatesLayout {
          #expect(shown.width > finalSide && shown.width < initialSide)
        }
        #expect(try drawnSize(in: host) == shown)
        let canonicalFloats = host.session.currentValues().floats
        #expect(canonicalFloats[Documents.measuredWidthVariableID] == Float(finalSide))
        #expect(canonicalFloats[Documents.measuredContentHeightVariableID] == Float(finalSide))
        let follower = try host.bounds(of: Documents.followingBoxID).width
        if animatesLayout && slowFollower {
          #expect(follower > shown.width && follower < initialSide)
        } else {
          #expect(follower == shown.width)
        }

        try host.showFrame(
          atSeconds: TimeInterval(Documents.slowFollowerMilliseconds)
            / SizeAnimationFrameClock.millisecondsPerSecond)
        #expect(try drawnSize(in: host) == CGSize(width: finalSide, height: finalSide))
        #expect(try host.bounds(of: Documents.followingBoxID).width == finalSide)
        #expect(!host.requestsFrames)
      }

      @Test func zeroSizeTargetDoesNotUseTheAncestorSize() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.canvasDrawingAMeasuredSize())
        defer { host.close() }

        host.writeBoxWidth(0)
        try host.showFrame(atSeconds: 0)
        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
        let shown = try host.boxBounds().size
        #expect(shown.width > 0)
        #expect(try drawnSize(in: host) == shown)
        let targetValues = host.session.currentValues().floats
        #expect(targetValues[Documents.measuredWidthVariableID] == 0)
        #expect(targetValues[Documents.measuredContentHeightVariableID] == 0)

        try host.showFrame(SizeAnimationFrameClock.settledFrame)
        #expect(try drawnSize(in: host) == .zero)
        #expect(!host.requestsFrames)
      }

      @Test func repeatedCanvasIDsAreRefusedBeforePainting() {
        #expect(throws: NativeSwiftCoreError.self) {
          try NativeSwiftDocumentSession.open(
            data: Documents.canvasDrawingAMeasuredSize(repeatsCanvasID: true))
        }
      }

      @Test func hostTextWriteInvalidatesTheIdentityOfTheTargetFrame() throws {
        let session = try NativeSwiftDocumentSession.open(
          data: Documents.canvasDrawingAMeasuredSize())
        let first = try session.snapshot()
        let cached = try session.snapshot()
        #expect(first.componentPaintSnapshotVersion != 0)
        #expect(cached.componentPaintSnapshotVersion == first.componentPaintSnapshotVersion)

        let text = "host text"
        #expect(session.setString(text, for: Documents.paintTestTextName))
        let replaced = try session.snapshot()
        #expect(replaced.componentPaintSnapshotVersion != first.componentPaintSnapshotVersion)
        #expect(replaced.hostStrings.contains(text))
      }

      @Test func aCircleTextAsLongAsTheCountedOneIsShownMidMotion() throws {
        var errors: [String] = []
        let host = try AppKitSizeAnimationHost(
          document: Documents.canvasWritingAMeasuredWidth(.width), onError: { errors.append($0) })
        defer { host.close() }

        host.writeBoxWidth(Documents.resizedMeasuredBoxSide)
        try host.showFrame(atSeconds: 0)
        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

        let shownWidth = try host.boxBounds().width
        #expect(errors.isEmpty, "\(errors)")
        #expect(try circleText(in: host) == String(Int(shownWidth)))
      }

      /// AppKit keeps the accounted commands as the core's snapshots.
      @Test func aCircleTextAsLongAsTheCountedOneKeepsTheFramesAccounting() throws {
        let threeDigitWidth: Float = 100
        let accounted = try Documents.laidOutCircleCommands(.width)

        let sameDigits = try Documents.circleCommands(
          .width, shownWidth: Documents.resizedMeasuredBoxSide)
        let moreDigits = try Documents.circleCommands(.width, shownWidth: threeDigitWidth)

        #expect(NativeFrameBudget().chargesTheSame(accounted, as: sameDigits))
        #expect(!NativeFrameBudget().chargesTheSame(accounted, as: moreDigits))
      }

      @Test func aCircleTextLongerThanTheCountedOneIsRefusedMidMotionOverTheTextLimit() throws {
        var errors: [String] = []
        let limitBytes = Documents.peakingNumberDigitsHalfWay - 1
        let host = try AppKitSizeAnimationHost(
          document: Documents.canvasWritingAMeasuredWidth(.peakingMidMotion),
          executionLimits: try RemoteComposeNativeExecutionLimits(maximumTextBytes: limitBytes),
          onError: { errors.append($0) })
        defer { host.close() }

        host.writeBoxWidth(Documents.resizedMeasuredBoxSide)
        try host.showFrame(atSeconds: 0)
        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

        let refusal = RemoteComposeNativeLimitError.textTooLong(
          actual: Documents.peakingNumberDigitsHalfWay, maximum: limitBytes)
        #expect(errors.contains { $0.contains(refusal.localizedDescription) }, "\(errors)")
        #expect(try circleText(in: host) == Documents.peakingNumberTextAtTheEnds)
      }

      /// AndroidX repaints an ImageLayout each frame at its alpha of that frame
      /// (ImageLayout.java:76 and :169 at eea249910d72), which reads the box's shown width.
      @Test func anImageShowsTheAlphaOfTheShownWidthMidMotion() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.imageFadingWithAMeasuredWidth(png: try onePixelPNG()))
        defer { host.close() }

        host.writeBoxWidth(Documents.resizedMeasuredBoxSide)
        try host.showFrame(atSeconds: 0)
        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)

        let expected = Documents.fadingImageAlpha(atBoxWidth: try host.boxBounds().width)
        let shown = try imageAlpha(in: host)
        #expect(abs(shown - expected) <= Documents.fadingImageAlphaTolerance, "shown \(shown)")
      }

      @Test func anImageShowsTheAlphaOfTheTargetWidthOnceTheMotionLands() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.imageFadingWithAMeasuredWidth(png: try onePixelPNG()))
        defer { host.close() }

        host.writeBoxWidth(Documents.resizedMeasuredBoxSide)
        try host.showFrame(atSeconds: 0)
        try host.showFrame(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds / 2)
        try host.showFrame(SizeAnimationFrameClock.settledFrame)

        let expected = Documents.fadingImageAlpha(
          atBoxWidth: CGFloat(Documents.resizedMeasuredBoxSide))
        let shown = try imageAlpha(in: host)
        #expect(abs(shown - expected) <= Documents.fadingImageAlphaTolerance, "shown \(shown)")
        #expect(!host.requestsFrames)
      }

      private func onePixelPNG() throws -> Data {
        try NativeAppKitCanvasOperandTests.transparentPNG(width: 1, height: 1)
      }

      /// The alpha of the document's only image view, `Documents.fadingImageID`'s.
      private func imageAlpha(in host: AppKitSizeAnimationHost) throws -> CGFloat {
        func imageView(in view: NSView) -> NSImageView? {
          (view as? NSImageView) ?? view.subviews.lazy.compactMap(imageView(in:)).first
        }
        return try #require(imageView(in: host.view)).alphaValue
      }

      private func circleText(in host: AppKitSizeAnimationHost) throws -> String? {
        let canvas = try #require(canvases(in: host).first)
        return canvas.commands.first { $0.kind == NativeSwiftDrawKind.textOnCircle }?.text
      }

      private func canvases(in host: AppKitSizeAnimationHost) -> [NativeMacCanvasView] {
        host.view.subviews.flatMap(\.subviews).flatMap(\.subviews)
          .compactMap { $0 as? NativeMacCanvasView }
      }

      private func drawnSize(in host: AppKitSizeAnimationHost) throws -> CGSize {
        let canvas = try #require(canvases(in: host).first)
        let rect = try #require(canvas.commands.first { $0.kind == NativeSwiftDrawKind.rect })
        return CGSize(
          width: CGFloat(rect.geometryValues[2]), height: CGFloat(rect.geometryValues[3]))
      }

      /// A box bound to another box's width animates with it frame for frame instead of chasing it.
      @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() throws {
        let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
        let firstWriteFrame = try #require(oracle.hostValueWrites.keys.min())
        let firstWrite = try #require(oracle.hostValueWrites[firstWriteFrame])
        let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
        defer { host.close() }

        let widths = try host.showFrames(of: oracle) { frame in
          if frame == firstWriteFrame { host.writeBoxWidth(firstWrite) }
        } readFrame: {
          (
            box: try host.boxBounds().width,
            following: try host.bounds(of: Documents.followingBoxID).width
          )
        }

        #expect(widths.allSatisfy { $0.box == $0.following }, "\(widths)")
        let isBetweenFirstAndLast = { (width: CGFloat) in
          width != widths.first?.box && width != widths.last?.box
        }
        #expect(widths.contains { isBetweenFirstAndLast($0.box) }, "the box animated")
      }

      /// A measured binding is refined inside the frame that measured it, so a document opens at its
      /// measured geometry with no animation from the estimate.
      @Test func aBoxBoundToAMeasuredWidthOpensAtThatWidth() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxFollowingAMeasuredWidth(), laysOut: false)
        defer { host.close() }

        host.layOut()

        #expect(
          try host.bounds(of: Documents.followingBoxID).width
            == CGFloat(Documents.initialMeasuredBoxWidth))
        #expect(!host.requestsFrames)
      }

      typealias Documents = NativeSizeAnimationTestDocuments
    }
  }
#endif
