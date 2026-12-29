import Foundation
import Testing

@testable import RcNativePlayerCore

/// How a spring turns at its boundaries.
///
/// Expected values: AndroidX 81a15b38f0c7, printed by
/// `FloatExpression` and `SpringStopEngine`, or the spring's equation where a test says so.
extension NativeSwiftAnimationResolutionTests {
  struct BoundedSpring: Sendable {
    let mode: NativeSwiftSpringBoundaryMode
    let start: Float
    /// The first eight 20 ms frames towards the other end of 0...1.
    let expected: [Float]
  }

  private static let boundedSprings = [
    BoundedSpring(
      mode: .none, start: 0,
      expected: [
        0.231584, 0.710198, 1.140446, 1.354603, 1.338640, 1.182668,
        1.004477, 0.888814,
      ]),
    BoundedSpring(
      mode: .none, start: 1,
      expected: [
        0.768416, 0.289802, -0.140446, -0.354603, -0.338640, -0.182668,
        -0.004477, 0.111186,
      ]),
    BoundedSpring(
      mode: .lower, start: 0,
      expected: [
        0.231584, 0.710198, 1.140446, 1.354603, 1.338640, 1.182668,
        1.004477, 0.888814,
      ]),
    BoundedSpring(
      mode: .lower, start: 1,
      expected: [
        0.768416, 0.289802, 0.140446, 0.354603, 0.338640, 0.182668,
        0.004477, 0.111186,
      ]),
    BoundedSpring(
      mode: .upper, start: 0,
      expected: [
        0.231584, 0.710198, 0.859554, 0.645397, 0.661360, 0.817332,
        0.995523, 0.888814,
      ]),
    BoundedSpring(
      mode: .upper, start: 1,
      expected: [
        0.768416, 0.289802, -0.140446, -0.354603, -0.338640, -0.182668,
        -0.004477, 0.111186,
      ]),
    BoundedSpring(
      mode: .lowerAndUpper, start: 0,
      expected: [
        0.231584, 0.710198, 0.859554, 0.645397, 0.661360, 0.817332,
        0.995523, 0.888814,
      ]),
    BoundedSpring(
      mode: .lowerAndUpper, start: 1,
      expected: [
        0.768416, 0.289802, 0.140446, 0.354603, 0.338640, 0.182668,
        0.004477, 0.111186,
      ]),
  ]

  @Test(arguments: boundedSprings)
  func aSpringReflectsAtItsBoundaries(sample: BoundedSpring) throws {
    let (frameSeconds, dampingRatio): (Float, Float) = (0.02, 0.3)
    var description = SpringDescription(boundaryMode: sample.mode)
    description.damping = SpringDescription.damping(
      stiffness: description.stiffness, ratio: dampingRatio)
    let target = 1 - sample.start
    let runtime = try description.runtime(startingAt: sample.start, target: target)

    let frames = sample.expected.enumerated().map { index, expected in
      SpringFrame(Float(index + 1) * frameSeconds, target: target, expected)
    }

    Self.expect(runtime, follows: frames)
  }

  /// A bounded spring whose first frames are long or whose start or target is out of bounds.
  struct LongFrameSpring: Sendable {
    let stiffness: Float
    let damping: Float
    let start: Float
    let target: Float
    /// The value at the end of each frame, by the frame's seconds.
    let expected: KeyValuePairs<Float, Float>

    /// The same motion upside down, which the other boundary turns.
    var mirrored: LongFrameSpring {
      LongFrameSpring(
        stiffness: stiffness, damping: damping, start: 1 - start, target: 1 - target,
        expected: expected)
    }
  }

  /// Against the upper boundary.
  private static let longFrameSprings = [
    // Turns round once within the second frame.
    LongFrameSpring(
      stiffness: 100, damping: 6, start: 0, target: 0.75,
      expected: [0.28: 0.992367, 0.38: 0.829256, 0.5: 0.660368]),
    // Turns twice there: it moves the same way at both ends of the frame.
    LongFrameSpring(
      stiffness: 100, damping: 6, start: 0, target: 0.75,
      expected: [0.1: 0.286003, 0.76: 0.753555, 0.9: 0.790076]),
    // Many turns, in the greatest number of sub-steps.
    LongFrameSpring(
      stiffness: 1400, damping: 1.496663, start: 0, target: 0.75,
      expected: [1: 0.979868, 1.016: 0.866375]),
    LongFrameSpring(
      stiffness: 1400, damping: 1.496663, start: 0, target: 0.75,
      expected: [2: 0.694570, 2.016: 0.759250]),
    // Starts beyond the boundary.
    LongFrameSpring(
      stiffness: 100, damping: 6, start: 1.2, target: 0.75,
      expected: [0.12: 0.783475, 0.2: 0.756542]),
    LongFrameSpring(
      stiffness: 1400, damping: 74.833145, start: 1.2, target: 0.5,
      expected: [0.05: 0.640651, 0.1: 0.536213, 0.15: 0.507815]),
  ]

  @Test(arguments: longFrameSprings, [NativeSwiftSpringBoundaryMode.lower, .upper, .lowerAndUpper])
  func aSpringIsTurnedAtEachBoundaryWithinAFrame(
    sample: LongFrameSpring, mode: NativeSwiftSpringBoundaryMode
  ) throws {
    let isMirrored = mode == .lower
    let spring = isMirrored ? sample.mirrored : sample
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: spring.damping, boundaryMode: mode
    ).runtime(startingAt: spring.start, target: spring.target)

    let frames = spring.expected.map { seconds, expected in
      SpringFrame(seconds, target: spring.target, isMirrored ? 1 - expected : expected)
    }

    Self.expect(runtime, follows: frames)
  }

  @Test func aSpringThrownBeyondTheOtherBoundaryIsTurnedThereToo() throws {
    let (start, target): (Float, Float) = (-2, 0.5)
    let runtime = try SpringDescription(boundaryMode: .lowerAndUpper)
      .runtime(startingAt: start, target: target)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.016, target: target, 0.078411), SpringFrame(0.032, target: target, 0.187848),
        SpringFrame(0.1, target: target, 0.448637),
      ])
  }

  /// The boundary at 1 keeps it from its target, and it comes to rest there.
  @Test(arguments: [Float(1), 5, 10, 60])
  func aSpringWithItsTargetBeyondTheBoundaryStaysAtItAfterAPause(pauseSeconds: Float) throws {
    let (target, atTheBoundary): (Float, ClosedRange<Float>) = (1.5, 0.97...1)
    let runtime = try SpringDescription(boundaryMode: .upper)
      .runtime(startingAt: 0, target: target)
    _ = runtime.evaluate(target: target, at: 1)

    let position = runtime.evaluate(target: target, at: 1 + pauseSeconds)

    #expect(atTheBoundary.contains(position), "\(position)")
  }

  /// The pause is too long for 1000 stable sub-steps; by its equation the spring rests long before.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.none, .lower, .upper, .lowerAndUpper])
  func aMovingSpringIsOnItsTargetAfterALongPause(mode: NativeSwiftSpringBoundaryMode) throws {
    let (movingSeconds, pauseSeconds, target): (Float, Float, Float) = (0.016, 60, 0.75)
    let runtime = try SpringDescription(
      damping: SpringDescription.damping(stiffness: 1400, ratio: 0.3), boundaryMode: mode
    ).runtime(startingAt: 0, target: target)
    let moving = runtime.evaluate(target: target, at: movingSeconds)
    #expect(moving > 0 && moving < target)

    let afterPause = runtime.evaluate(target: target, at: movingSeconds + pauseSeconds)

    let nextSeconds = 2 * movingSeconds + pauseSeconds
    #expect(afterPause == target)
    #expect(runtime.evaluate(target: target, at: nextSeconds) == target)
    #expect(!runtime.isAnimating(at: nextSeconds))
  }

  /// However many swings the pause holds, the spring has come as near as its damping brings it.
  @Test(arguments: [Float(4), 4.02, 4.04, 4.06, 4.08])
  func aSpringThatHardlySlowsStaysInsideItsBoundaryAfterAPause(pauseSeconds: Float) throws {
    let (stiffness, dampingRatio): (Float, Float) = (1400, 0.02)
    let runtime = try SpringDescription(
      damping: SpringDescription.damping(stiffness: stiffness, ratio: dampingRatio),
      boundaryMode: .upper
    ).runtime(startingAt: 0, target: 1)

    let position = runtime.evaluate(target: 1, at: pauseSeconds)

    let greatestDistance = exp(-dampingRatio * stiffness.squareRoot() * pauseSeconds)
    #expect(position <= 1)
    // 3 % more: in so long a frame a sub-step is 0.15 radians, which adds to a swing.
    #expect(position >= 1 - greatestDistance * 1.03, "\(position)")
  }
}
