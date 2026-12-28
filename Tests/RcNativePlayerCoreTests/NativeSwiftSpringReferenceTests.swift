import Foundation
import Testing

@testable import RcNativePlayerCore

/// The spring against AndroidX (81a15b38f0c7): the cases of `SpringStopEngineTest`, and numbers
/// printed by the real `SpringStopEngine` and `FloatExpression` on the JVM.
extension NativeSwiftAnimationResolutionTests {
  /// Half a unit of the sixth decimal the reference is printed with, plus `Float` rounding.
  private static let printedTolerance: Float = 0.000_01

  /// AndroidX's spring description, and a runtime evaluated with it.
  private struct SpringDescription {
    var stiffness: Float = 1400
    var damping: Float = 74.833_145
    var stopThreshold: Float = 0.001
    var boundaryMode = NativeSwiftSpringBoundaryMode.none

    /// Damping for `ratio` of critical at mass 1, as the reference's tests derive it.
    static func damping(stiffness: Float, ratio: Float) -> Float {
      ratio * 2 * stiffness.squareRoot()
    }

    /// A runtime at rest at `start` at 0 s and, given `target`, retargeted there at 0 s, as the
    /// reference's engine tests call `setInitialValue` and `setTargetValue`.
    func runtime(startingAt start: Float, target: Float? = nil) throws
      -> NativeSwiftFloatAnimationRuntime
    {
      let words = [
        NativeSwiftFloatAnimationMetadata.springMarker, stiffness, damping, stopThreshold,
      ].map(\.bitPattern)
      let runtime = try NativeSwiftFloatAnimationRuntime(
        animationWords: words + [UInt32(boundaryMode.rawValue)], offset: 0)
      _ = runtime.evaluate(target: start, at: 0)
      if let target { _ = runtime.evaluate(target: target, at: 0) }
      return runtime
    }
  }

  /// One evaluation: the target a frame at `seconds` reads, and AndroidX's value there.
  private struct SpringFrame {
    let seconds: Float
    let target: Float
    let expected: Float

    init(_ seconds: Float, target: Float, _ expected: Float) {
      (self.seconds, self.target, self.expected) = (seconds, target, expected)
    }
  }

  private static func expect(
    _ runtime: NativeSwiftFloatAnimationRuntime, follows frames: [SpringFrame],
    tolerance: Float = printedTolerance, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    for frame in frames {
      let position = runtime.evaluate(target: frame.target, at: frame.seconds)
      #expect(
        abs(position - frame.expected) <= tolerance,
        "at \(frame.seconds) s: \(position), AndroidX \(frame.expected)",
        sourceLocation: sourceLocation)
    }
  }

  // MARK: Trajectory

  struct SampledSpring: Sendable {
    let stiffness: Float
    let damping: Float
    /// AndroidX's value 0.4 s after 0 -> 1, the same at every frame interval.
    let at400ms: Float
    /// AndroidX's value on the first frame, by the frame's seconds.
    let firstFrames: [Float: Float]
  }

  /// Damping ratios 0.3, 1 and 1.5 at each stiffness.
  private static let sampledSprings = [
    SampledSpring(
      stiffness: 100, damping: 6, at400ms: 1.294492,
      firstFrames: [0.008: 0.003144, 0.016: 0.012366, 0.1: 0.381337]),
    SampledSpring(
      stiffness: 100, damping: 20, at400ms: 0.908395,
      firstFrames: [0.008: 0.003024, 0.016: 0.011491, 0.1: 0.264103]),
    SampledSpring(
      stiffness: 100, damping: 30, at400ms: 0.745880,
      firstFrames: [0.008: 0.002941, 0.016: 0.010919, 0.1: 0.213193]),
    SampledSpring(
      stiffness: 380, damping: 11.696154, at400ms: 0.933279,
      firstFrames: [0.008: 0.011759, 0.016: 0.045361, 0.1: 0.990573]),
    SampledSpring(
      stiffness: 380, damping: 38.987179, at400ms: 0.996390,
      firstFrames: [0.008: 0.010946, 0.016: 0.039572, 0.1: 0.579970]),
    SampledSpring(
      stiffness: 380, damping: 58.480766, at400ms: 0.940424,
      firstFrames: [0.008: 0.010414, 0.016: 0.036104, 0.1: 0.444834]),
    SampledSpring(
      stiffness: 1400, damping: 22.449944, at400ms: 0.998057,
      firstFrames: [0.008: 0.041907, 0.016: 0.154905, 0.1: 1.338640]),
    SampledSpring(
      stiffness: 1400, damping: 74.833145, at400ms: 1.000000,
      firstFrames: [0.008: 0.036741, 0.016: 0.121366, 0.1: 0.887513]),
    SampledSpring(
      stiffness: 1400, damping: 112.249718, at400ms: 0.996147,
      firstFrames: [0.008: 0.033625, 0.016: 0.104011, 0.1: 0.719523]),
  ]

  @Test(arguments: sampledSprings, [Float(0.008), 0.016, 0.1])
  func aSpringTakesAndroidXsValuesAtEveryFrameInterval(
    sample: SampledSpring, frameSeconds: Float
  ) throws {
    let endSeconds: Float = 0.4
    let frames = Int((endSeconds / frameSeconds).rounded())
    let firstFrame = try #require(sample.firstFrames[frameSeconds])
    let runtime = try SpringDescription(stiffness: sample.stiffness, damping: sample.damping)
      .runtime(startingAt: 0, target: 1)

    let values = (1...frames).map { runtime.evaluate(target: 1, at: Float($0) * frameSeconds) }

    #expect(abs(values[0] - firstFrame) <= Self.printedTolerance, "\(values[0])")
    let last = try #require(values.last)
    #expect(abs(last - sample.at400ms) <= Self.printedTolerance, "\(last)")
  }

  @Test(arguments: [Float(100), 380, 1400], [Float(0.3), 1, 1.5])
  func aSpringSettlesWithinOneFrameOfFiveSeconds(stiffness: Float, dampingRatio: Float) throws {
    let longFrameSeconds: Float = 5
    let damping = SpringDescription.damping(stiffness: stiffness, ratio: dampingRatio)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: 0, target: 1)

    #expect(runtime.evaluate(target: 1, at: longFrameSeconds) == 1)
    #expect(!runtime.isAnimating(at: longFrameSeconds))
  }

  /// `SpringStopEngineTest.springStaysInRangeAcrossRefreshRatesAndStiffnesses`.
  @Test(arguments: [Float(50), 400, 1400, 3000], [Float(0.008), 0.016, 0.033, 0.066, 0.1])
  func aCriticallyDampedSpringStaysInRange(stiffness: Float, frameSeconds: Float) throws {
    let frames = 120
    let travel: ClosedRange<Float> = -0.01...1.01
    let settledTolerance: Float = 0.01
    let damping = SpringDescription.damping(stiffness: stiffness, ratio: 1)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: 0, target: 1)

    let values = (1...frames).map { runtime.evaluate(target: 1, at: Float($0) * frameSeconds) }

    #expect(values.allSatisfy(travel.contains), "\(values)")
    let last = try #require(values.last)
    #expect(abs(last - 1) <= settledTolerance, "\(last)")
  }

  /// `SpringStopEngineTest.softSpringSettlesWithoutOvershoot`.
  @Test func aSoftSpringApproachesItsTargetMonotonically() throws {
    let (frames, frameSeconds, stiffness): (Int, Float, Float) = (120, 0.016, 50)
    let damping = SpringDescription.damping(stiffness: stiffness, ratio: 1)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: 0, target: 1)

    let values = (1...frames).map { runtime.evaluate(target: 1, at: Float($0) * frameSeconds) }

    #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 }, "\(values)")
    #expect(values.last == 1)
  }

  struct BoundedSpring: Sendable {
    let mode: NativeSwiftSpringBoundaryMode
    let start: Float
    /// AndroidX's first eight 20 ms frames towards the other end of 0...1.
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

  /// A spring that passes a boundary and is back inside it by the frame's end.
  struct SpringBackInOneFrame: Sendable {
    let mode: NativeSwiftSpringBoundaryMode
    /// AndroidX's value at the end of each frame, by the frame's seconds.
    let expected: KeyValuePairs<Float, Float>
  }

  private static let springsBackInOneFrame = [
    // The spring turns round once within the second frame.
    SpringBackInOneFrame(mode: .upper, expected: [0.28: 0.992367, 0.38: 0.829256, 0.5: 0.660368]),
    SpringBackInOneFrame(mode: .lower, expected: [0.28: 0.007633, 0.38: 0.170744, 0.5: 0.339633]),
    // Twice: it moves the same way at both ends of the second frame.
    SpringBackInOneFrame(mode: .upper, expected: [0.1: 0.286003, 0.76: 0.753555, 0.9: 0.790076]),
    SpringBackInOneFrame(mode: .lower, expected: [0.1: 0.713997, 0.76: 0.246445, 0.9: 0.209924]),
  ]

  @Test(arguments: springsBackInOneFrame)
  func aSpringReflectsWithinAFrame(sample: SpringBackInOneFrame) throws {
    let (stiffness, dampingRatio): (Float, Float) = (100, 0.3)
    let (start, target): (Float, Float) = sample.mode == .upper ? (0, 0.75) : (1, 0.25)
    let runtime = try SpringDescription(
      stiffness: stiffness,
      damping: SpringDescription.damping(stiffness: stiffness, ratio: dampingRatio),
      boundaryMode: sample.mode
    ).runtime(startingAt: start, target: target)

    Self.expect(
      runtime, follows: sample.expected.map { SpringFrame($0.key, target: target, $0.value) })
  }

  /// AndroidX fails this: it makes at most 1000 sub-steps, too long ones after a pause, and gives
  /// NaN.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.none, .lower, .upper, .lowerAndUpper])
  func aMovingSpringIsOnItsTargetAfterALongPause(mode: NativeSwiftSpringBoundaryMode) throws {
    let (movingSeconds, pauseSeconds, target): (Float, Float, Float) = (0.016, 60, 0.75)
    let runtime = try SpringDescription(
      damping: SpringDescription.damping(stiffness: 1400, ratio: 0.3), boundaryMode: mode
    ).runtime(startingAt: 0, target: target)
    let moving = runtime.evaluate(target: target, at: movingSeconds)
    #expect(moving > 0 && moving < target)

    let afterPause = runtime.evaluate(target: target, at: movingSeconds + pauseSeconds)

    #expect(afterPause == target)
    #expect(!runtime.isAnimating(at: movingSeconds + pauseSeconds))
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
    // A hundredth more for the phase that damping shifts.
    #expect(position >= 1 - greatestDistance * 1.01, "\(position)")
  }

  // MARK: First target

  @Test(arguments: [Float(0), 1, -3, 250])
  func aSpringRestsAtAnyFirstTarget(target: Float) throws {
    let runtime = try SpringDescription().runtime(startingAt: target)

    #expect(!runtime.isAnimating(at: 0))
    Self.expect(
      runtime,
      follows: [
        SpringFrame(0, target: target, target), SpringFrame(0.016, target: target, target),
        SpringFrame(5, target: target, target),
      ], tolerance: 0)
  }

  // MARK: Later targets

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

  // MARK: Rest, time and copies

  /// A value at rest stays there, however long. AndroidX itself fails this: it keeps the velocity
  /// left under the stop threshold and integrates it over the rest, which gives NaN after 30 s.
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
