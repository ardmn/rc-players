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

    /// The frame before the first write asks for no frame, the write's own frame asks for the next
    /// one, and the last frame, after every write has landed, asks for none.
    @Test func theAppKitHostAsksForFramesUntilTheChangeHasLanded() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let firstWriteFrame = try #require(oracle.hostValueWrites.keys.min())
      try #require(firstWriteFrame >= 2, "the oracle has a frame before the write")

      let run = try playOnAppKit(oracle)

      #expect(!run.asksForAnotherFrame(after: firstWriteFrame - 1), "nothing changed yet")
      #expect(run.asksForAnotherFrame(after: firstWriteFrame), "the write starts the animation")
      #expect(!run.asksForAnotherFrame(after: run.frameCount), "the last write has landed")
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(
        sizeAnimationMismatches(
          expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: run.bounds) == [])
    }

    /// A StateLayout branch switch rebuilds the AppKit view tree; an unrelated box animating
    /// meanwhile keeps animating, as it does on AndroidX, whose components are not rebuilt.
    @Test func aStateLayoutSwitchMidAnimationLeavesAnotherBoxAnimating() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxBesideAStateLayout(initialWidth: Float(initialWidth)))
      defer { host.close() }
      let switchFrame =
        try #require(oracle.hostValueWrites.keys.min()) + Self.framesIntoTheAnimation

      let shownWidths = try host.showFrames(of: oracle) { frame in
        host.writeHostValue(of: oracle, onFrame: frame)
        if frame == switchFrame {
          #expect(host.session.setInteger(Self.secondStateBranch, for: Documents.stateIndexName))
        }
      } readFrame: {
        try host.boxBounds().width
      }

      let expectedWidths = oracle.expectedBoundsWithWritesOnTheirOwnFrame.compactMap {
        $0[NativeTestDocuments.boxID]?.width
      }
      #expect(
        zip(expectedWidths, shownWidths).allSatisfy {
          abs($0 - $1) <= sizeAnimationBoundsTolerance
        },
        "expected \(expectedWidths), shown \(shownWidths)")
    }

    typealias Documents = NativeSizeAnimationTestDocuments

    /// How many frames after the first write the StateLayout switches: mid-animation.
    private static let framesIntoTheAnimation = 2
    /// The StateLayout branch the switch shows; the document starts on branch 0.
    private static let secondStateBranch = 1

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
