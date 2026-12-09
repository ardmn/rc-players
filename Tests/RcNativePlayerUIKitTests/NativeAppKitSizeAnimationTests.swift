#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A host write animates the AppKit views' bounds frame for frame as AndroidX lays them out (the
  /// oracle), and the host asks for frames until the change lands.
  @MainActor @Suite(.serialized) struct NativeAppKitSizeAnimationTests {
    /// Every frame lays out each container again, so a component inside the oracles' column or
    /// row keeps its motion on frames that change nothing else.
    @Test(arguments: [
      sizeAnimationWidthOracle, SizeAnimationOracleName.heightChange,
      SizeAnimationOracleName.rowShift,
    ])
    func aSizeChangeAnimatesOnTheAppKitViews(oracleName: String) throws {
      let oracle = try NativeSizeAnimationOracle.load(oracleName)

      let run = try playOnAppKit(oracle)

      #expect(
        sizeAnimationMismatches(
          expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: run.bounds) == [])
    }

    /// On every frame the host asks for another exactly while the next frame shows other bounds:
    /// the oracle's next frame, each write on its own frame, differs from this one.
    @Test func theAppKitHostAsksForFramesExactlyWhileTheNextFrameDiffers() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      let expected = oracle.expectedBoundsWithWritesOnTheirOwnFrame
      #expect(run.frames.map(\.requestsFrames) == Self.nextFrameDiffers(in: expected))
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(
        sizeAnimationMismatches(
          expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: run.bounds) == [])
    }

    /// A StateLayout branch switch rebuilds the AppKit view tree; an unrelated box animates as it
    /// does on AndroidX, whose components are not rebuilt: whether the switch comes with the box's
    /// change (0 frames in) or mid-animation.
    @Test(arguments: [0, 2])
    func aStateLayoutSwitchLeavesAnotherBoxAnimating(framesIntoTheAnimation: Int) throws {
      // The document starts on branch 0.
      let secondStateBranch = 1
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxBesideAStateLayout(initialWidth: Float(initialWidth)))
      defer { host.close() }
      let switchFrame =
        try #require(oracle.hostValueWrites.keys.min()) + framesIntoTheAnimation

      let shownWidths = try host.showFrames(of: oracle) { frame in
        host.writeHostValue(of: oracle, onFrame: frame)
        if frame == switchFrame {
          #expect(host.session.setInteger(secondStateBranch, for: Documents.stateIndexName))
        }
      } readFrame: {
        try host.boxBounds().width
      }

      let expectedWidths = try oracle.expectedBoundsWithWritesOnTheirOwnFrame.map {
        try #require($0[NativeTestDocuments.boxID]).width
      }
      #expect(
        shownWidths.count == expectedWidths.count
          && zip(expectedWidths, shownWidths).allSatisfy {
            abs($0 - $1) <= sizeAnimationBoundsTolerance
          },
        "expected \(expectedWidths), shown \(shownWidths)")
    }

    /// The views of a tree a StateLayout switch replaces mid-motion stay for the cross-fade but hand
    /// their motion over (design 4.4): none of them moves again, and the host asks for frames
    /// exactly while the document's next frame shows other bounds.
    @Test func theViewsKeptForAStateLayoutCrossFadeNoLongerMove() throws {
      // The document starts on branch 0 and switches two frames into the motion the write starts.
      let secondStateBranch = 1
      let framesIntoTheAnimation = 2
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxBesideAStateLayout(initialWidth: Float(initialWidth)))
      defer { host.close() }
      let switchFrame =
        try #require(oracle.hostValueWrites.keys.min()) + framesIntoTheAnimation
      var replacedViews: [NSView] = []
      var replacedFramesAtTheSwitch: [CGRect] = []

      let frames = try oracle.documentClockSeconds.enumerated().map { index, clockSeconds in
        let frame = index + 1
        host.writeHostValue(of: oracle, onFrame: frame)
        if frame == switchFrame {
          replacedViews = host.view.subviews.flatMap(Self.viewAndDescendants)
          #expect(host.session.setInteger(secondStateBranch, for: Documents.stateIndexName))
        }
        try host.showFrame(atSeconds: clockSeconds)
        // Lays the kept tree out too, as AppKit may while it is still in the window.
        host.layOutEveryViewAgain()
        if frame == switchFrame { replacedFramesAtTheSwitch = replacedViews.map(\.frame) }
        return (bounds: try host.everyComponentsBounds(), requestsFrames: host.requestsFrames)
      }

      #expect(replacedViews.allSatisfy { $0.window != nil }, "kept for the cross-fade")
      #expect(replacedViews.map(\.frame) == replacedFramesAtTheSwitch)
      #expect(frames.map(\.requestsFrames) == Self.nextFrameDiffers(in: frames.map(\.bounds)))
    }

    /// For each frame of `frames`, whether the next one differs from it; false for the last.
    private static func nextFrameDiffers(in frames: [[Int: CGRect]]) -> [Bool] {
      frames.indices.map { frame in frame + 1 < frames.count && frames[frame + 1] != frames[frame] }
    }

    /// `view` and every view below it.
    private static func viewAndDescendants(_ view: NSView) -> [NSView] {
      [view] + view.subviews.flatMap(viewAndDescendants)
    }

    typealias Documents = NativeSizeAnimationTestDocuments

    /// What one AppKit run showed on each frame: the oracle components' bounds, and whether the
    /// view asked for another frame after it.
    private struct AppKitRun {
      let frames: [(bounds: [Int: CGRect], requestsFrames: Bool)]

      var bounds: [[Int: CGRect]] { frames.map(\.bounds) }
      var frameCount: Int { frames.count }

      /// Whether the view asked for another frame after showing 1-based frame `frame`.
      func asksForAnotherFrame(after frame: Int) -> Bool { frames[frame - 1].requestsFrames }
    }

    /// Plays `oracle` as a host that writes named values does: each write goes to the session,
    /// then the view resolves and lays out the frame at the oracle's clock, `layoutPassesPerFrame`
    /// times.
    private func playOnAppKit(
      _ oracle: NativeSizeAnimationOracle, layoutPassesPerFrame: Int = 1
    ) throws -> AppKitRun {
      let host = try AppKitSizeAnimationHost(document: oracle.documentData(), laysOut: false)
      defer { host.close() }
      let componentIDs = try #require(oracle.expectedBounds.first).keys
      let frames = try host.showFrames(of: oracle) { frame in
        host.writeHostValue(of: oracle, onFrame: frame)
      } readFrame: {
        for _ in 1..<layoutPassesPerFrame { host.layOutEveryViewAgain() }
        let bounds = try componentIDs.reduce(into: [Int: CGRect]()) { bounds, componentID in
          bounds[componentID] = try host.bounds(of: componentID)
        }
        return (bounds: bounds, requestsFrames: host.requestsFrames)
      }
      return AppKitRun(frames: frames)
    }
  }
#endif
