#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// What happens to an animation that an input started when something comes in its way: a second
  /// input, or the player going out of sight.
  @MainActor @Suite struct InputAnimationInterruptionTests {
    typealias Animation = InputAnimationDocument.Animation

    /// Longer than either animation: the tween takes 1 s, the spring stops after about 1.2 s.
    private static let framesPastTheEnd = 120
    private static let framesToTheMiddle = 10
    private static let absenceSeconds: TimeInterval = 5
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67
    /// The clock shows thousandths of a second, cut or rounded.
    private static let clockTolerance: TimeInterval = 0.001_1
    /// The most either animation moves in one frame: a critically damped spring's top speed is
    /// distance * sqrt(stiffness) / e, and the tween is slower.
    private static let largestStep =
      Double(InputAnimationDocument.target)
      * Double(InputAnimationDocument.springStiffness).squareRoot() / M_E
      * InputAnimationPlayer.frameSeconds

    private func playerInTheMiddle(
      of animation: Animation, beside neighbour: InputAnimationDocument.Neighbour = .none
    ) async throws -> InputAnimationPlayer {
      let player = try await InputAnimationPlayer(
        InputAnimationDocument(animation, beside: neighbour))
      try await player.send(.hostWrite)
      try await player.playFrames(Self.framesToTheMiddle)
      let inside = Self.largestStep...Double(InputAnimationDocument.target) - Self.largestStep
      let middle = try player.shownValue
      try #require(inside.contains(middle), "the animation is not under way: \(middle)")
      return player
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

    // MARK: A second input

    /// How far the shown value jumps when the target goes back to the start halfway.
    private func jumpAtASecondInput(during animation: Animation) async throws -> Double {
      let player = try await playerInTheMiddle(of: animation)
      let before = try player.shownValue
      try await player.writeTarget(InputAnimationDocument.start)
      return abs(try player.shownValue - before)
    }

    @Test func aSecondInputMovesTheSpringFromTheShownValue() async throws {
      let jump = try await jumpAtASecondInput(during: .spring)

      #expect(jump <= Self.largestStep + Self.tolerance, "jumped by \(jump)")
    }

    /// AndroidX starts from the previous target (`FloatExpression.java:141`); the Kotlin player
    /// starts from the shown value (`aTweenRetargetsFromItsCurrentValue`).
    @Test func aSecondInputMovesTheTweenFromTheShownValue() async throws {
      let jump = try await jumpAtASecondInput(during: .tween)

      withKnownIssue("a tween retargeted mid-flight starts again from its previous target") {
        #expect(jump <= Self.largestStep + Self.tolerance, "jumped by \(jump)")
      }
    }

    @Test(arguments: Animation.allCases)
    func aSecondInputEndsAtItsOwnTarget(animation: Animation) async throws {
      let player = try await playerInTheMiddle(of: animation)

      try await player.writeTarget(InputAnimationDocument.start)
      try await player.playFrames(Self.framesPastTheEnd)

      try expect(player, shows: Double(InputAnimationDocument.start))
      #expect(!player.asksForFrames)
    }

    // MARK: Out of sight

    @Test(arguments: PlayerAbsence.allCases)
    func aPlayerOutOfSightAsksForNoFrames(absence: PlayerAbsence) async throws {
      let player = try await playerInTheMiddle(of: .tween)
      try #require(player.asksForFrames)

      player.leave(absence)

      #expect(!player.asksForFrames)
    }

    @Test(arguments: Animation.allCases, PlayerAbsence.allCases)
    func anAnimationGoesOnFromWhereThePlayerLeft(
      animation: Animation, absence: PlayerAbsence
    ) async throws {
      let player = try await playerInTheMiddle(of: animation)

      player.leave(absence)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: absence)
      try await player.playFrames(1)

      let elapsed = Double(Self.framesToTheMiddle + 1) * InputAnimationPlayer.frameSeconds
      try expect(player, shows: InputAnimationDocument.value(of: animation, after: elapsed))
    }

    @Test(arguments: PlayerAbsence.allCases)
    func theDocumentsClockCountsNothingOfAnAbsence(absence: PlayerAbsence) async throws {
      let player = try await playerInTheMiddle(of: .tween, beside: .clock)

      player.leave(absence)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: absence)
      try await player.playFrames(1)

      let shownSeconds = Double(Self.framesToTheMiddle + 1) * InputAnimationPlayer.frameSeconds
      #expect(abs(try player.shownNeighbour - shownSeconds) <= Self.clockTolerance)
    }

    /// An input during the absence does not start the clock of the document again.
    @Test func theDocumentsClockCountsNothingOfAnAbsenceWithAnInput() async throws {
      let player = try await playerInTheMiddle(of: .tween, beside: .clock)

      player.leave(.outsideAWindow)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.writeTarget(InputAnimationDocument.start)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: .outsideAWindow)
      try await player.playFrames(1)

      let shownSeconds = Double(Self.framesToTheMiddle + 1) * InputAnimationPlayer.frameSeconds
      #expect(abs(try player.shownNeighbour - shownSeconds) <= Self.clockTolerance)
    }

    @Test(arguments: Animation.allCases, PlayerAbsence.allCases)
    func aPlayerThatIsBackShowsTheTarget(
      animation: Animation, absence: PlayerAbsence
    ) async throws {
      let player = try await playerInTheMiddle(of: animation)

      player.leave(absence)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: absence)
      try await player.playFrames(Self.framesPastTheEnd)

      try expect(player, shows: Double(InputAnimationDocument.target))
      #expect(!player.asksForFrames)
    }

    @Test(arguments: Animation.allCases)
    func anInputOutsideAWindowPlaysOnceThePlayerIsBack(animation: Animation) async throws {
      let player = try await InputAnimationPlayer(InputAnimationDocument(animation))
      player.leave(.outsideAWindow)
      player.clock.advance(by: Self.absenceSeconds)

      try await player.send(.hostWrite)
      #expect(!player.asksForFrames)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.comeBack(from: .outsideAWindow)
      try await player.playFrames(Self.framesToTheMiddle)

      let elapsed = Double(Self.framesToTheMiddle) * InputAnimationPlayer.frameSeconds
      try expect(player, shows: InputAnimationDocument.value(of: animation, after: elapsed))
      try await player.playFrames(Self.framesPastTheEnd)
      try expect(player, shows: Double(InputAnimationDocument.target))
    }
  }
#endif
