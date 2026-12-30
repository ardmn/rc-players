import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs whose document is not drawn for a while.
///
/// Expected values: AndroidX 81a15b38f0c7, printed by
/// `FloatExpression` and `SpringStopEngine`, or the spring's equation where a test says so.
extension NativeSwiftAnimationResolutionTests {
  /// A spring of stiffness 1600 that leaves 0 at 0 s, below an upper boundary.
  struct PausedSpring: Sendable {
    let damping: Float
    let target: Float
    let pauseSeconds: Float
    /// The value in the frame that ends the pause, and in the one after it.
    let afterPause: Float
    let nextFrame: Float
  }

  /// Its boundary throws the spring back until its swings no longer reach it.
  private static let pausedSprings = [
    PausedSpring(
      damping: 0.2, target: 0.75, pauseSeconds: 3, afterPause: 0.617273, nextFrame: 0.746398),
    PausedSpring(
      damping: 0.2, target: 0.75, pauseSeconds: 4, afterPause: 0.93294, nextFrame: 0.923247),
    PausedSpring(
      damping: 0.2, target: 0.75, pauseSeconds: 5, afterPause: 0.714228, nextFrame: 0.810612),
    PausedSpring(
      damping: 0.2, target: 0.75, pauseSeconds: 6, afterPause: 0.689272, nextFrame: 0.767803),
  ]

  @Test(arguments: pausedSprings)
  func aBoundedSpringIsWhereAndroidXLeavesItAfterAPause(sample: PausedSpring) throws {
    let (stiffness, frameSeconds): (Float, Float) = (1600, 0.016)
    let runtime = try SpringDescription(
      stiffness: stiffness, damping: sample.damping, boundaryMode: .upper
    ).runtime(startingAt: 0, target: sample.target)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(sample.pauseSeconds, target: sample.target, sample.afterPause),
        SpringFrame(sample.pauseSeconds + frameSeconds, target: sample.target, sample.nextFrame),
      ])

    #expect(runtime.isAnimating(at: sample.pauseSeconds + frameSeconds))
  }

  /// Its long sub-steps carry the spring farther than its energy allows, to the boundary and back.
  @Test func aNewTargetAfterAPauseIsReachedByWayOfTheBoundary() throws {
    let runtime = try SpringDescription(stiffness: 10_000, damping: 200, boundaryMode: .upper)
      .runtime(startingAt: 0, target: 1)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.013, target: 1, 0.373018), SpringFrame(8.297, target: 0.55, 0.891661),
        SpringFrame(8.313, target: 0.55, 0.729395),
      ])
  }

  /// A spring that leaves `start` for `target` at 0 s, and gets another target before a pause.
  struct RetargetedInFlight: Sendable {
    let description: SpringDescription
    let start: Float
    let target: Float
    /// The frame before the pause, the one that ends it, and the next one.
    let frames: [SpringFrame]
  }

  /// Steps of the pause are taken many at once, but never past a turn at the boundary, nor past the
  /// last one. The places are printed by AndroidX's `SpringStopEngine`.
  @Test(arguments: [
    RetargetedInFlight(
      description: SpringDescription(
        stiffness: 900, damping: 0.05, stopThreshold: 0.001, boundaryMode: .lower),
      start: 0.5, target: 0,
      frames: [
        SpringFrame(0.05, target: 0, 0.035787), SpringFrame(8.05, target: 0.75, 0.266882),
        SpringFrame(8.066, target: 0.75, 0.387088),
      ]),
    RetargetedInFlight(
      description: SpringDescription(
        stiffness: 1600, damping: 0.1, stopThreshold: 0.001, boundaryMode: .lowerAndUpper),
      start: 0, target: 1,
      frames: [
        SpringFrame(0.5, target: 1, 0.599735), SpringFrame(1, target: 0, 0.993254),
        SpringFrame(1.016, target: 0, 0.749113),
      ]),
  ])
  func aNewTargetBeforeAPauseTurnsAtItsBoundaries(spring: RetargetedInFlight) throws {
    let runtime = try spring.description.runtime(startingAt: spring.start, target: spring.target)

    Self.expect(runtime, follows: spring.frames)
  }

  /// The boundary turns the spring in the time before the new target, which finds it moving: the
  /// places are those of the exact motion from 0.8, where a start of 1.2 is mirrored.
  @Test func aNewTargetFindsASpringThatStartedBeyondItsBoundaryMoving() throws {
    let spring = RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.001, boundaryMode: .upper, start: 1.2,
      legs: [
        SpringLeg(target: 0.75, every: 0.12, moving: [0.995319]),
        SpringLeg(target: 0.75, every: 0.016, moving: [0.952894, 0.909410]),
      ])

    try Self.expectFrames(of: spring)
  }

  /// A pause too long for its sub-steps, spent on its target or on the boundary before it, leaves
  /// nothing behind: the next target moves it as it moves a spring that never paused.
  @Test(arguments: [1, 1.5] as [Float])
  func aSpringSwingsAgainAfterALongPause(pausedTarget: Float) throws {
    // Powers of two, so that both springs get frames of exactly one length.
    let (pauseSeconds, frameSeconds, frames): (Float, Float, Int) = (64, 1 / 64, 40)
    let description = SpringDescription(stiffness: 1400, damping: 15, boundaryMode: .upper)
    let paused = try description.runtime(startingAt: 0, target: pausedTarget)
    let atRest = paused.evaluate(target: pausedTarget, at: pauseSeconds)
    let fresh = try description.runtime(startingAt: 1, target: 0.5)

    _ = paused.evaluate(target: 0.5, at: pauseSeconds)
    let positions = (1...frames).map {
      paused.evaluate(target: 0.5, at: pauseSeconds + Float($0) * frameSeconds)
    }

    let expected = (1...frames).map { fresh.evaluate(target: 0.5, at: Float($0) * frameSeconds) }
    #expect(atRest == 1)
    #expect(positions == expected)
    #expect(try #require(positions.min()) < 0.5)
  }

  /// An infinite target after a long pause leaves the spring without a place; it starts anew.
  @Test func aSpringSwingsAgainAfterAPauseToAnInfiniteTarget() throws {
    // Powers of two, so that both springs get frames of exactly one length.
    let (pauseSeconds, frameSeconds, frames): (Float, Float, Int) = (64, 1 / 64, 40)
    let description = SpringDescription(stiffness: 1400, damping: 15)
    let runtime = try description.runtime(startingAt: 0, target: 1)
    _ = runtime.evaluate(target: .infinity, at: pauseSeconds)
    let settled = runtime.evaluate(target: 1, at: pauseSeconds)
    let fresh = try description.runtime(startingAt: 1, target: 0.5)

    _ = runtime.evaluate(target: 0.5, at: pauseSeconds)
    let positions = (1...frames).map {
      runtime.evaluate(target: 0.5, at: pauseSeconds + Float($0) * frameSeconds)
    }

    #expect(settled == 1)
    #expect(
      positions == (1...frames).map { fresh.evaluate(target: 0.5, at: Float($0) * frameSeconds) })
  }
}
