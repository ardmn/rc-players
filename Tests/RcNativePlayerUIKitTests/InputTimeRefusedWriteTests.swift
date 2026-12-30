#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// A target that the player refuses leaves the animation as it was before the write.
  @MainActor @Suite struct InputTimeRefusedWriteTests {
    /// Both animations are well on their way, and far from their end.
    private static let framesBeforeTheRefusal = 6
    /// Longer than both animations last.
    private static let framesAfterTheRefusal = 70
    private static let secondsBeforeTheNextWrite: TimeInterval = 5
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67

    /// What the player told its host.
    private final class Errors {
      var shown: [RemoteComposeNativePlayerError] = []
    }

    private let errors = Errors()

    /// Its target breaks a limit of `playerWithALimitedTarget`.
    private func refuseATarget(of player: InputAnimationPlayer) async throws {
      let pastTheLimit = RemoteComposeNativeNamedValue.float(
        InputAnimationDocument.largestCoordinate + 1)
      let reply = await player.view.submit(pastTheLimit, for: InputAnimationDocument.targetName)
      try #require(reply == .refused)
      try #require(errors.shown.count == 1, "\(errors.shown)")
      try await player.settle()
    }

    private func playerWithALimitedTarget(
      _ animation: InputAnimationDocument.Animation, readsTargetLate: Bool
    ) async throws -> InputAnimationPlayer {
      let errors = errors
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(
          animation, beside: .stepCounter, limitedRect: .target, readsTargetLate: readsTargetLate),
        executionLimits: RemoteComposeNativeExecutionLimits(
          maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)),
        onError: { errors.shown.append($0) })
      try await player.playFrames(1)
      return player
    }

    @Test(arguments: InputAnimationDocument.Animation.allCases, [false, true])
    func aRefusedWriteAsksForNoFrame(
      animation: InputAnimationDocument.Animation, readsTargetLate: Bool
    ) async throws {
      let player = try await playerWithALimitedTarget(
        animation, readsTargetLate: readsTargetLate)
      try #require(!player.asksForFrames)

      try await refuseATarget(of: player)
      player.clock.advance(by: Self.secondsBeforeTheNextWrite)
      try await player.writeOther(1)

      #expect(!player.asksForFrames)
      let shown = try player.shownValue
      #expect(abs(shown - Double(InputAnimationDocument.start)) <= Self.tolerance, "\(shown)")
    }

    /// The animation goes on as if nobody had written the refused target.
    @Test(arguments: InputAnimationDocument.Animation.allCases, [false, true])
    func aRefusedWriteLeavesTheMotionAsItWas(
      animation: InputAnimationDocument.Animation, readsTargetLate: Bool
    ) async throws {
      var motions: [[Double]] = []
      for isDisturbed in [false, true] {
        let player = try await playerWithALimitedTarget(
          animation, readsTargetLate: readsTargetLate)
        try await player.send(.hostWrite)
        try await player.playFrames(Self.framesBeforeTheRefusal)

        if isDisturbed { try await refuseATarget(of: player) }
        try await player.writeOther(1)

        motions.append(try await player.playFrames(Self.framesAfterTheRefusal))
      }

      try #require(motions[0].first != motions[0].last)
      #expect(motions[1] == motions[0])
    }
  }
#endif
