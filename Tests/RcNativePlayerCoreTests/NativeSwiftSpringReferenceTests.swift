import Foundation
import Testing

@testable import RcNativePlayerCore

/// Where a spring is in each frame. Expected values: AndroidX 81a15b38f0c7, `SpringStopEngineTest`
/// and numbers printed by `SpringStopEngine` and `FloatExpression`.
extension NativeSwiftAnimationResolutionTests {
  /// The expected values have six decimals.
  static let printedTolerance: Float = 0.000_01

  /// A spring's description, and a runtime evaluated with it.
  struct SpringDescription {
    var stiffness: Float = 1400
    var damping: Float = 74.833_145
    var stopThreshold: Float = 0.001
    var boundaryMode = NativeSwiftSpringBoundaryMode.none

    /// Damping for `ratio` of critical at mass 1.
    static func damping(stiffness: Float, ratio: Float) -> Float {
      ratio * 2 * stiffness.squareRoot()
    }

    /// A runtime at rest at `start` at 0 s and, given `target`, retargeted there at 0 s.
    func runtime(startingAt start: Float, target: Float? = nil) throws
      -> NativeSwiftFloatAnimationRuntime
    {
      let runtime = try self.runtime()
      _ = runtime.evaluate(target: start, at: 0)
      if let target { _ = runtime.evaluate(target: target, at: 0) }
      return runtime
    }

    /// A runtime that has read no target yet.
    func runtime() throws -> NativeSwiftFloatAnimationRuntime {
      let words = [
        NativeSwiftFloatAnimationMetadata.springMarker, stiffness, damping, stopThreshold,
      ].map(\.bitPattern)
      return try NativeSwiftFloatAnimationRuntime(
        animationWords: words + [UInt32(boundaryMode.rawValue)], offset: 0)
    }
  }

  /// One evaluation: the target a frame at `seconds` reads, and the value there.
  struct SpringFrame {
    let seconds: Float
    let target: Float
    let expected: Float

    init(_ seconds: Float, target: Float, _ expected: Float) {
      (self.seconds, self.target, self.expected) = (seconds, target, expected)
    }
  }

  static func expect(
    _ runtime: NativeSwiftFloatAnimationRuntime, follows frames: [SpringFrame],
    tolerance: Float = printedTolerance, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    for frame in frames {
      let position = runtime.evaluate(target: frame.target, at: frame.seconds)
      #expect(
        abs(position - frame.expected) <= tolerance,
        "at \(frame.seconds) s: \(position), expected \(frame.expected)",
        sourceLocation: sourceLocation)
    }
  }

  // MARK: Trajectory

  struct SampledSpring: Sendable {
    let stiffness: Float
    let damping: Float
    /// The value 0.4 s after 0 -> 1.
    let at400ms: Float
    /// The value on the first frame, by the frame's seconds.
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

  /// `SpringStopEngineTest.springTrajectoryIsIndependentOfFrameRate`.
  @Test(arguments: [Float(50), 400, 1400, 3000], [Float(0.3), 1, 1.5])
  func aSpringsPathDoesNotDependOnTheFrameRate(stiffness: Float, dampingRatio: Float) throws {
    let frameIntervals: [Float] = [0.008, 0.016, 0.033, 0.066, 0.1]
    let checkpoints: [Float] = [0.05, 0.1, 0.25, 0.5, 1]
    let frameRateTolerance: Float = 0.001
    let description = SpringDescription(
      stiffness: stiffness,
      damping: SpringDescription.damping(stiffness: stiffness, ratio: dampingRatio),
      stopThreshold: Self.fineStopThreshold)

    let paths = try frameIntervals.map { interval in
      let runtime = try description.runtime(startingAt: 0, target: 1)
      var seconds: Float = 0
      return checkpoints.map { checkpoint in
        while seconds + interval < checkpoint {
          seconds += interval
          _ = runtime.evaluate(target: 1, at: seconds)
        }
        seconds = checkpoint
        return runtime.evaluate(target: 1, at: seconds)
      }
    }

    for (index, checkpoint) in checkpoints.enumerated() {
      let positions = paths.map { $0[index] }
      let spread = try #require(positions.max()) - #require(positions.min())
      #expect(spread < frameRateTolerance, "at \(checkpoint) s: \(positions)")
    }
  }

  struct ExactSpring: Sendable {
    let stiffness: Float
    let dampingRatio: Float
  }

  private static let exactSprings = [
    ExactSpring(stiffness: 1400, dampingRatio: 1), ExactSpring(stiffness: 50, dampingRatio: 1),
    ExactSpring(stiffness: 30, dampingRatio: 0.91), ExactSpring(stiffness: 3, dampingRatio: 0.87),
    ExactSpring(stiffness: 3, dampingRatio: 0.29), ExactSpring(stiffness: 1, dampingRatio: 0.5),
    ExactSpring(stiffness: 400, dampingRatio: 1.5),
    // So damped that a sub-step is longer than the spring's fast part lasts.
    ExactSpring(stiffness: 1, dampingRatio: 100), ExactSpring(stiffness: 400, dampingRatio: 40),
  ]

  /// `SpringStopEngineTest.springMatchesClosedFormSolution`.
  @Test(arguments: exactSprings, [Float(0.016), 0.033, 0.1])
  func aSpringFollowsTheExactSolution(spring: ExactSpring, frameSeconds: Float) throws {
    let endSeconds: Float = 3
    let damping = SpringDescription.damping(
      stiffness: spring.stiffness, ratio: spring.dampingRatio)
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: damping, stopThreshold: Self.fineStopThreshold
    ).runtime(startingAt: 0, target: 1)

    for seconds in stride(from: frameSeconds, through: endSeconds, by: frameSeconds) {
      let position = runtime.evaluate(target: 1, at: seconds)

      let exact = Self.exactPosition(
        at: Double(seconds), frequency: Double(spring.stiffness).squareRoot(),
        dampingRatio: Double(spring.dampingRatio))
      #expect(
        abs(Double(position) - exact) < Self.exactSolutionTolerance,
        "at \(seconds) s: \(position), exactly \(exact)")
    }
  }

  /// How far the sub-steps may leave the exact solution.
  static let exactSolutionTolerance = 0.002

  /// So near its target that the path is seen to its end.
  private static let fineStopThreshold: Float = 1e-5

  /// Where a spring of mass 1 that goes from 0 to 1 is, by the solution of its equation.
  static func exactPosition(
    at seconds: Double, frequency: Double, dampingRatio: Double
  ) -> Double {
    if dampingRatio == 1 { return 1 - exp(-frequency * seconds) * (1 + frequency * seconds) }
    let root = abs(dampingRatio * dampingRatio - 1).squareRoot()
    if dampingRatio < 1 {
      let phase = frequency * root * seconds
      return 1 - exp(-dampingRatio * frequency * seconds)
        * (cos(phase) + dampingRatio / root * sin(phase))
    }
    // `dampingRatio - root` would lose a large damping's slow part.
    let (slow, fast) = (-frequency / (dampingRatio + root), -frequency * (dampingRatio + root))
    return 1 - (slow * exp(fast * seconds) - fast * exp(slow * seconds)) / (slow - fast)
  }

  @Test(arguments: [Float(100), 380, 1400], [Float(0.3), 1, 1.5])
  func aSpringSettlesWithinOneFrameOfFiveSeconds(stiffness: Float, dampingRatio: Float) throws {
    let (longFrameSeconds, frameSeconds): (Float, Float) = (5, 0.016)
    let damping = SpringDescription.damping(stiffness: stiffness, ratio: dampingRatio)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: 0, target: 1)

    #expect(runtime.evaluate(target: 1, at: longFrameSeconds) == 1)
    #expect(runtime.evaluate(target: 1, at: longFrameSeconds + frameSeconds) == 1)
    #expect(!runtime.isAnimating(at: longFrameSeconds + frameSeconds))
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

  /// `SpringStopEngineTest.stiffSpring_remainsStableAcrossLargeDtSteps`.
  @Test func aStiffSpringStaysInRangeOverALongFrame() throws {
    let (longFrameSeconds, settledSeconds): (Float, Float) = (0.08, 2)
    let travel: ClosedRange<Float> = 0...1.01
    let runtime = try SpringDescription().runtime(startingAt: 0, target: 1)

    let afterTheLongFrame = runtime.evaluate(target: 1, at: longFrameSeconds)
    let settled = runtime.evaluate(target: 1, at: settledSeconds)

    #expect(travel.contains(afterTheLongFrame), "\(afterTheLongFrame)")
    #expect(settled == 1)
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
    // The target lies beyond it: the spring is thrown back again and again.
    LongFrameSpring(
      stiffness: 100, damping: 6, start: 0, target: 1.2,
      expected: [
        0.016: 0.014840, 0.2: 0.794857, 0.4: 0.912790, 0.416: 0.978147, 0.6: 0.931537,
      ]),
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

  /// The boundary throws the spring back from its target, so it goes on.
  @Test func aFirstTargetBeyondTheBoundaryIsNotARest() throws {
    let target: Float = 1.2
    let runtime = try SpringDescription(stiffness: 100, damping: 6, boundaryMode: .upper)
      .runtime(startingAt: target)

    #expect(runtime.isAnimating(at: 0))
    Self.expect(
      runtime,
      follows: [
        SpringFrame(0.016, target: target, 0.803455), SpringFrame(0.032, target: target, 0.816121),
        SpringFrame(0.048, target: target, 0.836977), SpringFrame(0.1, target: target, 0.945814),
        SpringFrame(0.2, target: target, 0.898955),
      ])
    #expect(runtime.isAnimating(at: 0.2))
  }

  /// A spring's clock starts at 0 s, also when its first target is read later.
  @Test func aFirstTargetBeyondTheBoundaryReadLateHasMovedSinceTheStart() throws {
    let (target, firstRead): (Float, Float) = (1.2, 0.5)
    let runtime = try SpringDescription(stiffness: 100, damping: 6, boundaryMode: .upper)
      .runtime()

    Self.expect(
      runtime,
      follows: [
        SpringFrame(firstRead, target: target, 0.965032),
        SpringFrame(0.516, target: target, 0.973278),
        SpringFrame(0.532, target: target, 0.986292), SpringFrame(0.548, target: target, 0.996822),
        SpringFrame(0.564, target: target, 0.983116),
      ])
  }

  /// The pause is too long for 1000 stable sub-steps.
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

  // MARK: First target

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

  /// `SpringStopEngineTest.floatExpressionSpring_settled_stopsRequestingFrames`.
  @Test func aSettledSpringAsksForNoFrames() throws {
    let framesPerSecond = 60
    let runtime = try SpringDescription().runtime(startingAt: 0)

    let asksForFrames = (1...2 * framesPerSecond).map { frame in
      let seconds = Float(frame) / Float(framesPerSecond)
      _ = runtime.evaluate(target: 1, at: seconds)
      return runtime.isAnimating(at: seconds)
    }

    #expect(asksForFrames.prefix(framesPerSecond).contains(true))
    #expect(!asksForFrames.dropFirst(framesPerSecond).contains(true))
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
