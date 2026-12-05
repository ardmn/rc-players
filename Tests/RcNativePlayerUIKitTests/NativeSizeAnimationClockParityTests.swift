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
    // The frame `row-shift-step100`'s move starts on: the harness hands its write over on frame 3.
    let rowShiftMoveStartFrame = 3
    // Mid-way through `row-shift-step100`'s move: the first frame the host clock is a number.
    let numericClockFrame = 5
    let oracle = try NativeSizeAnimationOracle.load(OracleName.rowShift)
    let framesLate = numericClockFrame - rowShiftMoveStartFrame
    // The oracle's frames shown `framesLate` frames late: the first holds until the rest catch up.
    let expected = oracle.expectedBounds.indices.map { frame in
      oracle.expectedBounds[max(frame - framesLate, oracle.expectedBounds.startIndex)]
    }

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: Self.hostClock { frame, clockSeconds in
        frame < numericClockFrame ? .nan : clockSeconds
      })

    #expect(sizeAnimationMismatches(expected: expected, actual: laidOut) == [])
  }

  @Test func theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() throws {
    let frozenClock = try NativeSizeAnimationOracle.load(OracleName.frozenWidthChange)

    let laidOut = try playSizeAnimationOracle(
      frozenClock, hostSteps: Self.hostClock { _, _ in Self.largestHostClockSeconds })

    #expect(sizeAnimationMismatches(expected: frozenClock.expectedBounds, actual: laidOut) == [])
  }

  @Test func theLargestHostClockMidAnimationLandsInOneFrame() throws {
    // The frame `clock-jump-mid-clock`'s clock jumps past the end of its move.
    let clockJumpFrame = 5
    let oracle = try NativeSizeAnimationOracle.load(OracleName.clockJumpMidAnimation)

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: Self.hostClock { frame, clockSeconds in
        frame < clockJumpFrame ? clockSeconds : Self.largestHostClockSeconds
      })

    #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [])
  }

  /// Host steps whose clock reads `clockSeconds(frame, oracleClockSeconds)`.
  private static func hostClock(
    _ clockSeconds: @escaping (_ frame: Int, _ oracleClockSeconds: TimeInterval) -> TimeInterval
  ) -> NativeSizeAnimationHostSteps {
    NativeSizeAnimationHostSteps(hostClock: clockSeconds)
  }

  /// The largest time a host clock can read, as the reference test's: `Float.greatestFiniteMagnitude`.
  private static let largestHostClockSeconds = TimeInterval(Float.greatestFiniteMagnitude)
}
