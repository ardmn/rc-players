import Foundation
import Testing

@testable import RcNativePlayerCore

/// Frames of springs up to their stop. Expected values: AndroidX 81a15b38f0c7, printed by
/// `FloatExpression` and `SpringStopEngine`, or the spring's equation where a test says so.
extension NativeSwiftAnimationResolutionTests {
  /// Several readers ask for the value of one frame. In 60 frames the spring comes to rest at its
  /// boundary, where the next frame depends on whether this one moved it.
  @Test func aFrameReadTwiceAsksForTheNextFrameAsReadOnce() throws {
    let (frames, frameSeconds, target): (Int, Float, Float) = (60, 0.016, 1.2)
    let description = SpringDescription(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper)
    let (once, twice) = (
      try description.runtime(startingAt: 0, target: target),
      try description.runtime(startingAt: 0, target: target)
    )

    var askedOnce: [Bool] = []
    var askedTwice: [Bool] = []
    for frame in 1...frames {
      let seconds = Float(frame) * frameSeconds
      _ = once.evaluate(target: target, at: seconds)
      askedOnce.append(once.isAnimating(at: seconds))
      _ = twice.evaluate(target: target, at: seconds)
      _ = twice.evaluate(target: target, at: seconds)
      askedTwice.append(twice.isAnimating(at: seconds))
    }

    #expect(askedTwice == askedOnce)
  }

  /// A spring at rest keeps its value in the first frame towards a target that is no number.
  @Test(arguments: [Float.nan, .infinity, -.infinity])
  func aFrameReadTwiceHasTheSameValue(nonFinite: Float) throws {
    let frameSeconds: Float = 0.015625
    let runtime = try SpringDescription().runtime(startingAt: 1, target: 1)

    for (frame, target) in [1, nonFinite, nonFinite, 2, 2, nonFinite, 1].enumerated() {
      let seconds = Float(frame + 1) * frameSeconds
      let position = runtime.evaluate(target: target, at: seconds)
      let samePosition = runtime.evaluate(target: target, at: seconds)

      #expect(samePosition.bitPattern == position.bitPattern, "frame \(frame) towards \(target)")
    }
  }

  struct UnstableSpring: Sendable {
    let stiffness: Float
    let damping: Float
    /// A frame so long, or a damping so large, that its sub-steps diverge.
    let frameSeconds: Float
  }

  private static let springsAndroidXLoses = [
    UnstableSpring(stiffness: 100, damping: 1e18, frameSeconds: 0.016),
    UnstableSpring(stiffness: 1, damping: 200, frameSeconds: 1.44),
    UnstableSpring(stiffness: 1e18, damping: 1e18, frameSeconds: 1),
  ]

  @Test(arguments: springsAndroidXLoses)
  func aSpringThatAndroidXLosesFollowsTheExactSolution(spring: UnstableSpring) throws {
    let frames = 3
    let frequency = Double(spring.stiffness).squareRoot()
    let dampingRatio = Double(spring.damping) / (2 * frequency)
    let runtime = try SpringDescription(stiffness: spring.stiffness, damping: spring.damping)
      .runtime(startingAt: 0, target: 1)

    for frame in 1...frames {
      let seconds = Float(frame) * spring.frameSeconds
      let position = runtime.evaluate(target: 1, at: seconds)

      let exact = Self.exactPosition(
        at: Double(seconds), frequency: frequency, dampingRatio: dampingRatio)
      #expect(
        abs(Double(position) - exact) < Self.exactSolutionTolerance,
        "at \(seconds) s: \(position), exactly \(exact)")
    }
  }

  /// It would swing for ever; nothing tells where it is after a minute without a frame, so its
  /// target is our choice.
  @Test func anUndampedSpringIsOnItsTargetAfterAMinutesPause() throws {
    let (pauseSeconds, frameSeconds): (Float, Float) = (60, 0.016)
    let runtime = try SpringDescription(damping: 0).runtime(startingAt: 0, target: 1)

    let afterPause = runtime.evaluate(target: 1, at: pauseSeconds)
    let nextPosition = runtime.evaluate(target: 1, at: pauseSeconds + frameSeconds)

    #expect(afterPause == 1)
    #expect(nextPosition == 1)
    #expect(!runtime.isAnimating(at: pauseSeconds + frameSeconds))
  }

  /// A frame's only sub-step is too long for this damping: it would leave it farther away each time.
  @Test func aSpringWithNextToNoStiffnessDoesNotRunAway() throws {
    let (frames, frameSeconds): (Int, Float) = (20_000, 0.016)
    let runtime = try SpringDescription(stiffness: 1e-10, damping: 125.5)
      .runtime(startingAt: 0, target: 1)

    let positions = (1...frames).map { runtime.evaluate(target: 1, at: Float($0) * frameSeconds) }

    #expect(positions.allSatisfy { (0...1).contains($0) })
    #expect(try #require(positions.last) > 0)
  }

  /// Rounded positions would leave it short of its target, asking for frames for ever.
  @Test(arguments: [20, 200, 1400] as [Float])
  func aSpringWithAFarTargetComesToRestOnIt(stiffness: Float) throws {
    let (frames, frameSeconds, target): (Int, Float, Float) = (375, 0.016, 4000)
    let runtime = try SpringDescription(
      stiffness: stiffness, damping: SpringDescription.damping(stiffness: stiffness, ratio: 1)
    ).runtime(startingAt: 0, target: target)

    var position: Float = 0
    for frame in 1...frames {
      position = runtime.evaluate(target: target, at: Float(frame) * frameSeconds)
    }

    #expect(position == target)
    #expect(!runtime.isAnimating(at: Float(frames) * frameSeconds))
  }

  struct StoppingSpring: Sendable {
    let stiffness: Float
    let damping: Float
    var stopThreshold: Float = 0.3
    let start: Float
    let target: Float
    let frameSeconds: Float
    /// The first frame in which the spring's equation leaves it less energy than its threshold.
    let stopFrame: Int
  }

  /// Far from zero a frame moves a spring by little more than the distance between two `Float`s; near
  /// the end of a nearly undamped one its velocity changes by less than that.
  @Test(arguments: [
    StoppingSpring(
      stiffness: 4, damping: 150, start: 2000, target: 2000.35, frameSeconds: 0.016, stopFrame: 362),
    StoppingSpring(
      stiffness: 1, damping: 80, start: 2000, target: 2000.35, frameSeconds: 0.033, stopFrame: 375),
    StoppingSpring(
      stiffness: 0.1, damping: 15, start: 300, target: 300.302, frameSeconds: 0.008, stopFrame: 138),
    StoppingSpring(
      stiffness: 100, damping: 0.1, start: 3000, target: 3000.32, frameSeconds: 0.016,
      stopFrame: 85),
    StoppingSpring(
      stiffness: 0.5, damping: 0.1, start: 100, target: 100.3, frameSeconds: 0.008, stopFrame: 11),
    StoppingSpring(
      stiffness: 0.1, damping: 1e-7, stopThreshold: 0.5, start: 0, target: 0.5000001,
      frameSeconds: 0.008, stopFrame: 609),
    StoppingSpring(
      stiffness: 0.1, damping: 0.00002, stopThreshold: 1, start: 0, target: 1.0001,
      frameSeconds: 1 / 64, stopFrame: 701),
  ])
  func aSpringStopsWhenItsEquationSays(spring: StoppingSpring) throws {
    let (toleratedFrames, playedFrames) = (2, 800)
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: spring.damping, stopThreshold: spring.stopThreshold
    ).runtime(startingAt: spring.start, target: spring.target)

    let firstFrameAtRest = try #require(
      (1...playedFrames).first { frame in
        let seconds = Float(frame) * spring.frameSeconds
        let position = runtime.evaluate(target: spring.target, at: seconds)
        return position == spring.target && !runtime.isAnimating(at: seconds)
      })

    // The frame that brings it to its target asks for one more.
    let stopFrame = firstFrameAtRest - 1
    #expect(abs(stopFrame - spring.stopFrame) <= toleratedFrames, "frame \(stopFrame)")
  }

  /// A spring whose move, or whose distance left, is far smaller than the way it has to go.
  struct FaintSpring: Sendable {
    let stiffness: Float
    let damping: Float
    let start: Float
    let target: Float
    let frameSeconds: Float
    let playedFrames: Int
    /// By the equation, with `r = k / c` and the way `w`: `w * r * (t - (1 - exp(-c * t)) / c)` from
    /// the start while `r * t` is small, `w * exp(-r * t)` before the target after a long time.
    let position: Double
  }

  @Test(arguments: [
    FaintSpring(
      stiffness: 1e-16, damping: 1, start: 0, target: 1e18, frameSeconds: 1 / 64, playedFrames: 64,
      position: 36.788),
    FaintSpring(
      stiffness: 1e-16, damping: 1, start: 0, target: 1e18, frameSeconds: 1 / 64, playedFrames: 640,
      position: 900.005),
    FaintSpring(
      stiffness: 1, damping: 1e18, start: 0, target: 1e18, frameSeconds: 1 / 64, playedFrames: 640,
      position: 10),
    FaintSpring(
      stiffness: 1, damping: 1000, start: 1e18, target: 0, frameSeconds: 40_000, playedFrames: 1,
      position: 4.248),
  ])
  func aSpringLosesNoMoveBesideTheWayItHasToGo(spring: FaintSpring) throws {
    let runtime = try SpringDescription(stiffness: spring.stiffness, damping: spring.damping)
      .runtime(startingAt: spring.start, target: spring.target)

    var shown = spring.start
    for frame in 1...spring.playedFrames {
      shown = runtime.evaluate(target: spring.target, at: Float(frame) * spring.frameSeconds)
    }

    #expect(abs(Double(shown) / spring.position - 1) < 0.001, "\(shown)")
  }

  /// After ten seconds all but a trace of its way is behind it. AndroidX's values.
  @Test func aSpringKeepsTheTraceOfAHugeWay() throws {
    let floatRounding: Float = 0.001
    let runtime = try SpringDescription(stiffness: 100, damping: 15)
      .runtime(startingAt: 1e35, target: 0)

    Self.expect(
      runtime,
      follows: [
        SpringFrame(10, target: 0, -388.49136), SpringFrame(10.016, target: 0, -379.23035),
      ], tolerance: floatRounding)
  }

  /// A frame of it is a single step: by the equation when the damping is huge, else a sub-step.
  struct SingleStepSpring: Sendable {
    let damping: Float
    let boundaryMode: NativeSwiftSpringBoundaryMode
  }

  /// A spring that is no longer finite takes its next target, the rule of AndroidX CL 4474215.
  @Test(
    arguments: [
      SingleStepSpring(damping: 200, boundaryMode: .upper),
      SingleStepSpring(damping: 200, boundaryMode: .lower),
      SingleStepSpring(damping: 200, boundaryMode: .none),
      SingleStepSpring(damping: 1, boundaryMode: .none),
    ], [Float.infinity, -.infinity])
  func aSpringTowardsInfinitySettlesOnTheNextFiniteTarget(
    spring: SingleStepSpring, infinity: Float
  ) throws {
    let runtime = try SpringDescription(
      stiffness: 1, damping: spring.damping, boundaryMode: spring.boundaryMode
    ).runtime(startingAt: 0.25)

    _ = runtime.evaluate(target: infinity, at: 1 / 64)
    let towardsInfinity = runtime.evaluate(target: infinity, at: 2 / 64)
    let asksForFrames = runtime.isAnimating(at: 2 / 64)
    let next = runtime.evaluate(target: 0.5, at: 3 / 64)

    #expect(towardsInfinity.isNaN, "\(towardsInfinity)")
    #expect(!asksForFrames)
    #expect(next == 0.5, "\(next)")
    #expect(!runtime.isAnimating(at: 3 / 64))
  }
}
