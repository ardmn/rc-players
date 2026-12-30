import Foundation
import Testing

@testable import RcNativePlayerCore

/// Where a spring is in each frame. Expected values: AndroidX 81a15b38f0c7, `SpringStopEngineTest`
/// and numbers printed by `SpringStopEngine` and `FloatExpression`.
extension NativeSwiftAnimationResolutionTests {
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

  /// So near its target that the path is seen to its end.
  private static let fineStopThreshold: Float = 1e-5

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
}
