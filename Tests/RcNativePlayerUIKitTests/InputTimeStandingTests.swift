#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// While the time of a document stands (Reduce Motion, out of sight), an input happens at the
  /// last frame: it moves no clock.
  @MainActor @Suite struct InputTimeStandingTests {
    /// Why the time of a document stands. In the background a player takes no writes.
    enum Standstill: CaseIterable, Sendable {
      case reduceMotion, outsideAWindow
    }

    /// What makes a player open its document again.
    enum Reopening: CaseIterable, Sendable {
      case density, executionLimits
    }

    private static let framesInASecond = 60
    /// Less than a frame: the time between the last frame and the standstill.
    private static let restOfAFrame: TimeInterval = 0.012
    private static let pauseSeconds: TimeInterval = 5
    private static let framesToTheMiddle = 10
    private static let writes = 60
    /// The clock shows thousandths of a second, cut or rounded.
    private static let clockTolerance: TimeInterval = 0.001_1
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67
    /// With this, the limited rect passes `largestCoordinate` once the tween is over 49.
    private static let otherNearTheLimit: Float = 951

    private func playerUnderReduceMotion(
      _ animation: InputAnimationDocument.Animation = .tween
    ) async throws -> InputAnimationPlayer {
      try await InputAnimationPlayer(
        InputAnimationDocument(animation, beside: .clock), reducesMotion: true)
    }

    private func expect(
      _ player: InputAnimationPlayer, shows value: Double,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let shown = try player.shownValue
      #expect(
        abs(shown - value) <= Self.tolerance, "\(shown), not \(value)",
        sourceLocation: sourceLocation)
    }

    /// The clock after each of `count` writes, one in every frame of the display.
    private func clocks(
      of player: InputAnimationPlayer, afterWrites count: Int
    ) async throws -> Set<Double> {
      var clocks: Set<Double> = []
      for write in 1...count {
        player.clock.advance(by: InputAnimationPlayer.frameSeconds)
        try await player.writeOther(Float(write))
        clocks.insert(try player.shownNeighbour)
      }
      return clocks
    }

    // MARK: The time of the last frame

    @Test(arguments: Standstill.allCases)
    func anInputKeepsTheTimeOfTheLastFrame(standstill: Standstill) async throws {
      let player = try await InputAnimationPlayer(InputAnimationDocument(.tween, beside: .clock))
      try await player.playFrames(Self.framesInASecond)
      player.clock.advance(by: Self.restOfAFrame)
      switch standstill {
      case .reduceMotion: try await player.setReducesMotion(true)
      case .outsideAWindow: player.leave(.outsideAWindow)
      }

      player.clock.advance(by: Self.pauseSeconds)
      try await player.writeOther(1)

      let lastFrameSeconds: TimeInterval = 1
      let shown = try player.shownNeighbour
      #expect(abs(shown - lastFrameSeconds) <= Self.clockTolerance, "\(shown)")
    }

    @Test func writesUnderReduceMotionMoveNoClock() async throws {
      let player = try await playerUnderReduceMotion()
      let opened = try player.shownNeighbour
      player.clock.advance(by: Self.pauseSeconds)

      let clocks = try await clocks(of: player, afterWrites: Self.writes)

      #expect(clocks == [opened])
      #expect(!player.asksForFrames)
    }

    // MARK: After a reopen

    @Test(arguments: Reopening.allCases)
    func writesAfterAReopenUnderReduceMotionKeepItsFirstFrame(
      reopening: Reopening
    ) async throws {
      let player = try await playerUnderReduceMotion()
      try await player.renderFrame(at: 30)

      try await reopen(player, by: reopening)
      let reopened = try player.shownNeighbour
      let clocks = try await clocks(of: player, afterWrites: Self.framesToTheMiddle)

      #expect(clocks == [reopened])
    }

    @Test(arguments: Reopening.allCases)
    func anAnimationAfterAReopenStartsAtItsInput(reopening: Reopening) async throws {
      let player = try await InputAnimationPlayer(InputAnimationDocument(.tween))
      try await player.stand(for: Self.pauseSeconds)
      try await reopen(player, by: reopening)
      try await player.stand(for: Self.pauseSeconds)

      try await player.send(.hostWrite)
      try expect(player, shows: Double(InputAnimationDocument.start))
      try await player.playFrames(Self.framesToTheMiddle)

      let elapsed = Double(Self.framesToTheMiddle) * InputAnimationPlayer.frameSeconds
      try expect(player, shows: InputAnimationDocument.value(of: .tween, after: elapsed))
    }

    private func reopen(_ player: InputAnimationPlayer, by reopening: Reopening) async throws {
      switch reopening {
      case .density: player.view.configureHostDensity(2)
      case .executionLimits:
        player.view.configureExecutionLimits(
          try RemoteComposeNativeExecutionLimits(
            maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)))
      }
      try #require(player.view.isOpeningDocument)
      try await player.settle()
    }

    // MARK: The frames of a host

    @Test func aHostsFramesAfterALateWriteUnderReduceMotionPlayTheTween() async throws {
      let player = try await playerUnderReduceMotion()
      try await player.renderFrame(at: 1)
      player.clock.advance(by: Self.pauseSeconds)
      try await player.send(.hostWrite)

      let steps = 10
      let stepSeconds = Double(InputAnimationDocument.tweenSeconds) / Double(steps)
      for step in 1...steps {
        let elapsed = Double(step) * stepSeconds
        player.clock.advance(by: stepSeconds)
        try await player.renderFrame(at: 1 + elapsed)

        try expect(player, shows: InputAnimationDocument.value(of: .tween, after: elapsed))
      }
    }

    /// The refused frame is the last one the document was resolved for.
    @Test func aWriteAfterARefusedFrameHappensAtThatFrame() async throws {
      // Before and after the tween passes the limit, at the middle of its second.
      let tweenSeconds = Double(InputAnimationDocument.tweenSeconds)
      let shownSeconds = tweenSeconds / 5
      let refusedSeconds = 3 * shownSeconds
      var errors: [RemoteComposeNativePlayerError] = []
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .clock, limitedRect: .animatedNumber),
        reducesMotion: true,
        executionLimits: RemoteComposeNativeExecutionLimits(
          maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)),
        onError: { errors.append($0) })
      try await player.writeOther(Self.otherNearTheLimit)
      try await player.send(.hostWrite)
      try await player.renderFrame(at: shownSeconds)
      try #require(errors.isEmpty, "\(errors)")
      try await player.renderFrame(at: refusedSeconds)
      try #require(errors.count == 1, "\(errors)")

      player.clock.advance(by: Self.pauseSeconds)
      try await player.writeOther(0)

      let shown = try player.shownNeighbour
      #expect(abs(shown - refusedSeconds) <= Self.clockTolerance, "\(shown)")
      try expect(player, shows: InputAnimationDocument.value(of: .tween, after: refusedSeconds))
    }

    // MARK: The setting goes off

    @Test(arguments: InputAnimationDocument.Animation.allCases)
    func anAnimationHeldByReduceMotionPlaysOnceItIsOff(
      animation: InputAnimationDocument.Animation
    ) async throws {
      let player = try await playerUnderReduceMotion(animation)
      player.clock.advance(by: Self.pauseSeconds)
      try await player.send(.hostWrite)
      player.clock.advance(by: Self.pauseSeconds)
      try expect(player, shows: Double(InputAnimationDocument.start))

      try await player.setReducesMotion(false)
      try await player.playFrames(Self.framesToTheMiddle)

      let elapsed = Double(Self.framesToTheMiddle) * InputAnimationPlayer.frameSeconds
      try expect(player, shows: InputAnimationDocument.value(of: animation, after: elapsed))
    }
  }
#endif
