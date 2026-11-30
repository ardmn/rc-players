#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// The UIKit player plays the session's bounds animations on its own views, through its frame
  /// pump: a host write is shown one frame late, then animates as AndroidX remote-core does, and the
  /// player asks for frames until it has landed. A host update unrelated to the animation does not
  /// restart it, and a new document starts without one.
  ///
  /// The write's own frame (the player resolves one per input) is the lag frame, so each animation
  /// starts one frame earlier than in the oracle, whose write lands between two paints: the
  /// oracle's frames 3-6 of `width-step100` are this run's frames after the write.
  @MainActor @Suite struct NativeUIKitSizeAnimationTests {
    @Test func aHostWriteAnimatesOnTheUIKitViewsAndAsksForFramesUntilItLands() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let player = try await openedPlayer(oracle.documentData())

      try await write(Self.firstWrittenWidth(oracle), to: player)
      let lagFrameRequestsMore = player.frameSchedule.requestsNextFrame
      let widths = try await frameWidths(player, count: Self.animationFrames.count)

      #expect(lagFrameRequestsMore)
      expectWidths(widths, match: oracle, frames: Self.animationFrames)
      #expect(!player.frameSchedule.requestsNextFrame, "the write has landed")
    }

    @Test func reloadingTheSameBytesMidAnimationDoesNotRestartIt() async throws {
      let oracle = try NativeSizeAnimationOracle.load(Self.oracleName)
      let data = try oracle.documentData()
      let player = try await openedPlayer(data)
      try await write(Self.firstWrittenWidth(oracle), to: player)
      let started = try await frameWidths(player, count: Self.framesBeforeUpdate)

      // What SwiftUI's `updateUIView` does on any update of the enclosing view.
      player.load(data)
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

      player.load(try NativeSizeAnimationOracle.documentData(named: Self.nextDocumentName))
      try await waitUntil("the new document opens") { !player.isBusy }
      player.layoutIfNeeded()

      let newDocument = try NativeSizeAnimationOracle.load(Self.newDocumentOracleName)
      let shown = try #require(shownWidth(in: player))
      let expected = try #require(
        newDocument.expectedBounds[Self.newDocumentFirstFrame - 1][Self.componentID])
      #expect(abs(shown - expected.width) <= sizeAnimationBoundsTolerance)
      #expect(!player.frameSchedule.requestsNextFrame)
    }

    private static let oracleName = "width-step100"
    /// `new-doc-mid-step100` shows `new-doc-mid-next`'s own width from the frame it opens on.
    private static let newDocumentOracleName = "new-doc-mid-step100"
    private static let nextDocumentName = "new-doc-mid-next"
    private static let newDocumentFirstFrame = 4
    /// The box the oracle documents resize.
    private static let componentID = 10
    /// The oracle frames from the start of the first animation to its end.
    private static let animationFrames = 3...6
    /// How many animation frames play before the mid-animation update.
    private static let framesBeforeUpdate = 2
    /// The oracle's clock step between frames.
    private static let frameStepSeconds: TimeInterval = 0.1

    private static func firstWrittenWidth(_ oracle: NativeSizeAnimationOracle) throws -> Float {
      let frame = try #require(oracle.hostValueWrites.keys.min())
      return try #require(oracle.hostValueWrites[frame])
    }

    private func openedPlayer(_ data: Data) async throws -> RemoteComposeNativePlayerView {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = RemoteComposeNativePlayerView(
        data: data, resourceResolver: nil, onError: { errors.append($0) })
      player.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      try await waitUntil("the document opens") { !player.isOpeningDocument && !player.isBusy }
      player.layoutIfNeeded()
      try #require(errors.isEmpty, "\(errors)")
      return player
    }

    /// Writes the host value and lays out the frame the write produces: the lag frame.
    private func write(_ value: Float, to player: RemoteComposeNativePlayerView) async throws {
      #expect(await player.setFloat(value, for: sizeAnimationHostValueName))
      try await waitUntil("the write's frame is installed") { !player.isBusy }
      player.layoutIfNeeded()
    }

    /// Renders `count` frames a clock step apart, the first at step `firstStep + 1`, and returns
    /// the box's width on each.
    private func frameWidths(
      _ player: RemoteComposeNativePlayerView, count: Int, from firstStep: Int = 0
    ) async throws -> [CGFloat] {
      var widths: [CGFloat] = []
      for step in firstStep..<(firstStep + count) {
        player.renderFrame(at: TimeInterval(step + 1) * Self.frameStepSeconds)
        try await waitUntil("frame \(step + 1) is installed") { !player.isBusy }
        player.layoutIfNeeded()
        widths.append(try #require(shownWidth(in: player)))
      }
      return widths
    }

    /// The box's width as the views show it, found by the identifier the UIKit renderer gives
    /// each component view.
    private func shownWidth(in player: RemoteComposeNativePlayerView) -> CGFloat? {
      let identifier = "rc-native-component-\(Self.componentID)"
      var pending: [UIView] = [player]
      while let view = pending.popLast() {
        if view.accessibilityIdentifier == identifier { return view.frame.width }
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
#endif
