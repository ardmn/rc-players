#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// An animation that an input starts begins at the input and plays to its end.
  /// Expected values: `InputAnimationDocument.value(of:after:from:to:)`.
  @MainActor @Suite struct InputAnimationTests {
    typealias Animation = InputAnimationDocument.Animation
    typealias Neighbour = InputAnimationDocument.Neighbour

    /// What a player shows and how long it stood still before the input.
    struct Cell: CustomTestStringConvertible, Sendable {
      let animation: Animation
      var input = AnimationInput.tap
      var stillSeconds = longPauseSeconds
      var neighbour = Neighbour.none

      var testDescription: String {
        "\(animation), \(input) after \(stillSeconds) s, beside \(neighbour)"
      }
    }

    /// Shorter than either animation, so that a pause counted into it skips only a part.
    nonisolated private static let shortPauseSeconds: TimeInterval = 0.3
    /// Longer than either animation, so that a pause counted into it skips it all.
    nonisolated private static let longPauseSeconds: TimeInterval = 5

    nonisolated static let inputCells: [Cell] = Animation.allCases.flatMap { animation in
      AnimationInput.allCases.flatMap { input in
        [0, shortPauseSeconds, longPauseSeconds].map {
          Cell(animation: animation, input: input, stillSeconds: $0)
        }
      }
    }

    nonisolated static let cellsBesideAClock: [Cell] = Animation.allCases.map {
      Cell(animation: $0, neighbour: .clock)
    }

    /// Longer than either animation: the tween takes 1 s, the spring stops after about 1.2 s.
    private static let framesPastTheEnd = 120
    private static let framesToTheMiddle = 10
    /// Two thirds of a point, for layout that rounds each edge to a pixel of a 3x screen.
    private static let tolerance = 0.67

    private func player(_ cell: Cell) async throws -> InputAnimationPlayer {
      try await InputAnimationPlayer(
        InputAnimationDocument(cell.animation, beside: cell.neighbour))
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
        let expected = InputAnimationDocument.value(of: cell.animation, after: elapsed)
        try #require(
          abs(value - expected) <= Self.tolerance,
          "frame \(frame) after the input shows \(value), not \(expected)")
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

    @Test func aStillDocumentAsksForNoFrames() async throws {
      let player = try await player(Cell(animation: .tween))

      try await player.playFrames(1)

      #expect(!player.asksForFrames)
    }

    @Test(arguments: Animation.allCases)
    func anAnimationAsksForFrames(animation: Animation) async throws {
      let player = try await player(Cell(animation: animation))

      try await player.send(.tap)
      try await player.playFrames(Self.framesToTheMiddle)

      #expect(player.asksForFrames)
    }

    @Test(arguments: Animation.allCases)
    func framesStopAfterTheAnimation(animation: Animation) async throws {
      let player = try await player(Cell(animation: animation))

      try await player.send(.tap)
      try await player.playFrames(Self.framesPastTheEnd)

      try requireTheTarget(shownBy: player)
      #expect(!player.asksForFrames)
    }

    @Test func aClockRuns() async throws {
      let player = try await player(Cell(animation: .tween, neighbour: .clock))
      let before = try player.shownNeighbour

      try await player.playFrames(Self.framesToTheMiddle)

      #expect(try player.shownNeighbour > before)
    }
  }
#endif
