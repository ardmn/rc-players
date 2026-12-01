import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Plays AndroidX oracles under document clocks that freeze, go back or jump, and host clocks that
/// are not a number or the largest one.
@MainActor @Suite struct NativeSizeAnimationClockParityTests {
  private typealias OracleName = SizeAnimationOracleName

  @Test func aFrozenDocumentClockHoldsAWidthChangeAtItsOrigin() throws {
    try expectSizeAnimationMatchesOracle(OracleName.frozenWidthChange)
  }

  @Test func aFrozenDocumentClockHoldsAHeightChangeAtItsOrigin() throws {
    try expectSizeAnimationMatchesOracle(OracleName.frozenHeightChange)
  }

  @Test func aFrozenDocumentClockHoldsAMovedSiblingAtItsOrigin() throws {
    try expectSizeAnimationMatchesOracle(OracleName.frozenRowShift)
  }

  @Test func aFrozenDocumentClockHoldsARetargetedChangeAtItsOrigin() throws {
    try expectSizeAnimationMatchesOracle(OracleName.frozenRetarget)
  }

  @Test func aFrozenDocumentClockHoldsADisabledChangeAtItsOrigin() throws {
    try expectSizeAnimationMatchesOracle(OracleName.frozenDisabledSpec)
  }

  @Test func theClockGoingBackMidAnimationSnapsToTheOriginAndReplays() throws {
    try expectSizeAnimationMatchesOracle(OracleName.clockBackMidAnimation)
  }

  @Test func aChangeAfterTheClockWentBackAnimatesOnTheNewClock() throws {
    try expectSizeAnimationMatchesOracle(OracleName.clockBackAfterTheEnd)
  }

  @Test func theClockJumpingPastTheEndMidAnimationLandsInOneFrame() throws {
    try expectSizeAnimationMatchesOracle(OracleName.clockJumpMidAnimation)
  }

  @Test func theClockJumpingWhileIdleChangesNothing() throws {
    try expectSizeAnimationMatchesOracle(OracleName.clockJumpWhileIdle)
  }

  @Test func aHostClockThatIsNotANumberHoldsEveryChangeLikeAFrozenClock() throws {
    let frozen = try NativeSizeAnimationOracle.load(OracleName.frozenWidthChange)
    let widthChange = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

    let laidOut = try playSizeAnimationOracle(
      widthChange, hostSteps: Self.hostClock { _, _ in .nan })

    #expect(sizeAnimationMismatches(expected: frozen.expectedBounds, actual: laidOut) == [])
  }

  /// The move starts on the first frame with a numeric time, so it runs that many frames late.
  @Test func aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne() throws {
    let oracle = try NativeSizeAnimationOracle.load(OracleName.rowShift)
    let framesLate = Self.numericClockFrame - Self.rowShiftMoveStartFrame

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: Self.hostClock { frame, clockSeconds in
        frame < Self.numericClockFrame ? .nan : clockSeconds
      })

    let expected = Self.delayed(oracle.expectedBounds, byFrames: framesLate)
    #expect(sizeAnimationMismatches(expected: expected, actual: laidOut) == [])
  }

  @Test func theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() throws {
    let frozenClock = try NativeSizeAnimationOracle.load(OracleName.frozenWidthChange)

    let laidOut = try playSizeAnimationOracle(
      frozenClock, hostSteps: Self.hostClock { _, _ in Self.largestHostClockSeconds })

    #expect(sizeAnimationMismatches(expected: frozenClock.expectedBounds, actual: laidOut) == [])
  }

  @Test func theLargestHostClockMidAnimationLandsInOneFrame() throws {
    let oracle = try NativeSizeAnimationOracle.load(OracleName.clockJumpMidAnimation)

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: Self.hostClock { frame, clockSeconds in
        frame < Self.clockJumpFrame ? clockSeconds : Self.largestHostClockSeconds
      })

    #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [])
  }

  /// Host steps whose clock reads `clockSeconds(frame, oracleClockSeconds)`.
  private static func hostClock(
    _ clockSeconds: @escaping (_ frame: Int, _ oracleClockSeconds: TimeInterval) -> TimeInterval
  ) -> NativeSizeAnimationHostSteps {
    NativeSizeAnimationHostSteps(hostClock: clockSeconds)
  }

  /// `frames` shown `frameCount` frames late: the first frame holds until the rest catch up.
  private static func delayed(_ frames: [ComponentBounds], byFrames frameCount: Int)
    -> [ComponentBounds]
  {
    frames.indices.map { frame in frames[max(frame - frameCount, frames.startIndex)] }
  }

  /// One frame's bounds by component id, as an oracle row holds them.
  private typealias ComponentBounds = [Int: CGRect]

  /// The frame `row-shift-step100`'s move starts on: the harness hands its write over on frame 3.
  private static let rowShiftMoveStartFrame = 3
  /// Mid-way through `row-shift-step100`'s move: the first frame the host clock is a number.
  private static let numericClockFrame = 5
  /// The frame `clock-jump-mid-clock`'s clock jumps past the end of its move.
  private static let clockJumpFrame = 5
  /// The largest time a host clock can read, as the reference test's: `Float.greatestFiniteMagnitude`.
  private static let largestHostClockSeconds = TimeInterval(Float.greatestFiniteMagnitude)
}
