import Foundation
import Testing

@testable import RcNativePlayerUIKit

/// The time size animations run on when the host's document clock freezes, jumps back, is huge or
/// is not a number. AndroidX times them on the view's clock (RemoteComposeView.java:1351).
@Suite struct NativeLayoutMotionClockEdgeCaseTests {
  /// Frames a 100 ms system step apart, as the oracles' clock: a third of the default motion.
  private static let systemStepSeconds: TimeInterval = 0.1
  private static let frameCount = 5
  private static let systemFrameTimes = (0..<frameCount).map {
    TimeInterval($0) * systemStepSeconds
  }
  /// A document time well after 0, so a jump back to 0 goes back a long way.
  private static let laterDocumentSeconds: TimeInterval = 10
  /// A host clock far from 0, as one counting from an epoch: a Double still tells 0.125 s apart.
  private static let hugeDocumentSeconds: TimeInterval = 1e15
  /// Float rounding of sums of 100 ms steps.
  private static let secondsTolerance: TimeInterval = 1e-9

  /// A document clock frozen on every frame still moves motions by the system time that passed,
  /// so a motion ends (RemoteComposeView.java:1351 reads `mClock.millis()` every frame).
  @Test func aFrozenDocumentClockStillMovesBySystemTime() {
    var clock = NativeLayoutMotionClock()

    let motionTimes = Self.systemFrameTimes.map {
      clock.motionSeconds(documentSeconds: Self.laterDocumentSeconds, systemSeconds: $0)
    }

    let elapsedMotion = motionTimes[motionTimes.count - 1] - motionTimes[0]
    let elapsedSystem = Self.systemFrameTimes[Self.frameCount - 1] - Self.systemFrameTimes[0]
    #expect(abs(elapsedMotion - elapsedSystem) <= Self.secondsTolerance, "\(motionTimes)")
  }

  /// A host clock that jumps back takes motion time back by the same step, then moves on: AndroidX
  /// reads a host's own clock too (RemoteComposeView.java:285-289, 1351) and times a motion from its
  /// start (AnimateMeasure.java:284), as the `clock-back-mid` oracle shows.
  @Test func aDocumentClockGoingBackTakesMotionTimeBackByTheSameStep() {
    let documentTimes = [
      Self.laterDocumentSeconds, Self.laterDocumentSeconds + Self.systemStepSeconds, 0,
      Self.systemStepSeconds, 2 * Self.systemStepSeconds,
    ]
    let jumpFrame = 2
    var clock = NativeLayoutMotionClock()

    let motionTimes = zip(documentTimes, Self.systemFrameTimes).map {
      clock.motionSeconds(documentSeconds: $0, systemSeconds: $1)
    }

    let motionJump = motionTimes[jumpFrame] - motionTimes[jumpFrame - 1]
    let documentJump = documentTimes[jumpFrame] - documentTimes[jumpFrame - 1]
    #expect(abs(motionJump - documentJump) <= Self.secondsTolerance, "\(motionTimes)")
    #expect(Array(motionTimes[jumpFrame...]) == motionTimes[jumpFrame...].sorted())
    #expect(
      motionTimes[motionTimes.count - 1] > motionTimes[jumpFrame], "it moves on after the jump")
  }

  /// A huge document clock still yields finite motion times that move with it.
  @Test func aHugeDocumentClockMovesMotionTimeByItsSteps() {
    var clock = NativeLayoutMotionClock()

    let motionTimes = Self.systemFrameTimes.map {
      clock.motionSeconds(documentSeconds: Self.hugeDocumentSeconds + $0, systemSeconds: $0)
    }

    #expect(motionTimes.allSatisfy { $0.isFinite }, "\(motionTimes)")
    #expect(motionTimes == motionTimes.sorted(), "\(motionTimes)")
    #expect(motionTimes[motionTimes.count - 1] > motionTimes[0])
  }

  @Test(arguments: [0, -TimeInterval.greatestFiniteMagnitude])
  func aFrozenDocumentClockStillAdvancesAfterAHugeJump(initialSeconds: TimeInterval) {
    var clock = NativeLayoutMotionClock()
    let jump = TimeInterval.greatestFiniteMagnitude
    _ = clock.motionSeconds(documentSeconds: initialSeconds, systemSeconds: 0)

    let atJump = clock.motionSeconds(documentSeconds: jump, systemSeconds: 1)
    let rebased = clock.rebased
    let afterJump = clock.motionSeconds(documentSeconds: jump, systemSeconds: 1.5)

    #expect(rebased)
    #expect(!clock.rebased)
    #expect(afterJump - atJump == 0.5)
  }

  /// A document clock that is not a number never makes motion time non-finite, and system time
  /// still moves it.
  @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
  func aNonFiniteDocumentClockKeepsMotionTimeFiniteAndMoving(documentSeconds: TimeInterval) {
    var clock = NativeLayoutMotionClock()
    _ = clock.motionSeconds(documentSeconds: 0, systemSeconds: 0)

    let motionTimes = Self.systemFrameTimes.dropFirst().map {
      clock.motionSeconds(documentSeconds: documentSeconds, systemSeconds: $0)
    }

    #expect(motionTimes.allSatisfy { $0.isFinite }, "\(motionTimes)")
    #expect(motionTimes == motionTimes.sorted(), "\(motionTimes)")
    #expect(motionTimes[motionTimes.count - 1] > motionTimes[0])
  }
}
