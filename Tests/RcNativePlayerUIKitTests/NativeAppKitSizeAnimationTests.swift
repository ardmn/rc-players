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

      let expectedWidths = try Self.oracleBoxWidths(of: oracle)
      #expect(
        sizeAnimationWidths(shownWidths, match: expectedWidths),
        "expected \(expectedWidths), shown \(shownWidths)")
    }

    /// A box inside a container whose size never changes animates as the oracle's box, and the
    /// host asks for frames exactly while the next frame differs, on frames that reuse the
    /// resolved document.
    @Test func aBoxInAFixedContainerAnimatesOnFramesThatReuseTheDocument() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxInAFixedBoxBesideACanvas(initialWidth: Float(initialWidth)))
      defer { host.close() }

      let shown = try host.showFrames(of: oracle) { frame in
        host.writeHostValue(of: oracle, onFrame: frame)
      } readFrame: {
        (width: try host.boxBounds().width, requestsFrames: host.requestsFrames)
      }

      let expectedWidths = try Self.oracleBoxWidths(of: oracle)
      let shownWidths = shown.map(\.width)
      #expect(
        sizeAnimationWidths(shownWidths, match: expectedWidths),
        "expected \(expectedWidths), shown \(shownWidths)")
      #expect(
        shown.map(\.requestsFrames)
          == Self.nextFrameDiffers(in: oracle.expectedBoundsWithWritesOnTheirOwnFrame))
    }

    /// The views a StateLayout switch replaces mid-motion stay for the cross-fade but hand their
    /// motion over: laid out again on every later frame, none of them moves.
    @Test func theViewsKeptForAStateLayoutCrossFadeNoLongerMove() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try Self.playStateLayoutSwitchMidMotion(of: oracle)

      #expect(run.replacedViews.map(\.frame) == run.replacedFramesAtTheSwitch)
    }

    /// Across a StateLayout switch mid-motion the host asks for frames exactly while the oracle's
    /// next frame differs: the new branch shows its first layout at once, starting no motion.
    @Test func aStateLayoutSwitchMidMotionAsksForFramesExactlyWhileTheOraclesNextFrameDiffers()
      throws
    {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try Self.playStateLayoutSwitchMidMotion(of: oracle)

      #expect(
        run.requestsFrames
          == Self.nextFrameDiffers(in: oracle.expectedBoundsWithWritesOnTheirOwnFrame))
    }

    /// What `playStateLayoutSwitchMidMotion(of:)` saw: the views the switch replaced, their frames
    /// on the switch frame and at the end, and whether the host asked for a frame after each one.
    private struct StateLayoutSwitchRun {
      let replacedViews: [NSView]
      let replacedFramesAtTheSwitch: [CGRect]
      let requestsFrames: [Bool]
    }

    /// Plays `oracle` beside same-size StateLayout branches, switching branch mid-motion and laying
    /// every view out again each frame, as AppKit may while the old tree is in the window.
    private static func playStateLayoutSwitchMidMotion(
      of oracle: NativeSizeAnimationOracle
    ) throws -> StateLayoutSwitchRun {
      // The document starts on branch 0.
      let secondStateBranch = 1
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxBesideAStateLayout(
          initialWidth: Float(initialWidth), branchSides: Documents.sameSizeStateBranchSides))
      defer { host.close() }
      let switchFrame =
        try #require(oracle.hostValueWrites.keys.min()) + framesIntoTheMotionBeforeARebuild
      var replacedViews: [NSView] = []
      var replacedFramesAtTheSwitch: [CGRect] = []

      let requestsFrames = try host.showFrames(of: oracle) { frame in
        host.writeHostValue(of: oracle, onFrame: frame)
        if frame == switchFrame {
          replacedViews = host.view.subviews.flatMap(Self.viewsAndDescendants(of:))
          try #require(!replacedViews.isEmpty)
          #expect(host.session.setInteger(secondStateBranch, for: Documents.stateIndexName))
        }
      } readFrame: {
        host.layOutEveryViewAgain()
        if replacedFramesAtTheSwitch.isEmpty, !replacedViews.isEmpty {
          try #require(replacedViews.allSatisfy { $0.window != nil }, "kept for the cross-fade")
          replacedFramesAtTheSwitch = replacedViews.map(\.frame)
        }
        return host.requestsFrames
      }
      return StateLayoutSwitchRun(
        replacedViews: replacedViews, replacedFramesAtTheSwitch: replacedFramesAtTheSwitch,
        requestsFrames: requestsFrames)
    }

    /// Oracle frames from the write starting a motion to a rebuild inside it: any before it ends.
    private static let framesIntoTheMotionBeforeARebuild = 2

    /// `oracle`'s box width on each frame, each write on its own frame.
    private static func oracleBoxWidths(of oracle: NativeSizeAnimationOracle) throws -> [CGFloat] {
      try oracle.expectedBoundsWithWritesOnTheirOwnFrame.map {
        try #require($0[NativeTestDocuments.boxID]).width
      }
    }

    /// For each frame of `frames`, whether the next one differs from it; false for the last.
    private static func nextFrameDiffers(in frames: [[Int: CGRect]]) -> [Bool] {
      frames.indices.map { frame in frame + 1 < frames.count && frames[frame + 1] != frames[frame] }
    }

    /// `view` and every view below it.
    private static func viewsAndDescendants(of view: NSView) -> [NSView] {
      [view] + view.subviews.flatMap(viewsAndDescendants(of:))
    }

    typealias Documents = NativeSizeAnimationTestDocuments

    /// What one AppKit run showed on each frame: the oracle components' bounds, and whether the
    /// view asked for another frame after it.
    private struct AppKitRun {
      let frames: [(bounds: [Int: CGRect], requestsFrames: Bool)]

      var bounds: [[Int: CGRect]] { frames.map(\.bounds) }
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
