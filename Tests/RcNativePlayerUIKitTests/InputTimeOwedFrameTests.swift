#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// An input that comes after the end of an animation, before the frame that shows the end, does
  /// not take that frame away: the work of a frame (`RunActionOperation.java:80`) still runs in it.
  @MainActor @Suite struct InputTimeOwedFrameTests {
    /// 59 of 60 frames: the tween of 1 s shows its number at 0.983 s.
    private static let framesBeforeTheEnd = 59
    /// The input comes 1.001 s after the start of the tween.
    private static let secondsPastTheEnd: TimeInterval = 0.001
    private static let absenceSeconds: TimeInterval = 5
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67
    /// With this, the limited rect passes `largestCoordinate` once the tween is over 49.
    private static let otherNearTheLimit: Float = 951
    /// At 60 frames a second the tween shows 48.3 on frame 29 and 50 on frame 30.
    private static let framesToTheRefusal = 30

    /// A player whose tween ended a moment ago, with the frame that shows it still to come.
    private func playerPastTheEnd() async throws -> InputAnimationPlayer {
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .stepCounter))
      try await player.send(.hostWrite)
      try await player.playFrames(Self.framesBeforeTheEnd)
      try #require(player.asksForFrames)
      player.clock.advance(by: InputAnimationPlayer.frameSeconds + Self.secondsPastTheEnd)
      return player
    }

    /// The steps so far. A write shows them, as the text of a frame may be older than its action.
    private func steps(
      of player: InputAnimationPlayer, writing number: Float
    ) async throws -> Double {
      try await player.writeOther(number)
      return try player.shownNeighbour
    }

    /// Plays what is asked for and expects one frame: the target, one step, and no frame after it.
    private func expectOneLastFrame(
      of player: InputAnimationPlayer, after stepsBefore: Double,
      sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
      #expect(player.asksForFrames, "no frame is asked for", sourceLocation: sourceLocation)

      let shown = try #require(try await player.playFrames(1).last)

      let distance = abs(shown - Double(InputAnimationDocument.target))
      #expect(distance <= Self.tolerance, "\(shown)", sourceLocation: sourceLocation)
      #expect(!player.asksForFrames, "a frame too many", sourceLocation: sourceLocation)
      let stepsAfter = try await steps(of: player, writing: 9)
      #expect(stepsAfter == stepsBefore + 1, sourceLocation: sourceLocation)
    }

    // MARK: In sight

    @Test func aWritePastTheEndLeavesTheLastFrame() async throws {
      let player = try await playerPastTheEnd()

      let stepsBefore = try await steps(of: player, writing: 1)

      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    @Test func writesQueuedPastTheEndLeaveOneLastFrame() async throws {
      let player = try await playerPastTheEnd()

      try player.queueOthers([1, 2, 3])
      try await player.settle()

      let stepsBefore = try player.shownNeighbour
      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    /// The input that sets the target is passed over for the write queued behind it, which comes
    /// past the end of the tween that the first one started.
    @Test(arguments: AnimationInput.allCases)
    func aPassedOverInputLeavesTheLastFrame(input: AnimationInput) async throws {
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .stepCounter))
      try await player.playFrames(1)
      try #require(!player.asksForFrames)
      let secondsBetween = Double(InputAnimationDocument.tweenSeconds) + Self.secondsPastTheEnd
      var appliedInputs = 0
      player.view.onInputApplied = { [clock = player.clock] _ in
        appliedInputs += 1
        if appliedInputs == 1 { clock.advance(by: secondsBetween) }
      }

      try player.queue(input)
      try player.queueOthers([1])
      try await player.settle()

      let stepsBefore = try player.shownNeighbour
      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    @Test func aRefusedWriteAsksForNoFrame() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.spring, beside: .stepCounter, limitedRect: .target),
        executionLimits: RemoteComposeNativeExecutionLimits(
          maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)),
        onError: { errors.append($0) })
      try await player.playFrames(1)
      try #require(!player.asksForFrames)

      let pastTheLimit = RemoteComposeNativeNamedValue.float(
        InputAnimationDocument.largestCoordinate + 1)
      let reply = await player.view.submit(pastTheLimit, for: InputAnimationDocument.targetName)
      try #require(reply != .accepted)
      try #require(errors.count == 1, "\(errors)")
      try await player.settle()
      try await player.writeOther(1)

      #expect(!player.asksForFrames)
    }

    /// The tap starts the tween and is passed over for the write, which breaks a limit.
    @Test func aPlayerThatShowsAnErrorAsksForNoFrame() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, limitedRect: .animatedNumber),
        executionLimits: RemoteComposeNativeExecutionLimits(
          maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)),
        onError: { errors.append($0) })
      try #require(!player.asksForFrames)
      try player.queue(.tap)
      try player.queueOthers([InputAnimationDocument.largestCoordinate + 1])
      try await player.settle()
      try #require(errors.count == 1, "\(errors)")

      player.leave(.outsideAWindow)
      try await player.comeBack(from: .outsideAWindow)
      #expect(!player.asksForFrames)

      try await player.writeOther(1)
      #expect(player.asksForFrames)
    }

    /// The first document is in motion, and the view comes back to its window while the second one
    /// opens.
    @Test func aDocumentThatOpensAsksForNoFrameOfTheOneBefore() async throws {
      let player = try await InputAnimationPlayer(InputAnimationDocument(.tween, beside: .clock))
      try #require(player.asksForFrames)

      player.view.load(InputAnimationDocument(.tween).encoded)
      try #require(player.view.isOpeningDocument)
      player.leave(.outsideAWindow)
      try await player.comeBack(from: .outsideAWindow, waiting: false)

      #expect(player.view.isOpeningDocument)
      #expect(!player.asksForFrames)
      try await player.settle()
      #expect(!player.asksForFrames)
    }

    /// The second document fails at its opening on the haptic of its frame, and a write repairs it.
    @Test func aNewDocumentOwesNoFrameOfTheOneBefore() async throws {
      let failing = NativeTestDocuments.labelWithAFrameHaptic()
      let (_, frame) = try await NativePlayerEngine.open(
        data: failing, maximumDocumentBytes: failing.count)
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .init())
      // The document fits exactly; its haptic does not.
      let limits = try RemoteComposeNativeExecutionLimits(
        maximumFrameWork: model.executionBudget.work)
      var errors: [RemoteComposeNativePlayerError] = []
      var haptics = 0
      let player = try await InputAnimationPlayer(
        data: InputTimeReadoutDocument(.tween).encoded, executionLimits: limits,
        onError: { errors.append($0) })
      player.view.hapticHandler = { _ in haptics += 1 }
      try #require(player.asksForFrames)
      try #require(errors.isEmpty, "\(errors)")
      player.view.load(failing)
      try await player.settle()
      try #require(errors.count == 1, "\(errors)")

      // Shorter than the label's first text, so that the frame and its haptic fit.
      let repair = await player.view.submit(.text("I"), for: NativeTestDocuments.labelName)
      try #require(repair == .accepted)
      try await player.settle()

      #expect(!player.asksForFrames)
      player.clock.advance(by: InputAnimationPlayer.frameSeconds)
      try await player.refreshTheDisplay()
      #expect(haptics == 0)
    }

    @Test func aWriteToAStillDocumentAsksForNoFrame() async throws {
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .stepCounter))
      try await player.playFrames(1)
      try #require(!player.asksForFrames)

      try await player.writeOther(1)

      #expect(!player.asksForFrames)
    }

    /// Reduce Motion holds the frames of a motion back, the last one too.
    @Test func reduceMotionAfterTheWriteAsksForNoFrame() async throws {
      let player = try await playerPastTheEnd()
      try await player.writeOther(1)
      try #require(player.asksForFrames)

      try await player.setReducesMotion(true)

      #expect(!player.asksForFrames)
    }

    // MARK: Out of sight

    @Test(arguments: PlayerAbsence.allCases)
    func theLastFrameComesAfterAnAbsence(absence: PlayerAbsence) async throws {
      let player = try await playerPastTheEnd()
      let stepsBefore = try await steps(of: player, writing: 1)

      player.leave(absence)
      #expect(!player.asksForFrames)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: absence)

      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    /// The write is queued, and the player leaves its window before it is applied. In the background
    /// the document would open again instead.
    @Test func theLastFrameComesWhenThePlayerLeavesDuringTheWrite() async throws {
      let player = try await playerPastTheEnd()

      try player.queueOthers([1])
      player.leave(.outsideAWindow)
      try await player.settle()
      let stepsBefore = try player.shownNeighbour
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: .outsideAWindow)

      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    @Test func theLastFrameComesAfterASecondWriteOutOfSight() async throws {
      let player = try await playerPastTheEnd()
      try await player.writeOther(1)

      player.leave(.outsideAWindow)
      player.clock.advance(by: Self.absenceSeconds)
      let stepsBefore = try await steps(of: player, writing: 2)
      #expect(!player.asksForFrames)
      try await player.comeBack(from: .outsideAWindow)

      try await expectOneLastFrame(of: player, after: stepsBefore)
    }

    // MARK: After a frame that failed

    @Test func theLastFrameComesAfterAWriteThatRepairsAFailedFrame() async throws {
      var errors: [RemoteComposeNativePlayerError] = []
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .stepCounter, limitedRect: .animatedNumber),
        executionLimits: RemoteComposeNativeExecutionLimits(
          maximumCoordinateMagnitude: Double(InputAnimationDocument.largestCoordinate)),
        onError: { errors.append($0) })
      try await player.writeOther(Self.otherNearTheLimit)
      try await player.send(.hostWrite)
      try await player.playFrames(Self.framesToTheRefusal - 1)
      try #require(errors.isEmpty, "\(errors)")
      try await player.playFrames(1)
      try #require(errors.count == 1, "\(errors)")

      let playedSeconds = Double(Self.framesToTheRefusal) * InputAnimationPlayer.frameSeconds
      player.clock.advance(
        by: Double(InputAnimationDocument.tweenSeconds) - playedSeconds + Self.secondsPastTheEnd)
      let stepsBefore = try await steps(of: player, writing: 0)

      try await expectOneLastFrame(of: player, after: stepsBefore)
      #expect(errors.count == 1, "\(errors)")
    }
  }
#endif
