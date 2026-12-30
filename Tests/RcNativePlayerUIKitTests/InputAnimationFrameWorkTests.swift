#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Neither an input nor a layout is a frame: they start no loop of frames in the player.
  @MainActor @Suite struct InputAnimationFrameWorkTests {
    private static let framesOfACount = 10
    private static let pauseSeconds = 5.0

    /// A host that answers each haptic of a player by a write to it.
    @MainActor final class HapticAnswers {
      /// Ends a loop, so that a player with one fails the test and does not hang it.
      private static let mostAnswers = 100

      weak var view: RemoteComposeNativePlayerView?
      private(set) var haptics = 0
      private(set) var unanswered = 0

      func receive(_ event: RemoteComposeNativePlayerEvent) {
        guard case .haptic = event else { return }
        haptics += 1
        guard let view, haptics <= Self.mostAnswers else { return }

        unanswered += 1
        Task {
          _ = await view.setFloat(Float(haptics), for: InputAnimationDocument.answerName)
          unanswered -= 1
        }
      }
    }

    @Test func aHostWriteThatAnswersAHapticBringsNoOtherHaptic() async throws {
      let answers = HapticAnswers()
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, playsHaptics: true), onEvent: answers.receive)
      func waitForTheAnswers() async throws {
        try await waitUntil("each haptic is answered") {
          answers.unanswered == 0 && player.isSettled
        }
      }
      answers.view = player.view
      try await player.send(.hostWrite)
      // The frame of this instant plays its haptic before the count starts.
      try await player.refreshTheDisplay()
      try await waitForTheAnswers()
      let hapticsBefore = answers.haptics

      for _ in 0..<Self.framesOfACount {
        try await player.playFrames(1)
        try await waitForTheAnswers()
      }

      #expect(answers.haptics - hapticsBefore == Self.framesOfACount)
    }

    /// The pager's scroll extents change with its width.
    @Test func aScrollLayoutAfterAPauseSettles() async throws {
      let clock = InputAnimationClock()
      let window = UIWindow(
        frame: CGRect(origin: .zero, size: try ScrollMetricsDocument.paged.size))
      let view = RemoteComposeNativePlayerView(
        data: try ScrollMetricsDocument.paged.encodedBytes, resourceResolver: nil, clock: clock,
        onError: { Issue.record("\($0)") })
      func waitForTheLayout() async throws {
        try await waitUntil("the layout is resolved") {
          view.layoutIfNeeded()
          return !view.isOpeningDocument && !view.isBusy && !view.hasOutstandingInput
        }
      }
      view.frame = window.bounds
      window.addSubview(view)
      window.isHidden = false
      try await waitForTheLayout()

      clock.advance(by: Self.pauseSeconds)
      view.frame.size.width /= 2
      try await waitForTheLayout()
      view.setNeedsLayout()
      view.layoutIfNeeded()

      #expect(!view.hasOutstandingInput)
      #expect(view.displayLink == nil)
    }
  }
#endif
