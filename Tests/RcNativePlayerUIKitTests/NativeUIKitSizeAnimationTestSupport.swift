#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// Values the UIKit size-animation suites share, traced to the width oracle and to AndroidX's
  /// default animation spec.
  enum UIKitSizeAnimation {
    /// The box the oracle documents resize, as `NativeTestDocuments` numbers it too.
    static let componentID = NativeTestDocuments.boxID
    /// The oracle frame its first motion starts on, at its origin.
    static let oracleMotionStartFrame = 3
    /// The oracle frames from 100 ms into that motion to its end.
    static let animationFrames = (oracleMotionStartFrame + 1)...6
    /// How many animation frames play before a mid-animation update.
    static let framesBeforeUpdate = 2
    /// The oracle clock's index the first render after the write reads: 100 ms after the write's
    /// own frame at time 0, which starts the motion.
    static let firstFrameAfterWriteIndex = 1
    /// The default spec's motion duration (`AnimationSpec.java`), in seconds.
    static let defaultMotionSeconds =
      TimeInterval(NativeSwiftAnimationSpec.default.motionDuration) / millisecondsPerSecond
    static let millisecondsPerSecond: TimeInterval = 1_000
    /// The oracles' clock step: 100 ms, a third of the default motion.
    static let oracleStepSeconds = defaultMotionSeconds / 3
    static let framesPerSecond: TimeInterval = 60
    /// A 60 Hz frame after any default-spec animation started on frame 1 has ended.
    static let settledFrame = Int(framesPerSecond)
    /// A width other than the oracle's writes, for a second write.
    static let otherWrittenWidth: Float = 40
  }

  /// A window-less player showing the width oracle's document, with the oracle and the width its
  /// first host write sets.
  @MainActor struct WidthOraclePlayer {
    let oracle: NativeSizeAnimationOracle
    let player: RemoteComposeNativePlayerView
    /// The player's clock, which also stands in for the system clock.
    let clock: NativeManualPlayerClock
    /// The width the oracle's first host write sets, in points.
    let writtenWidth: Float

    /// Opens the oracle's document; when `hostRendersFrames`, the host renders its frame 0.
    static func opened(hostRendersFrames: Bool = true) async throws -> WidthOraclePlayer {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let clock = NativeManualPlayerClock()
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: oracle.documentData(), hostRendersFrames: hostRendersFrames, clock: clock)
      let firstWriteFrame = try #require(oracle.hostValueWrites.keys.min())
      let writtenWidth = try #require(oracle.hostValueWrites[firstWriteFrame])
      return WidthOraclePlayer(
        oracle: oracle, player: player, clock: clock, writtenWidth: writtenWidth)
    }

    /// Writes the oracle's first width and lays out the frame the write produces.
    func writeTheOracleWidth() async throws {
      try await player.writeHostValue(writtenWidth)
    }

    /// Whether the box shows the written width, that is the animation has landed.
    func showsTheWrittenWidth() throws -> Bool {
      try player.showsBoxWidth(writtenWidth)
    }

    /// The box width the oracle expects on its 1-based `frame`.
    func oracleBoxWidth(onFrame frame: Int) throws -> CGFloat {
      try #require(oracle.expectedBounds[frame - 1][UIKitSizeAnimation.componentID]).width
    }

    /// Renders `count` frames on the oracle's clock, the first at animation step `firstStep`
    /// (step 0 is 100 ms after the write's own frame), and returns the box width on each.
    func renderAnimationFrames(count: Int, fromStep firstStep: Int = 0) async throws -> [CGFloat] {
      let clockSeconds = oracle.documentClockSeconds
      var widths: [CGFloat] = []
      for step in firstStep..<(firstStep + count) {
        let oracleClockIndex = step + UIKitSizeAnimation.firstFrameAfterWriteIndex
        try await player.renderAndInstallFrame(atSeconds: clockSeconds[oracleClockIndex])
        widths.append(try #require(player.shownBoxWidth))
      }
      return widths
    }

    /// Expects `widths` to be the oracle's box widths on its 1-based `frames`.
    func expectBoxWidths(
      _ widths: [CGFloat], matchOracleFrames frames: ClosedRange<Int>,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      let expected = frames.compactMap {
        oracle.expectedBounds[$0 - 1][UIKitSizeAnimation.componentID]?.width
      }
      let differs = zip(expected, widths).contains { abs($0 - $1) > sizeAnimationBoundsTolerance }
      #expect(
        widths.count == expected.count && !differs, "expected \(expected), shown \(widths)",
        sourceLocation: sourceLocation)
    }
  }

  extension RemoteComposeNativePlayerView {
    /// A window-less player showing `documentBytes`; when `hostRendersFrames`, the host renders
    /// its frame 0 with `renderFrame(at:)`. `clock` also stands in for the system clock.
    static func openedWithoutAWindow(
      documentBytes: Data, hostRendersFrames: Bool = true,
      clock: NativeManualPlayerClock = NativeManualPlayerClock()
    ) async throws -> RemoteComposeNativePlayerView {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = RemoteComposeNativePlayerView(
        data: documentBytes, resourceResolver: nil, clock: clock,
        onError: { errors.append($0) })
      player.layoutAnimationSystemSeconds = { clock.now() }
      player.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      try await player.waitUntilTheDocumentOpens()
      if hostRendersFrames {
        try await player.renderAndInstallFrame(atSeconds: 0)
      }
      try #require(errors.isEmpty, "\(errors)")
      return player
    }

    /// Waits until the loaded document opens, then lays it out.
    func waitUntilTheDocumentOpens() async throws {
      try await waitUntil("the document opens") { !isOpeningDocument && !isBusy }
      layoutIfNeeded()
    }

    /// Waits until the pending frame is installed, then lays it out.
    func installThePendingFrame() async throws {
      try await waitUntil("the pending frame is installed") { !isBusy }
      layoutIfNeeded()
    }

    /// Renders a host frame at document-clock `seconds` and lays it out.
    func renderAndInstallFrame(atSeconds seconds: TimeInterval) async throws {
      renderFrame(at: seconds)
      try await installThePendingFrame()
    }

    /// Renders and lays out 60 Hz frame `frame`.
    func renderSixtyHertzFrame(_ frame: Int) async throws {
      try await renderAndInstallFrame(
        atSeconds: TimeInterval(frame) / UIKitSizeAnimation.framesPerSecond)
    }

    /// Writes host value `name` and lays out the frame the write produces.
    func writeHostValue(_ hostValue: Float, named name: String = sizeAnimationHostValueName)
      async throws
    {
      #expect(await setFloat(hostValue, for: name))
      try await installThePendingFrame()
    }

    /// Whether the player asks for another frame once the layout pass's demand change (re-decided
    /// on the main queue after the pass) has been applied.
    func requestsNextFrameOnceDemandSettles() async -> Bool {
      await drainMainQueue()
      return frameSchedule.requestsNextFrame
    }

    /// The oracle box's width as the views show it.
    var shownBoxWidth: CGFloat? {
      componentView(showing: UIKitSizeAnimation.componentID)?.frame.width
    }

    /// Whether the oracle box shows `width`, within the oracle's tolerance.
    func showsBoxWidth(_ width: Float) throws -> Bool {
      abs(try #require(shownBoxWidth) - CGFloat(width)) <= sizeAnimationBoundsTolerance
    }

    /// The document view the player shows.
    func shownDocumentView() throws -> NativeDocumentView {
      try #require(subviews.lazy.compactMap { $0 as? NativeDocumentView }.first)
    }
  }

  extension UIView {
    /// The view under this one showing component `componentID`.
    func componentView(showing componentID: Int) -> NativeComponentView? {
      var pending: [UIView] = [self]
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
  }

  extension UIWindow {
    /// A shown window, the size of the oracle documents, holding `player`.
    static func shown(holding player: UIView) -> UIWindow {
      let window = UIWindow(frame: CGRect(origin: .zero, size: sizeAnimationDocumentSize))
      window.addSubview(player)
      window.isHidden = false
      return window
    }
  }

  /// Returns once the main queue has run everything queued before this call.
  func drainMainQueue() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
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
