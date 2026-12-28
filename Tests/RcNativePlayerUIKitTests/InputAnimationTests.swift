#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// An animation that an input starts begins at the input and plays to its end, also with Reduce
  /// Motion on, as in SwiftUI. Values: `InputAnimationDocument.value(of:after:from:to:)`.
  @MainActor @Suite struct InputAnimationTests {
    typealias Animation = InputAnimationDocument.Animation
    typealias Neighbour = InputAnimationDocument.Neighbour

    /// What a player shows and how long it stood still before the input.
    struct Cell: CustomTestStringConvertible, Sendable {
      let animation: Animation
      var input = AnimationInput.tap
      var stillSeconds = longPauseSeconds
      var reducesMotion: Bool
      var neighbour = Neighbour.none

      var testDescription: String {
        "\(animation), \(input) after \(stillSeconds) s, Reduce Motion \(reducesMotion), "
          + "beside \(neighbour)"
      }
    }

    nonisolated private static let bothSettings = [false, true]
    /// Shorter than either animation, so that a pause counted into it skips only a part.
    nonisolated private static let shortPauseSeconds: TimeInterval = 0.3
    /// Longer than either animation, so that a pause counted into it skips it all.
    nonisolated private static let longPauseSeconds: TimeInterval = 5

    nonisolated static let inputCells: [Cell] = Animation.allCases.flatMap { animation in
      AnimationInput.allCases.flatMap { input in
        [0, shortPauseSeconds, longPauseSeconds].flatMap { stillSeconds in
          bothSettings.map { reducesMotion in
            Cell(
              animation: animation, input: input, stillSeconds: stillSeconds,
              reducesMotion: reducesMotion)
          }
        }
      }
    }

    nonisolated static let cellsBesideAClock: [Cell] = Animation.allCases.flatMap { animation in
      bothSettings.map { Cell(animation: animation, reducesMotion: $0, neighbour: .clock) }
    }

    nonisolated static let animationsInBothSettings: [Cell] = Animation.allCases.flatMap {
      animation in bothSettings.map { Cell(animation: animation, reducesMotion: $0) }
    }

    /// Longer than either animation: the tween takes 1 s, the spring stops after about 1.2 s.
    private static let framesPastTheEnd = 120
    private static let framesToTheMiddle = 10
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67

    private func player(_ cell: Cell) async throws -> InputAnimationPlayer {
      let document = InputAnimationDocument(cell.animation, beside: cell.neighbour)
      return try await InputAnimationPlayer(document, reducesMotion: cell.reducesMotion)
    }

    private func requireTheTarget(
      shownBy player: InputAnimationPlayer, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let shown = try player.shownValue
      let distance = abs(shown - Double(InputAnimationDocument.target))
      try #require(distance <= Self.tolerance, "\(shown)", sourceLocation: sourceLocation)
    }

    // MARK: The animation runs from the input

    @Test(arguments: inputCells + cellsBesideAClock)
    func theAnimationRunsFromTheMomentOfTheInput(cell: Cell) async throws {
      let player = try await player(cell)
      try await player.stand(for: cell.stillSeconds)

      try await player.send(cell.input)
      let values = [try player.shownValue] + (try await player.playFrames(Self.framesToTheMiddle))

      for (frame, value) in values.enumerated() {
        let elapsed = Double(frame) * InputAnimationPlayer.frameSeconds
        // The input may count from the frame before it or from its own.
        let previous = max(elapsed - InputAnimationPlayer.frameSeconds, 0)
        let next = max(elapsed, InputAnimationPlayer.frameSeconds)
        let lowest = InputAnimationDocument.value(of: cell.animation, after: previous)
        let highest = InputAnimationDocument.value(of: cell.animation, after: next)
        try #require(
          (lowest - Self.tolerance...highest + Self.tolerance).contains(value),
          "frame \(frame) after the input shows \(value), not \(lowest)...\(highest)")
      }
    }

    @Test(arguments: inputCells + cellsBesideAClock)
    func theAnimationEndsAtItsTarget(cell: Cell) async throws {
      let player = try await player(cell)
      try await player.stand(for: cell.stillSeconds)

      try await player.send(cell.input)
      try await player.playFrames(Self.framesPastTheEnd)

      try requireTheTarget(shownBy: player)
    }

    // MARK: Frames are asked for only while something moves

    @Test(arguments: bothSettings)
    func aStillDocumentAsksForNoFrames(reducesMotion: Bool) async throws {
      let player = try await player(Cell(animation: .tween, reducesMotion: reducesMotion))

      try await player.playFrames(1)

      #expect(!player.display.isRunning)
    }

    @Test(arguments: animationsInBothSettings)
    func anAnimationAsksForFrames(cell: Cell) async throws {
      let player = try await player(cell)

      try await player.send(cell.input)
      try await player.playFrames(Self.framesToTheMiddle)

      #expect(player.display.isRunning)
    }

    @Test(arguments: animationsInBothSettings)
    func framesStopAfterTheAnimation(cell: Cell) async throws {
      let player = try await player(cell)

      try await player.send(cell.input)
      try await player.playFrames(Self.framesPastTheEnd)

      try requireTheTarget(shownBy: player)
      #expect(!player.display.isRunning)
    }

    // MARK: Endless motion

    @Test func aClockRunsWithReduceMotionOff() async throws {
      let player = try await player(
        Cell(animation: .tween, reducesMotion: false, neighbour: .clock))
      let before = try #require(try player.shownClock)

      try await player.playFrames(Self.framesToTheMiddle)

      #expect(try player.shownClock != before)
    }

    @Test func aClockStandsStillWithReduceMotionOn() async throws {
      let player = try await player(Cell(animation: .tween, reducesMotion: true, neighbour: .clock))
      let before = try #require(try player.shownClock)

      try await player.playFrames(Self.framesToTheMiddle)

      #expect(try player.shownClock == before)
      #expect(!player.display.isRunning)
    }

    @Test(arguments: Animation.allCases)
    func aClockStandsStillAgainAfterTheAnimation(animation: Animation) async throws {
      let player = try await player(
        Cell(animation: animation, reducesMotion: true, neighbour: .clock))
      try await player.send(.tap)
      try await player.playFrames(Self.framesPastTheEnd)
      try requireTheTarget(shownBy: player)
      let afterTheAnimation = try #require(try player.shownClock)

      try await player.playFrames(Self.framesToTheMiddle)

      #expect(try player.shownClock == afterTheAnimation)
      #expect(!player.display.isRunning)
    }
  }
#endif
