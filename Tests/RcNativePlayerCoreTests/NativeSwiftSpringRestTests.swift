import Foundation
import Testing

@testable import RcNativePlayerCore

/// A spring at rest, and one that gets a new target. Expected values: AndroidX 81a15b38f0c7,
/// `SpringStopEngineTest` and numbers printed by `SpringStopEngine` and `FloatExpression`.
extension NativeSwiftAnimationResolutionTests {
  @Test(arguments: [Float(0), 1, -3, 250])
  func aSpringRestsAtAnyFirstTarget(target: Float) throws {
    let runtime = try SpringDescription().runtime(startingAt: target)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(0, target: target, target), SpringFrame(0.016, target: target, target),
        SpringFrame(5, target: target, target),
      ], tolerance: 0)
  }

  /// `SpringStopEngineTest.floatExpressionSpring_syncsTimeBeforeTargetChangeAfterIdlePeriod`.
  @Test func aRestedSpringMovesFromTheFrameThatRetargetsIt() throws {
    let runtime = try SpringDescription().runtime(startingAt: 1)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(5, target: 0, 1), SpringFrame(5.016, target: 0, 0.878637),
        SpringFrame(5.032, target: 0, 0.663742), SpringFrame(5.1, target: 0, 0.112486),
        SpringFrame(6, target: 0, 0),
      ])
  }

  @Test func aMovingSpringStepsTowardsItsNewTargetInTheSameFrame() throws {
    let runtime = try SpringDescription().runtime(startingAt: 0)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.016, target: 1, 0), SpringFrame(0.032, target: 1, 0.121366),
        SpringFrame(0.048, target: 1, 0.336257), SpringFrame(0.064, target: 0, 0.414457),
        SpringFrame(0.08, target: 0, 0.354023),
      ])
  }

  /// `SpringStopEngineTest.floatExpressionSpring_continuouslyRetargeted_doesNotLagByAFrame`, with
  /// its 0.5 Hz sweep sampled every half second.
  @Test func aSpringRetargetedEveryFrameDoesNotLag() throws {
    let (framesPerSecond, sampledFrames, stiffness): (Float, Int, Float) = (60, 30, 50)
    let expected: [Float] = [1.049263, 0.357402, -1.131107, -0.345121, 1.132640, 0.342616]
    let damping = SpringDescription.damping(stiffness: stiffness, ratio: 0.3)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: 0)

    let values = (1...expected.count * sampledFrames).map { frame in
      let seconds = Float(frame) / framesPerSecond
      return runtime.evaluate(target: sinf(.pi * seconds), at: seconds)
    }

    for (index, expectedPosition) in expected.enumerated() {
      let position = values[(index + 1) * sampledFrames - 1]
      #expect(
        abs(position - expectedPosition) <= Self.printedTolerance,
        "\(position), \(expectedPosition)")
    }
  }

  @Test func theLastOfTwoTargetsInOneFrameWins() throws {
    let runtime = try SpringDescription().runtime(startingAt: 0)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(5, target: 1, 0), SpringFrame(5, target: 0.5, 0),
        SpringFrame(5.016, target: 0.5, 0.060682), SpringFrame(5.032, target: 0.5, 0.168129),
      ])
  }

  @Test func aTargetTakenBackInTheSameFrameLeavesTheSpringAtRest() throws {
    let runtime = try SpringDescription().runtime(startingAt: 0)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(5, target: 1, 0), SpringFrame(5, target: 0, 0),
        SpringFrame(5.016, target: 0, 0),
      ], tolerance: 0)
    #expect(!runtime.isAnimating(at: 5.016))
  }

  /// `SpringStopEngineTest.floatExpressionSpring_settled_stopsRequestingFrames`.
  @Test func aSettledSpringAsksForNoFrames() throws {
    let framesPerSecond = 60
    let runtime = try SpringDescription().runtime(startingAt: 0)

    let frames = (1...2 * framesPerSecond).map { frame in
      let seconds = Float(frame) / Float(framesPerSecond)
      let position = runtime.evaluate(target: 1, at: seconds)
      return (position: position, asksForNext: runtime.isAnimating(at: seconds))
    }

    #expect(frames.prefix(framesPerSecond).contains { $0.asksForNext })
    #expect(!frames.dropFirst(framesPerSecond).contains { $0.asksForNext })
    #expect(frames.dropFirst(framesPerSecond - 1).allSatisfy { $0.position == 1 })
  }

  /// The velocity left under the stop threshold must not add up over the rest.
  @Test(arguments: [Float(5), 30, 60])
  func aSpringThatHasMovedRestsHoweverLong(restSeconds: Float) throws {
    // The clock's `Float` spacing at a minute, over a 16 ms frame.
    let coarseClockTolerance: Float = 0.000_1
    let (frameSeconds, framesToSettle): (Float, Int) = (0.016, 60)
    let runtime = try SpringDescription().runtime(startingAt: 0)
    var settledSeconds: Float = 0
    for frame in 1...framesToSettle where settledSeconds == 0 {
      let seconds = Float(frame) * frameSeconds
      _ = runtime.evaluate(target: 1, at: seconds)
      if !runtime.isAnimating(at: seconds) { settledSeconds = seconds }
    }
    try #require(settledSeconds > 0)
    let now = settledSeconds + restSeconds

    Self.expect(
      runtime.detachedCopy(), follows: [SpringFrame(now, target: 1, 1)], tolerance: 0)
    Self.expect(
      runtime,
      follows: [
        SpringFrame(now, target: 0, 1), SpringFrame(now + frameSeconds, target: 0, 0.878637),
      ], tolerance: coarseClockTolerance)
  }

  /// Only capture and test entry points move document time back.
  @Test func aSpringHoldsItsValueWhenTimeGoesBack() throws {
    let runtime = try SpringDescription().runtime(startingAt: 0)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.016, target: 1, 0), SpringFrame(0.032, target: 1, 0.121366),
        SpringFrame(0.048, target: 1, 0.336257), SpringFrame(0.032, target: 1, 0.336257),
        SpringFrame(0.048, target: 1, 0.535823),
      ])
  }

  @Test func aCopyTakenInTheFrameOfTheStopNeedsTheNextFrameToo() throws {
    let longFrameSeconds: Float = 5
    let runtime = try SpringDescription().runtime(startingAt: 0, target: 1)
    let landing = runtime.evaluate(target: 1, at: longFrameSeconds)

    let copy = runtime.detachedCopy()

    #expect(landing == 1)
    #expect(copy.isAnimating(at: longFrameSeconds))
  }

  @Test func aCopyTakenMidMotionMovesOnItsOwn() throws {
    let runtime = try SpringDescription().runtime(startingAt: 0)
    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.016, target: 1, 0), SpringFrame(0.032, target: 1, 0.121366),
        SpringFrame(0.048, target: 1, 0.336257),
      ])

    let copy = runtime.detachedCopy()

    Self.expect(
      copy,
      follows: [
        SpringFrame(0.064, target: 0, 0.414457), SpringFrame(0.08, target: 0, 0.354023),
      ])
    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.064, target: 1, 0.535823), SpringFrame(0.08, target: 1, 0.690280),
      ])
  }
}
