import Foundation
import Testing

@testable import RcNativePlayerCore

/// When and where a spring stops, and what a new target does to it then. Expected values: printed by
/// AndroidX 81a15b38f0c7, `FloatExpression` and `SpringStopEngine`.
extension NativeSwiftAnimationResolutionTests {
  /// Frames at one interval towards one target, which the first of them reads.
  struct SpringLeg: Sendable {
    let target: Float
    let frameSeconds: Float
    /// The values in the frames after which the spring needs another one.
    let moving: [Float]
    /// The frames after those: the spring is on the target. Only the one that brings it there needs
    /// another frame, which uses up what is left of the velocity.
    let restingFrames: Int

    init(
      target: Float, every frameSeconds: Float, moving: [Float] = [], restingFrames: Int = 0
    ) {
      (self.target, self.frameSeconds) = (target, frameSeconds)
      (self.moving, self.restingFrames) = (moving, restingFrames)
    }
  }

  struct RetargetedSpring: Sendable {
    let stiffness: Float
    let damping: Float
    let stopThreshold: Float
    let boundaryMode: NativeSwiftSpringBoundaryMode
    /// The first target, where the spring rests at 0 s.
    let start: Float
    let legs: [SpringLeg]
  }

  /// Expects the spring at `tolerance` from its frames' values, and at rest within its boundaries.
  static func expectFrames(
    of spring: RetargetedSpring, within tolerance: Float = printedTolerance,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: spring.damping, stopThreshold: spring.stopThreshold,
      boundaryMode: spring.boundaryMode
    ).runtime(startingAt: spring.start)
    var legStartSeconds: Float = 0
    var lastExpected = spring.start

    for leg in spring.legs {
      let lowest: Float = spring.boundaryMode.includesLower ? 0 : -.infinity
      let highest: Float = spring.boundaryMode.includesUpper ? 1 : .infinity
      let rest = min(max(leg.target, lowest), highest)
      let frames = leg.moving.count + leg.restingFrames
      for frame in 1...frames {
        let seconds = legStartSeconds + Float(frame) * leg.frameSeconds
        let isMoving = frame <= leg.moving.count
        let expected = isMoving ? leg.moving[frame - 1] : rest
        let isLanding = !isMoving && expected != lastExpected
        lastExpected = expected

        expect(
          runtime, follows: [SpringFrame(seconds, target: leg.target, expected)],
          tolerance: tolerance, sourceLocation: sourceLocation)
        #expect(
          runtime.isAnimating(at: seconds) == (isMoving || isLanding),
          "another frame after \(seconds) s, towards \(leg.target)",
          sourceLocation: sourceLocation)
      }
      legStartSeconds += Float(frames) * leg.frameSeconds
    }
  }

  // MARK: Pauses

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

  // MARK: Targets beyond the boundary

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

  // MARK: Too few sub-steps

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

  /// It would swing for ever; nothing tells where it is after a minute without a frame.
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

  /// A slow spring that meets no boundary while it is played.
  struct SlowSpring: Sendable {
    let boundaryMode: NativeSwiftSpringBoundaryMode
    let start: Float
    let target: Float
    let frameSeconds: [Float]
    let playedSeconds: Float
  }

  @Test(arguments: [
    SlowSpring(
      boundaryMode: .none, start: 1048, target: 1024, frameSeconds: [1 / 128], playedSeconds: 8),
    SlowSpring(
      boundaryMode: .lower, start: 1048, target: 1024, frameSeconds: [1 / 128], playedSeconds: 8),
    SlowSpring(
      boundaryMode: .none, start: 1048, target: 1024, frameSeconds: [1 / 256, 1 / 128],
      playedSeconds: 8),
    SlowSpring(
      boundaryMode: .none, start: 1048, target: 1024, frameSeconds: [0.007, 0.009],
      playedSeconds: 8),
    SlowSpring(
      boundaryMode: .upper, start: 1, target: 0.98, frameSeconds: [1 / 128], playedSeconds: 128),
    SlowSpring(
      boundaryMode: .lower, start: 0, target: 0.02, frameSeconds: [1 / 128], playedSeconds: 128),
    // Its target lies beyond the boundary, which it is too slow to reach.
    SlowSpring(
      boundaryMode: .upper, start: 0.99, target: 1.01, frameSeconds: [1 / 128], playedSeconds: 128),
  ])
  func aSlowSpringMovesAsItsEquationSaysInShortFrames(spring: SlowSpring) throws {
    let (stiffness, damping): (Float, Float) = (0.02, 200)
    let distance = Double(spring.target - spring.start)
    let runtime = try SpringDescription(
      stiffness: stiffness, damping: damping, boundaryMode: spring.boundaryMode
    ).runtime(startingAt: spring.start)

    var (seconds, frame, position): (Float, Int, Float) = (0, 0, spring.start)
    while seconds < spring.playedSeconds {
      seconds += spring.frameSeconds[frame % spring.frameSeconds.count]
      frame += 1
      position = runtime.evaluate(target: spring.target, at: seconds)
    }

    let frequency = Double(stiffness).squareRoot()
    let travelled = Self.exactPosition(
      at: Double(seconds), frequency: frequency,
      dampingRatio: Double(damping) / (2 * frequency))
    let farthestError = max(Double(spring.start.ulp), abs(distance) * 1e-5)
    #expect(
      abs(Double(position - spring.start) - distance * travelled) <= farthestError, "\(position)")
  }

  /// A frame moves it by less than the distance between two `Float`s near 4096. A frame of 8 ms alone
  /// has sub-steps short enough for this damping, one of 16 ms has not.
  @Test(
    arguments: [[0.016], [0.024], [0.016, 0.008], [0.008, 0.016], [1 / 60, 1 / 120]] as [[Float]])
  func aSlowSpringFarFromZeroMovesAlikeWhateverItsFrames(frameSeconds: [Float]) throws {
    let playedSeconds: Float = 9.6
    let (stiffness, damping, start, target): (Float, Float, Float, Float) = (1, 200, 4096, 4097)
    let runtime = try SpringDescription(stiffness: stiffness, damping: damping)
      .runtime(startingAt: start, target: target)

    var (seconds, frame, position): (Float, Int, Float) = (0, 0, start)
    while seconds < playedSeconds {
      seconds += frameSeconds[frame % frameSeconds.count]
      frame += 1
      position = runtime.evaluate(target: target, at: seconds)
    }

    let frequency = Double(stiffness).squareRoot()
    let travelled = Self.exactPosition(
      at: Double(seconds), frequency: frequency,
      dampingRatio: Double(damping) / (2 * frequency))
    #expect(
      abs(Double(position - start) - travelled) < Self.exactSolutionTolerance, "\(position)")
  }

  /// With this damping the acceleration in the middle of a sub-step of 1/64 s is exactly zero.
  @Test func aSpringOnTheEdgeOfItsSubStepsReachesItsTarget() throws {
    // Powers of two, so that every frame has exactly this length.
    let (frameSeconds, shownSeconds, playedSeconds): (Float, Int, Int) = (1 / 64, 128, 1024)
    let (stiffness, damping, stopThreshold): (Float, Float, Float) = (1, 128 - 1 / 128, 0.001)
    let runtime = try SpringDescription(
      stiffness: stiffness, damping: damping, stopThreshold: stopThreshold
    ).runtime(startingAt: 0, target: 1)
    let framesPerSecond = Int(1 / frameSeconds)

    var shown: Float = 0
    for frame in 1...(playedSeconds * framesPerSecond) {
      let position = runtime.evaluate(target: 1, at: Float(frame) * frameSeconds)
      if frame == shownSeconds * framesPerSecond { shown = position }
    }

    let frequency = Double(stiffness).squareRoot()
    let expected = Self.exactPosition(
      at: Double(shownSeconds), frequency: frequency,
      dampingRatio: Double(damping) / (2 * frequency))
    #expect(abs(Double(shown) - expected) < Self.exactSolutionTolerance, "\(shown)")
    #expect(!runtime.isAnimating(at: Float(playedSeconds)))
  }

  /// A spring that starts beyond a boundary, which stands before its start and not before its target.
  struct ReturningSpring: Sendable, CustomTestStringConvertible {
    let boundaryMode: NativeSwiftSpringBoundaryMode
    let start: Float
    let target: Float
    /// The place within the boundaries it goes on from, and where it comes to rest.
    let firstPlace: Double
    let rest: Float

    var testDescription: String { "\(boundaryMode): \(start) to \(target)" }
  }

  /// The first frame puts it on its boundary, or mirrors it there if the other one is before its
  /// target; from then on its slow part is `exp(-k / c * t)`.
  @Test(arguments: [
    ReturningSpring(boundaryMode: .upper, start: 1.2, target: 0.75, firstPlace: 1, rest: 0.75),
    ReturningSpring(boundaryMode: .lower, start: -0.2, target: 0.25, firstPlace: 0, rest: 0.25),
    ReturningSpring(
      boundaryMode: .lowerAndUpper, start: 1.2, target: -0.2, firstPlace: 0.8, rest: 0),
    ReturningSpring(
      boundaryMode: .lowerAndUpper, start: -0.2, target: 1.2, firstPlace: 0.2, rest: 1),
    ReturningSpring(boundaryMode: .lowerAndUpper, start: 1.2, target: 1, firstPlace: 1, rest: 1),
  ])
  func aSlowSpringReturnsFromBeyondItsBoundary(spring: ReturningSpring) throws {
    let (frameSeconds, shownFrames, allFrames): (Float, Int, Int) = (0.016, 600, 6000)
    let (stiffness, damping): (Float, Float) = (100, 1000)
    let runtime = try SpringDescription(
      stiffness: stiffness, damping: damping, boundaryMode: spring.boundaryMode
    ).runtime(startingAt: spring.start, target: spring.target)

    func position(after frames: ClosedRange<Int>) -> Float {
      frames.reduce(spring.start) { _, frame in
        runtime.evaluate(target: spring.target, at: Float(frame) * frameSeconds)
      }
    }
    let shown = position(after: 1...shownFrames)
    let atTheEnd = position(after: (shownFrames + 1)...allFrames)

    let seconds = Double(frameSeconds) * Double(shownFrames - 1)
    let left = exp(-Double(stiffness / damping) * seconds)
    let expected = Double(spring.target) + (spring.firstPlace - Double(spring.target)) * left
    #expect(abs(Double(shown) - expected) < Self.exactSolutionTolerance)
    #expect(atTheEnd == spring.rest)
    #expect(!runtime.isAnimating(at: Float(allFrames) * frameSeconds))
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

  /// A long frame, then a copy: a short frame moves both alike.
  @Test func aCopyOfASlowSpringGoesOnAsTheSpringDoes() throws {
    let (longFrame, shortFrame): (Float, Float) = (0.016, 0.008)
    let runtime = try SpringDescription(stiffness: 1, damping: 200)
      .runtime(startingAt: 0, target: 1)
    _ = runtime.evaluate(target: 1, at: longFrame)
    let copy = runtime.detachedCopy()

    let position = copy.evaluate(target: 1, at: longFrame + shortFrame)

    #expect(position == runtime.evaluate(target: 1, at: longFrame + shortFrame))
  }

  /// It stood on its boundary when that became its target.
  @Test func aSlowSpringLeavesItsBoundaryAsAFreshOneDoes() throws {
    // Powers of two, so that both springs get frames of exactly one length.
    let (longFrame, shortFrame): (Float, Float) = (1 / 64, 1 / 128)
    let description = SpringDescription(stiffness: 1, damping: 200, boundaryMode: .upper)
    let returned = try description.runtime(startingAt: 1.2, target: 0.75)
    let atBoundary = returned.evaluate(target: 0.75, at: longFrame)
    _ = returned.evaluate(target: 1, at: 2 * longFrame)
    let fresh = try description.runtime(startingAt: 1, target: -1000)

    _ = returned.evaluate(target: -1000, at: 3 * longFrame)
    let position = returned.evaluate(target: -1000, at: 3 * longFrame + shortFrame)

    #expect(atBoundary == 1)
    #expect(position == fresh.evaluate(target: -1000, at: shortFrame))
  }

  /// Its boundary keeps it from its target for ever.
  @Test func aSlowSpringOnItsBoundaryNeedsNoFrame() throws {
    let frameSeconds: Float = 0.016
    let runtime = try SpringDescription(stiffness: 100, damping: 1000, boundaryMode: .upper)
      .runtime(startingAt: 1, target: 1.5)

    let position = runtime.evaluate(target: 1.5, at: frameSeconds)

    #expect(position == 1)
    #expect(!runtime.isAnimating(at: frameSeconds))
  }

  // MARK: A new target

  /// The first target is reached with a velocity too small to see, which the next one adds up with.
  @Test func aNewTargetTakesAlongTheVelocityLeftAtTheLastOne() throws {
    let spring = RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.125, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(target: 1, every: 5.5, moving: [0], restingFrames: 1),
        SpringLeg(target: 1.125, every: 0.016, moving: [1], restingFrames: 1),
      ])

    try Self.expectFrames(of: spring)
  }

  // MARK: Any spring

  /// Stiffness, damping, threshold, targets and frames drawn at random; kept when the path does not
  /// depend on the frame interval.
  private static let pseudoRandomSprings = [
    RetargetedSpring(
      stiffness: 873, damping: 24.5, stopThreshold: 0.2, boundaryMode: .none, start: 0.47,
      legs: [
        SpringLeg(target: 0.08, every: 0.016, moving: [0.47, 0.432302, 0.342905, 0.234793]),
        SpringLeg(target: 0.27, every: 0.1, restingFrames: 4),
        SpringLeg(target: 0.39, every: 0.016, restingFrames: 4),
      ]),
    RetargetedSpring(
      stiffness: 117, damping: 27.1, stopThreshold: 0.4, boundaryMode: .none, start: 0.65,
      legs: [
        SpringLeg(target: 1.02, every: 0.1, restingFrames: 3),
        SpringLeg(target: 0.98, every: 0.016, restingFrames: 3),
        SpringLeg(target: 0.34, every: 0.016, moving: [0.98, 0.9717, 0.951014]),
      ]),
    RetargetedSpring(
      stiffness: 73, damping: 2.5, stopThreshold: 0.1, boundaryMode: .none, start: 0.12,
      legs: [
        SpringLeg(target: 0.51, every: 0.008, moving: [0.12, 0.120904, 0.123589, 0.128008]),
        SpringLeg(target: -0.1, every: 0.008, moving: [0.132691, 0.136205, 0.138558]),
        SpringLeg(
          target: 0.97, every: 0.1, moving: [0.419212, 0.972397, 1.401762, 1.47385, 1.223897]),
      ]),
    RetargetedSpring(
      stiffness: 315, damping: 44.9, stopThreshold: 0.4, boundaryMode: .none, start: 0.39,
      legs: [
        SpringLeg(target: 1.08, every: 0.033, moving: [0.39, 0.464429, 0.588438, 0.702156]),
        SpringLeg(target: 0.09, every: 0.008, moving: [0.717596, 0.717774, 0.707291, 0.689538]),
        SpringLeg(target: 0.58, every: 0.05, restingFrames: 4),
      ]),
    RetargetedSpring(
      stiffness: 998, damping: 64.2, stopThreshold: 0.1, boundaryMode: .none, start: 0.03,
      legs: [
        SpringLeg(target: 0.92, every: 0.05, moving: [0.03, 0.442922, 0.756416], restingFrames: 2),
        SpringLeg(target: 0.23, every: 0.1, moving: [0.92, 0.356878], restingFrames: 1),
        SpringLeg(target: 0.92, every: 0.1, moving: [0.23, 0.793282], restingFrames: 1),
      ]),
    RetargetedSpring(
      stiffness: 290, damping: 30.8, stopThreshold: 0.5, boundaryMode: .none, start: 0.86,
      legs: [
        SpringLeg(target: 0.99, every: 0.016, restingFrames: 4),
        SpringLeg(target: 0.03, every: 0.016, moving: [0.99, 0.959782, 0.887177, 0.7929]),
        SpringLeg(target: 0.8, every: 0.1, restingFrames: 3),
      ]),
    RetargetedSpring(
      stiffness: 1802, damping: 109, stopThreshold: 0.001, boundaryMode: .none, start: 0.09,
      legs: [
        SpringLeg(target: 0.5, every: 0.016, moving: [0.09, 0.145194, 0.229477]),
        SpringLeg(target: -0.17, every: 0.008, moving: [0.238329, 0.210925, 0.170438]),
        SpringLeg(
          target: 0.13, every: 0.008, moving: [0.140625, 0.127342, 0.121987, 0.120357, 0.120409]),
      ]),
    RetargetedSpring(
      stiffness: 37, damping: 7.1, stopThreshold: 0.05, boundaryMode: .none, start: 0.42,
      legs: [
        SpringLeg(target: 0.04, every: 0.008, moving: [0.42, 0.41956, 0.41827]),
        SpringLeg(target: 0.03, every: 0.05, moving: [0.393596, 0.348207, 0.2918]),
        SpringLeg(target: 0.31, every: 0.016, moving: [0.274004, 0.25844, 0.245009, 0.233601]),
      ]),
    RetargetedSpring(
      stiffness: 470, damping: 15.5, stopThreshold: 0.3, boundaryMode: .lower, start: 0.32,
      legs: [
        SpringLeg(target: 0.31, every: 0.008, restingFrames: 3),
        SpringLeg(target: 0.7, every: 0.05, moving: [0.31, 0.473768], restingFrames: 1),
        SpringLeg(target: 0.68, every: 0.033, restingFrames: 5),
      ]),
    RetargetedSpring(
      stiffness: 329, damping: 29.6, stopThreshold: 0.3, boundaryMode: .lower, start: 0.44,
      legs: [
        SpringLeg(
          target: 1.06, every: 0.016, moving: [0.44, 0.462259, 0.51593, 0.585592, 0.660574]),
        SpringLeg(target: 0.45, every: 0.1, restingFrames: 4),
        SpringLeg(target: 0.21, every: 0.1, restingFrames: 3),
      ]),
    RetargetedSpring(
      stiffness: 114, damping: 19, stopThreshold: 0.5, boundaryMode: .upper, start: 0.4,
      legs: [
        SpringLeg(target: 0.96, every: 0.016, moving: [0.4, 0.407375, 0.426685]),
        SpringLeg(
          target: 0.99, every: 0.016, moving: [0.454713, 0.488829, 0.526581], restingFrames: 2),
        SpringLeg(
          target: -0.04, every: 0.008, moving: [0.99, 0.974818, 0.954913, 0.931087, 0.904053]),
      ]),
    RetargetedSpring(
      stiffness: 39, damping: 13, stopThreshold: 0.4, boundaryMode: .upper, start: 0.26,
      legs: [
        SpringLeg(target: 0.07, every: 0.016, restingFrames: 3),
        SpringLeg(target: -0.08, every: 0.008, restingFrames: 3),
        SpringLeg(target: 0.77, every: 0.05, moving: [-0.08, -0.046554, 0.028956, 0.121064]),
      ]),
    RetargetedSpring(
      stiffness: 606, damping: 54.6, stopThreshold: 0.1, boundaryMode: .upper, start: 0.71,
      legs: [
        SpringLeg(target: -0.09, every: 0.008, moving: [0.71, 0.696582, 0.663287]),
        SpringLeg(target: 0.32, every: 0.008, moving: [0.625064, 0.590812, 0.560199]),
        SpringLeg(target: 0.8, every: 0.008, moving: [0.540946, 0.536614, 0.54206]),
      ]),
    RetargetedSpring(
      stiffness: 260, damping: 23.1, stopThreshold: 0.05, boundaryMode: .upper, start: 0.19,
      legs: [
        SpringLeg(target: 0.24, every: 0.033, restingFrames: 4),
        SpringLeg(target: 0.24, every: 0.008, restingFrames: 4),
        SpringLeg(target: 0.45, every: 0.008, moving: [0.24, 0.24164, 0.246163]),
      ]),
    RetargetedSpring(
      stiffness: 41, damping: 8, stopThreshold: 0.01, boundaryMode: .upper, start: 0.29,
      legs: [
        SpringLeg(target: 0.74, every: 0.016, moving: [0.29, 0.292258, 0.298652]),
        SpringLeg(target: 0.59, every: 0.05, moving: [0.33261, 0.376929, 0.424482, 0.47022]),
        SpringLeg(
          target: -0.04, every: 0.1, moving: [0.447433, 0.304248, 0.146011, 0.024166, -0.048091]),
      ]),
    RetargetedSpring(
      stiffness: 848, damping: 59.3, stopThreshold: 0.2, boundaryMode: .lowerAndUpper, start: 0.47,
      legs: [
        SpringLeg(target: 0.92, every: 0.1, moving: [0.47], restingFrames: 2),
        SpringLeg(target: 0.16, every: 0.033, moving: [0.92, 0.731712, 0.489753]),
        SpringLeg(target: 0.67, every: 0.05, restingFrames: 3),
      ]),
  ]

  @Test(arguments: pseudoRandomSprings)
  func anySpringTakesAndroidXsFrames(spring: RetargetedSpring) throws {
    try Self.expectFrames(of: spring)
  }
}
