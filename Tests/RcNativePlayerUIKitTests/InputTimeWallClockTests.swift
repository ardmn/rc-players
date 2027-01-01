import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Both clocks of an input are of one instant. The document counts from its load to an instant 10 s
/// later, so it shows 10 at every time (`TimeAttribute.java:314`).
@Suite struct InputTimeWallClockTests {
  private static let frameSeconds = InputAnimationDocument.frameSeconds
  private static let secondsPerHour: TimeInterval = 3600
  private static let absenceSeconds: TimeInterval = 5
  /// The player's spring and tween may be this far from the exact motion: 0.002 of the way.
  private static let tolerance = 0.2

  private func engine(
    loadedAt wallClock: NativeSwiftWallClock?
  ) async throws -> NativePlayerEngine {
    let encodedDocument = InputTimeReadoutDocument(.tween).encoded
    return try await NativePlayerEngine.open(
      data: encodedDocument, maximumDocumentBytes: encodedDocument.count, wallClock: wallClock
    ).0
  }

  /// The wall clock `seconds` after the document's load.
  private func wallClock(after seconds: TimeInterval) -> NativeSwiftWallClock {
    NativeSwiftWallClock(
      epochMillis: InputTimeReadoutDocument.loadMillis
        + Int64((seconds * InputTimeReadoutDocument.millisPerSecond).rounded()))
  }

  /// A write that changes no animation. Each needs a number of its own to change the document.
  private func probe(_ number: Int) -> NativePlayerEngine.Input {
    .setNamed(InputTimeReadoutDocument.probeName, value: .float(Float(number)))
  }

  // MARK: A document whose time never stood still

  @Test(arguments: [0.016, 5])
  func anInputReadsBothClocksOfOneInstant(pauseSeconds: TimeInterval) async throws {
    let engine = try await engine(loadedAt: wallClock(after: 0))

    let update = try await engine.apply(
      probe(1), at: pauseSeconds, wallClock: wallClock(after: pauseSeconds))

    let shown = try #require(update.frame).snapshot
    #expect(shown.shown(.clock) == Double(Float(pauseSeconds)))
    #expect(shown.shown(.secondsFromLoad) == InputTimeReadoutDocument.secondsToInstant)
  }

  @Test func aScrollLayoutKeepsTheWallClockOfTheLastFrame() async throws {
    let engine = try await engine(loadedAt: wallClock(after: 0))
    let layout = NativeScrollLayoutHandOff(measurements: [:], isShown: false)

    let update = try await engine.apply(.scrollLayout(layout), at: nil)

    let shown = try #require(update.frame).snapshot.shown(.secondsFromLoad)
    #expect(shown == InputTimeReadoutDocument.secondsToInstant)
  }

  @Test func withoutAWallClockTheSecondsFromLoadStayUnset() async throws {
    let engine = try await engine(loadedAt: nil)

    let update = try await engine.apply(probe(1), at: Self.absenceSeconds)

    let shown = try #require(update.frame).snapshot.shown(.secondsFromLoad)
    #expect(shown == 0)
  }

  // MARK: The two clocks part

  /// The document's time does not count an absence, the wall clock does.
  @Test func anAbsenceKeepsTheSecondsFromTheLoad() async throws {
    let engine = try await engine(loadedAt: wallClock(after: 0))

    let input = try await engine.apply(
      probe(1), at: 0, wallClock: wallClock(after: Self.absenceSeconds))
    let frame = try await engine.frame(
      at: Self.frameSeconds, wallClock: wallClock(after: Self.absenceSeconds + Self.frameSeconds))

    let shownByInput = try #require(input.frame).snapshot.shown(.secondsFromLoad)
    let shownByFrame = frame.snapshot.shown(.secondsFromLoad)
    withKnownIssue("the load is computed from a time that stood still") {
      #expect(shownByInput == InputTimeReadoutDocument.secondsToInstant)
    }
    withKnownIssue("the load is computed from a time that stood still") {
      #expect(shownByFrame == InputTimeReadoutDocument.secondsToInstant)
    }
  }

  @Test func aWallClockSetBackKeepsTheSecondsFromTheLoad() async throws {
    let inputSeconds: TimeInterval = 1
    let engine = try await engine(loadedAt: wallClock(after: 0))

    let update = try await engine.apply(
      probe(1), at: inputSeconds, wallClock: wallClock(after: inputSeconds - Self.secondsPerHour))

    let shown = try #require(update.frame).snapshot.shown(.secondsFromLoad)
    withKnownIssue("the load moves with the wall clock") {
      #expect(shown == InputTimeReadoutDocument.secondsToInstant)
    }
  }

  /// Half a second into the tween of 1 s from 0 to 100 the wall clock goes back by an hour.
  @Test func aWallClockSetBackMovesNoAnimation() async throws {
    let setBackAfter = Double(InputAnimationDocument.tweenSeconds) / 2
    let shownAfter = setBackAfter + setBackAfter / 2
    let engine = try await engine(loadedAt: wallClock(after: 0))
    let writeTarget = NativePlayerEngine.Input.setNamed(
      InputTimeReadoutDocument.targetName, value: .float(InputAnimationDocument.target))
    _ = try await engine.apply(writeTarget, at: 0, wallClock: wallClock(after: 0))
    let setBackClock = wallClock(after: setBackAfter - Self.secondsPerHour)
    _ = try await engine.frame(at: setBackAfter, wallClock: setBackClock)

    let update = try await engine.apply(
      probe(1), at: shownAfter, wallClock: wallClock(after: shownAfter - Self.secondsPerHour))

    let shown = try #require(update.frame).snapshot
    let animated = try #require(shown.shown(.animated))
    let expected = InputAnimationDocument.value(of: .tween, after: shownAfter)
    #expect(abs(animated - expected) <= Self.tolerance, "\(animated), not \(expected)")
    #expect(shown.shown(.clock) == shownAfter)
  }
}

#if canImport(UIKit)
  // MARK: In the view of an app, with a clock of its own

  extension InputTimeWallClockTests {
    @MainActor private func playerShowingSecondsFromLoad() async throws -> InputAnimationPlayer {
      try await InputAnimationPlayer(
        InputAnimationDocument(.tween, beside: .secondsFromLoad),
        clock: InputAnimationClock(firstWallMillis: InputTimeReadoutDocument.loadMillis))
    }

    @MainActor @Test func aWriteToAPlayingPlayerReadsTheWallClockOfItsInstant() async throws {
      let player = try await playerShowingSecondsFromLoad()

      player.clock.advance(by: Self.absenceSeconds)
      try await player.writeOther(1)

      #expect(try player.shownNeighbour == InputTimeReadoutDocument.secondsToInstant)
    }

    @MainActor @Test func aWriteOutOfAWindowKeepsTheWallClockOfTheLastFrame() async throws {
      let player = try await playerShowingSecondsFromLoad()

      player.leave(.outsideAWindow)
      player.clock.advance(by: Self.absenceSeconds)
      try await player.writeOther(1)

      #expect(try player.shownNeighbour == InputTimeReadoutDocument.secondsToInstant)
    }
  }
#endif
