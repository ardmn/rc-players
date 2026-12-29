import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs whose target is beyond their boundary. Expected values: the spring's equation solved
/// exactly from bounce to bounce, where a bounce turns the velocity around and adds none.
extension NativeSwiftAnimationResolutionTests {
  /// Of stiffness 1600, from 0 towards 1.2 with a boundary at 1.
  private static func heldSpring(
    damping: Float, stopThreshold: Float = 0.001
  ) throws -> NativeSwiftFloatAnimationRuntime {
    try SpringDescription(
      stiffness: 1600, damping: damping, stopThreshold: stopThreshold, boundaryMode: .upper
    ).runtime(startingAt: 0, target: heldTarget)
  }
  private static let heldTarget: Float = 1.2
  private static let boundary: Float = 1

  @Test(arguments: [Float(3), 4, 5, 6, 60])
  func aHeldSpringRestsAtItsBoundaryAfterAPause(pauseSeconds: Float) throws {
    let runtime = try Self.heldSpring(damping: 16)

    let position = runtime.evaluate(target: Self.heldTarget, at: pauseSeconds)

    #expect(position == Self.boundary)
  }

  @Test func aHeldSpringAtRestNeedsNoFrameAndStays() throws {
    let runtime = try Self.heldSpring(damping: 16)
    let (restSeconds, nextSeconds, muchLater): (Float, Float, Float) = (3, 3.016, 30)
    _ = runtime.evaluate(target: Self.heldTarget, at: restSeconds)

    let next = runtime.evaluate(target: Self.heldTarget, at: nextSeconds)
    let needsAnotherFrame = runtime.isAnimating(at: nextSeconds)
    let later = runtime.evaluate(target: Self.heldTarget, at: muchLater)

    #expect(next == Self.boundary)
    #expect(!needsAnotherFrame)
    #expect(later == Self.boundary)
  }

  /// Frame after frame the bounces die away, as they do in one long frame.
  @Test(arguments: [Float(0.008), 0.016, 0.1])
  func aHeldSpringComesToRestAtItsBoundary(frameSeconds: Float) throws {
    let runtime = try Self.heldSpring(damping: 16)
    let secondsToRest: Float = 2

    var seconds: Float = 0
    while seconds < secondsToRest {
      seconds += frameSeconds
      _ = runtime.evaluate(target: Self.heldTarget, at: seconds)
    }

    #expect(runtime.evaluate(target: Self.heldTarget, at: seconds) == Self.boundary)
    #expect(!runtime.isAnimating(at: seconds))
  }

  /// It started from rest at 0, so no bounce can throw it farther from its target than that.
  @Test(arguments: [Float(0), 0.2], [Float(0.016), 0.1, 1, 3])
  func aBounceAddsNoEnergy(damping: Float, frameSeconds: Float) throws {
    let (runtime, frames) = (try Self.heldSpring(damping: damping), 200)

    let positions = (1...frames).map {
      runtime.evaluate(target: Self.heldTarget, at: Float($0) * frameSeconds)
    }

    let lowest = try #require(positions.min())
    let highest = try #require(positions.max())
    #expect(lowest >= 0)
    #expect(highest <= Self.boundary)
  }

  @Test func aHeldSpringLeavesItsBoundaryForANewTarget() throws {
    let (held, resting) = (
      try Self.heldSpring(damping: 16),
      try SpringDescription(stiffness: 1600, damping: 16, boundaryMode: .upper)
        .runtime(startingAt: Self.boundary)
    )
    let (restSeconds, frameSeconds, target): (Float, Float, Float) = (3, 0.016, 0.5)
    _ = held.evaluate(target: Self.heldTarget, at: restSeconds)
    _ = resting.evaluate(target: Self.boundary, at: restSeconds)

    for frame in 1...20 {
      let seconds = restSeconds + Float(frame) * frameSeconds
      #expect(
        held.evaluate(target: target, at: seconds)
          == resting.evaluate(target: target, at: seconds), "frame \(frame)")
    }
  }

  // MARK: Against the equation

  /// The expected values have six digits.
  private static let digitsTolerance: Float = 0.000_01
  /// A leg whose target is between the boundaries is taken in sub-steps, and the next one starts
  /// where it ends.
  private static let subStepTolerance: Float = 0.005

  private static let heldSprings = [
    RetargetedSpring(
      stiffness: 1400, damping: 74.833145, stopThreshold: 0.001, boundaryMode: .upper, start: 1,
      legs: [
        SpringLeg(target: 1.0001, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 1400, damping: 74.833145, stopThreshold: 0.001, boundaryMode: .lowerAndUpper,
      start: 1,
      legs: [
        SpringLeg(target: 1.0001, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 1400, damping: 74.833145, stopThreshold: 0.001, boundaryMode: .lower, start: 0,
      legs: [
        SpringLeg(target: -0.0001, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 144, damping: 20.4, stopThreshold: 0.3, boundaryMode: .lower, start: 0.02,
      legs: [
        SpringLeg(target: -0.12, every: 0.016, restingFrames: 3),
        SpringLeg(target: 0.24, every: 0.033, restingFrames: 5),
        SpringLeg(target: 0.39, every: 0.008, restingFrames: 4),
      ]),
    RetargetedSpring(
      stiffness: 57, damping: 8.5, stopThreshold: 0.01, boundaryMode: .lower, start: 0.07,
      legs: [
        SpringLeg(target: 0.25, every: 0.016, moving: [0.07, 0.071254, 0.074785, 0.080254]),
        SpringLeg(
          target: -0.11, every: 0.05, moving: [0.084302, 0.064659, 0.031779, 0.005604, 0.024945]),
        SpringLeg(
          target: 0.61, every: 0.1, moving: [0.15577, 0.378064, 0.55803, 0.653986, 0.678887]),
      ]),
    RetargetedSpring(
      stiffness: 65, damping: 16.5, stopThreshold: 0.1, boundaryMode: .lower, start: 0.73,
      legs: [
        SpringLeg(target: 1.18, every: 0.05, moving: [0.73, 0.757923, 0.81624, 0.881511]),
        SpringLeg(target: -0.1, every: 0.008, moving: [0.8892, 0.892084, 0.890747]),
        SpringLeg(
          target: 0.58, every: 0.05, moving: [0.857926, 0.8132, 0.768139, 0.727852, 0.694054]),
      ]),
    RetargetedSpring(
      stiffness: 308, damping: 16.1, stopThreshold: 0.1, boundaryMode: .lower, start: 0.85,
      legs: [
        SpringLeg(target: -0.09, every: 0.008, moving: [0.85, 0.841135, 0.816148, 0.777449]),
        SpringLeg(target: 0.16, every: 0.1, moving: [0.145222, 0.03643], restingFrames: 3),
        SpringLeg(target: -0.13, every: 0.1, moving: [0.16], restingFrames: 3),
      ]),
    RetargetedSpring(
      stiffness: 52, damping: 2.4, stopThreshold: 0.001, boundaryMode: .lower, start: 0.23,
      legs: [
        SpringLeg(
          target: 0.27, every: 0.1, moving: [0.23, 0.239213, 0.260087, 0.280895, 0.292441]),
        SpringLeg(target: -0.19, every: 0.1, moving: [0.185644, 0.059228, 0.188514, 0.12267]),
        SpringLeg(
          target: 0.92, every: 0.05, moving: [0.105022, 0.18813, 0.350529, 0.563574, 0.79572]),
      ]),
    RetargetedSpring(
      stiffness: 74, damping: 8, stopThreshold: 0.001, boundaryMode: .lower, start: 0.21,
      legs: [
        SpringLeg(
          target: -0.11, every: 0.016, moving: [0.21, 0.207099, 0.198916, 0.186233, 0.169814]),
        SpringLeg(target: 0.41, every: 0.008, moving: [0.161641, 0.155114, 0.150161]),
        SpringLeg(target: 0.85, every: 0.05, moving: [0.185282, 0.308629, 0.472597]),
      ]),
    RetargetedSpring(
      stiffness: 206, damping: 25.8, stopThreshold: 0.001, boundaryMode: .upper, start: 0.02,
      legs: [
        SpringLeg(target: 0.76, every: 0.05, moving: [0.02, 0.144494, 0.349534, 0.519859]),
        SpringLeg(target: 1.04, every: 0.1, moving: [0.824439, 0.983465, 0.994941]),
        SpringLeg(target: 0.65, every: 0.033, moving: [0.971049, 0.913254, 0.849556, 0.792783]),
      ]),
    RetargetedSpring(
      stiffness: 280, damping: 34.2, stopThreshold: 0.1, boundaryMode: .upper, start: 0.75,
      legs: [
        SpringLeg(target: 0.04, every: 0.1, moving: [0.75, 0.400625, 0.155402], restingFrames: 1),
        SpringLeg(
          target: 0.37, every: 0.05, moving: [0.04, 0.106259, 0.201868, 0.27247], restingFrames: 1),
        SpringLeg(
          target: 1.17, every: 0.05, moving: [0.37, 0.533016, 0.764469, 0.934913], restingFrames: 1),
      ]),
    RetargetedSpring(
      stiffness: 49, damping: 5.1, stopThreshold: 0.01, boundaryMode: .upper, start: 0.9,
      legs: [
        SpringLeg(target: 1.06, every: 0.05, moving: [0.9, 0.908927, 0.932015, 0.963604, 0.9984]),
        SpringLeg(target: 0.49, every: 0.016, moving: [0.989517, 0.972504, 0.951019]),
        SpringLeg(target: 0.55, every: 0.008, moving: [0.938882, 0.926035, 0.912547]),
      ]),
    RetargetedSpring(
      stiffness: 125, damping: 11.1, stopThreshold: 0.5, boundaryMode: .lowerAndUpper, start: 0.36,
      legs: [
        SpringLeg(target: -0.11, every: 0.008, restingFrames: 4),
        SpringLeg(target: 0.67, every: 0.008, moving: [0, 0.002601, 0.010086, 0.021984]),
        SpringLeg(target: 0.25, every: 0.008, restingFrames: 3),
      ]),
    RetargetedSpring(
      stiffness: 668, damping: 42.5, stopThreshold: 0.05, boundaryMode: .lowerAndUpper, start: 0.57,
      legs: [
        SpringLeg(target: 0.06, every: 0.008, moving: [0.57, 0.560269, 0.535277]),
        SpringLeg(target: -0.06, every: 0.1, moving: [0.018201], restingFrames: 4),
        SpringLeg(target: 0.24, every: 0.05, moving: [0, 0.098114, 0.195952], restingFrames: 1),
      ]),
    RetargetedSpring(
      stiffness: 1025, damping: 41.6, stopThreshold: 0.05, boundaryMode: .lowerAndUpper,
      start: 0.84,
      legs: [
        SpringLeg(
          target: 1.15, every: 0.008, moving: [0.84, 0.849079, 0.872289, 0.90434, 0.940951]),
        SpringLeg(
          target: 0.12, every: 0.008, moving: [0.948633, 0.908154, 0.835394, 0.743529, 0.643066]),
        SpringLeg(
          target: 0.4, every: 0.033, moving: [0.370651, 0.317889, 0.350031], restingFrames: 1),
      ]),
    RetargetedSpring(
      stiffness: 49, damping: 13.7, stopThreshold: 0.5, boundaryMode: .lowerAndUpper, start: 0.82,
      legs: [
        SpringLeg(target: 0.37, every: 0.016, restingFrames: 5),
        SpringLeg(target: -0.13, every: 0.008, restingFrames: 5),
        SpringLeg(target: 0.55, every: 0.1, moving: [0, 0.086366], restingFrames: 2),
      ]),
    RetargetedSpring(
      stiffness: 210, damping: 10.9, stopThreshold: 0.2, boundaryMode: .lowerAndUpper, start: 0.7,
      legs: [
        SpringLeg(target: 0.97, every: 0.1, moving: [0.7], restingFrames: 3),
        SpringLeg(target: 1.04, every: 0.033, restingFrames: 4),
        SpringLeg(target: 1.04, every: 0.008, restingFrames: 3),
      ]),
    RetargetedSpring(
      stiffness: 84, damping: 2.3, stopThreshold: 0.1, boundaryMode: .lowerAndUpper, start: 0.29,
      legs: [
        SpringLeg(target: 0.01, every: 0.1, moving: [0.29, 0.188231, 0.017337, 0.16989]),
        SpringLeg(
          target: -0.01, every: 0.05, moving: [0.191809, 0.172008, 0.11888, 0.046401, 0.028877]),
        SpringLeg(target: 0.29, every: 0.016, moving: [0.053644, 0.082498, 0.114682]),
      ]),
    RetargetedSpring(
      stiffness: 59, damping: 13.5, stopThreshold: 0.001, boundaryMode: .lowerAndUpper, start: 0.15,
      legs: [
        SpringLeg(target: 0.55, every: 0.1, moving: [0.15, 0.225454, 0.345164, 0.439407]),
        SpringLeg(
          target: -0.01, every: 0.008, moving: [0.444327, 0.447117, 0.447987, 0.447128, 0.444722]),
        SpringLeg(
          target: 0.37, every: 0.1, moving: [0.411191, 0.389788, 0.378133, 0.372602, 0.370365]),
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1.05, every: 0.048,
          moving: [
            0, 0.108081, 0.374091, 0.706272, 0.977241, 0.746348, 0.632864, 0.629697, 0.709861,
            0.836763,
          ], restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [1, 0.948533, 0.821861]),
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1.2, every: 0.048,
          moving: [
            0, 0.123521, 0.427533, 0.807167, 0.841433, 0.638867, 0.597188, 0.684319, 0.850917,
          ], restingFrames: 9)
      ]),
  ]

  @Test(arguments: heldSprings)
  func aHeldSpringFollowsItsEquation(spring: RetargetedSpring) throws {
    try Self.expectFrames(of: spring, within: Self.subStepTolerance)
  }

  @Test(arguments: [Float(0.016): Float(0.014849), 0.2: 0.795994, 0.4: 0.914876, 0.6: 0.933966])
  func aHeldSpringFollowsItsEquationInOneFrame(seconds: Float, expected: Float) throws {
    let runtime = try SpringDescription(stiffness: 100, damping: 6, boundaryMode: .upper)
      .runtime(startingAt: 0, target: Self.heldTarget)

    Self.expect(
      runtime, follows: [SpringFrame(seconds, target: Self.heldTarget, expected)],
      tolerance: Self.digitsTolerance)
  }

  /// With almost no damping it still bounces after seconds without a frame.
  @Test(arguments: [Float(3): Float(0.978072), 4: 0.780020, 5: 0.985267, 6: 0.517752])
  func aHeldSpringBouncesOnThroughAPause(pauseSeconds: Float, expected: Float) throws {
    let runtime = try Self.heldSpring(damping: 0.2)

    Self.expect(
      runtime, follows: [SpringFrame(pauseSeconds, target: Self.heldTarget, expected)],
      tolerance: Self.digitsTolerance)
  }

  @Test func aHeldSpringIsAtRestAfterAMinute() throws {
    let runtime = try SpringDescription(stiffness: 400, damping: 4, boundaryMode: .upper)
      .runtime(startingAt: 0, target: Self.heldTarget)

    let position = runtime.evaluate(target: Self.heldTarget, at: 64)

    #expect(position == Self.boundary)
    #expect(runtime.evaluate(target: Self.heldTarget, at: 64.016) == Self.boundary)
    #expect(!runtime.isAnimating(at: 64.016))
  }

  /// Its acceleration is 100 a second squared, all the way: `50 * t * t`.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.none, .lower])
  func aSlowSpringMovesTowardsAFarTarget(boundaryMode: NativeSwiftSpringBoundaryMode) throws {
    let (target, framesPerSecond, seconds): (Float, Int, Int) = (1e18, 64, 10)
    // Of the last positions, near 5000.
    let roundingTolerance: Float = 0.005
    let runtime = try SpringDescription(stiffness: 1e-16, damping: 0, boundaryMode: boundaryMode)
      .runtime(startingAt: 0, target: target)

    for frame in 1...seconds * framesPerSecond {
      let time = Float(frame) / Float(framesPerSecond)
      #expect(
        abs(runtime.evaluate(target: target, at: time) - 50 * time * time) < roundingTolerance,
        "\(time) s")
    }
  }

  /// Seen from so far a target, the boundary and the spring are at one place.
  @Test func aBoundaryBeforeAFarTargetIsNotReachedAtOnce() throws {
    let (target, frameSeconds): (Float, Float) = (1e18, 1 / 64)
    let runtime = try SpringDescription(stiffness: 1e-16, damping: 1, boundaryMode: .upper)
      .runtime(startingAt: 0, target: target)

    Self.expect(
      runtime, follows: [SpringFrame(frameSeconds, target: target, 0.012144)],
      tolerance: Self.digitsTolerance)
    #expect(runtime.isAnimating(at: frameSeconds))
  }

  /// A spring thrown so hard that it meets its boundaries within one frame, or many times.
  struct ThrownSpring: Sendable {
    let stiffness: Float
    let damping: Float
    let boundaryMode: NativeSwiftSpringBoundaryMode
    let start: Float
    let frames: [SpringFrame]
  }

  private static let thrownSprings = [
    // It meets the lower boundary and turns back within the second frame.
    ThrownSpring(
      stiffness: 100, damping: 0, boundaryMode: .lowerAndUpper, start: 0.125,
      frames: [
        SpringFrame(0, target: -512, 0.125), SpringFrame(0.001953125, target: -512, 0.027323),
        SpringFrame(0.00390625, target: 1024, 0.24302),
      ]),
    // The same boundary, more than once in a frame.
    ThrownSpring(
      stiffness: 1, damping: 0, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: 100_000, 0), SpringFrame(0.015625, target: 100_000, 0.256185),
        SpringFrame(0.03125, target: 100_000, 0.975564),
        SpringFrame(0.046875, target: 100_000, 0.2319),
      ]),
    ThrownSpring(
      stiffness: 1600, damping: 0.2, boundaryMode: .upper, start: 0.95,
      frames: [
        SpringFrame(0, target: 2000, 0.95), SpringFrame(0.016, target: 2000, 0.964454),
        SpringFrame(0.032, target: 2000, 0.984585), SpringFrame(0.048, target: 2000, 0.950829),
        SpringFrame(0.064, target: 2000, 0.976492),
      ]),
    // Both boundaries, 19 times in the last frame.
    ThrownSpring(
      stiffness: 1400, damping: 0, boundaryMode: .lowerAndUpper, start: 0,
      frames: [
        SpringFrame(0, target: 1e6, 0), SpringFrame(0.00002, target: 1e6, 0.28),
        SpringFrame(0.00072, target: -10, 0.120086),
      ]),
    // Its first frame ends 0.1 ms before it meets the boundary.
    ThrownSpring(
      stiffness: 100, damping: 0, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: 26, 0), SpringFrame(0.02775, target: 26, 0.994674),
        SpringFrame(0.04375, target: 26, 0.183856),
      ]),
    // The least damping without a swing.
    ThrownSpring(
      stiffness: 100, damping: 20, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: heldTarget, 0), SpringFrame(0.0625, target: heldTarget, 0.15624),
        SpringFrame(0.125, target: heldTarget, 0.426437),
      ]),
    // 20 to 71 bounces in each frame, whose errors would add up.
    ThrownSpring(
      stiffness: 1400, damping: 60, boundaryMode: .upper, start: 0.2,
      frames: [
        SpringFrame(0, target: 5000, 0.2), SpringFrame(0.016, target: 5000, 0.716934),
        SpringFrame(0.032, target: 5000, 0.793281), SpringFrame(0.048, target: 5000, 0.914682),
        SpringFrame(0.064, target: 5000, 0.952725), SpringFrame(0.08, target: 5000, 0.981253),
      ]),
    // Hundreds of bounces before the first frame.
    ThrownSpring(
      stiffness: 3600, damping: 2, boundaryMode: .upper, start: 0.5,
      frames: [
        SpringFrame(0, target: 10, 0.5), SpringFrame(2, target: 10, 0.978568),
        SpringFrame(2.016, target: 10, 0.968948),
      ]),
    // In so short a time the cosine of its swing is 1 but for the last digits.
    ThrownSpring(
      stiffness: 100, damping: 2, boundaryMode: .upper, start: 0.5,
      frames: [SpringFrame(0, target: 1e14, 0.5), SpringFrame(0x1p-22, target: 1e14, 0.512504)]),
    // Thousands of bounces in one frame, each like the last.
    ThrownSpring(
      stiffness: 1600, damping: 0, boundaryMode: .upper, start: 0,
      frames: [SpringFrame(0, target: 100_000, 0), SpringFrame(0.25, target: 100_000, 0.004371)]),
    ThrownSpring(
      stiffness: 100, damping: 0, boundaryMode: .upper, start: 0,
      frames: [SpringFrame(0, target: 1e10, 0), SpringFrame(0.015625, target: 1e10, 0.295344)]),
    ThrownSpring(
      stiffness: 1600, damping: 0, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: heldTarget, 0), SpringFrame(75, target: heldTarget, 0.076283),
        SpringFrame(75.015625, target: heldTarget, 0.042368),
      ]),
    // It meets the lower boundary, which the far target does not hide: `50 * t * t - 8 * t + 0.18`.
    ThrownSpring(
      stiffness: 1e-16, damping: 0, boundaryMode: .lowerAndUpper, start: 0.5,
      frames: [
        SpringFrame(0, target: -1e18, 0.5), SpringFrame(0.08, target: -1e18, 0.18),
        SpringFrame(0.16, target: 1e18, 0.42),
      ]),
    // So weak that it moves by its acceleration of 64 a second squared alone.
    ThrownSpring(
      stiffness: 0x1p-100, damping: 0x1p-49, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: 0x1p106, 0), SpringFrame(0.015625, target: 0x1p106, 0.007813),
        SpringFrame(0.03125, target: 0x1p106, 0.03125),
        SpringFrame(0.125, target: 0x1p106, 0.5),
      ]),
    // The way behind it hides what is left of it.
    ThrownSpring(
      stiffness: 100, damping: 20, boundaryMode: .upper, start: -1e18,
      frames: [
        SpringFrame(0, target: heldTarget, -1e18), SpringFrame(4.5, target: heldTarget, -0.116758),
      ]),
    // It rests long before the end of the frame, however short its bounces are.
    ThrownSpring(
      stiffness: 0x1p120, damping: 0x1.8p61, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: heldTarget, 0), SpringFrame(128, target: heldTarget, 1),
        SpringFrame(128.015625, target: 0.5, 1),
      ]),
    // From outside it is mirrored at both boundaries: 3 is 1, its place of rest, and 4 is 0.
    ThrownSpring(
      stiffness: 1, damping: 1, boundaryMode: .lowerAndUpper, start: 3,
      frames: [SpringFrame(0.015625, target: 3, 1), SpringFrame(0.03125, target: 3, 1)]),
    ThrownSpring(
      stiffness: 1, damping: 1, boundaryMode: .lowerAndUpper, start: 4,
      frames: [
        SpringFrame(0.015625, target: 4, 0.000486), SpringFrame(0.03125, target: 4, 0.001933),
        SpringFrame(0.046875, target: 4, 0.004326),
      ]),
  ]

  @Test(arguments: thrownSprings)
  func aThrownSpringMeetsItsBoundariesAsOftenAsItsEquationSays(spring: ThrownSpring) throws {
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: spring.damping, boundaryMode: spring.boundaryMode
    ).runtime(startingAt: spring.start)

    Self.expect(runtime, follows: spring.frames, tolerance: Self.digitsTolerance)
  }

  /// Between two bounces it has too little energy left to go beyond the threshold. It rests then, and
  /// its clock stands until the next target.
  @Test(arguments: [Float(1) / 64, 0.25])
  func aHeldSpringThatRestsBetweenBouncesStartsWithANewTarget(laterSeconds: Float) throws {
    let (framesPerSecond, restingFrame): (Float, Int) = (64, 116)
    let runtime = try SpringDescription(stiffness: 100, damping: 6, boundaryMode: .upper)
      .runtime(startingAt: 0, target: 1.5)
    for frame in 1...restingFrame {
      _ = runtime.evaluate(target: 1.5, at: Float(frame) / framesPerSecond)
    }

    let position = runtime.evaluate(
      target: 0, at: Float(restingFrame) / framesPerSecond + laterSeconds)

    #expect(position == Self.boundary)
  }

  /// A frame in whose time it comes to rest gives what short frames do.
  @Test(arguments: [Float(0.1), 0.5, 1, 1.2], [Float(0.25), 0.5, 1, 2, 4])
  func aHeldSpringRestsInOneFrameAsInMany(dampingRatio: Float, seconds: Float) throws {
    let frames = 256
    let description = SpringDescription(
      stiffness: 1600, damping: 80 * dampingRatio, boundaryMode: .upper)
    let inOneFrame = try description.runtime(startingAt: 0, target: Self.heldTarget)
    let inMany = try description.runtime(startingAt: 0, target: Self.heldTarget)
    let position = inOneFrame.evaluate(target: Self.heldTarget, at: seconds)

    for frame in 1...frames {
      _ = inMany.evaluate(target: Self.heldTarget, at: seconds * Float(frame) / Float(frames))
    }

    let expected = inMany.evaluate(target: Self.heldTarget, at: seconds)
    #expect(abs(position - expected) < Self.digitsTolerance)
  }

  /// Without damping it never rests, and comes back to where it started, never farther.
  @Test func anUndampedHeldSpringKeepsItsEnergy() throws {
    let (target, frameSeconds, frames): (Float, Float, Int) = (2812.5, 0.016, 200)
    let runtime = try SpringDescription(stiffness: 100, damping: 0, boundaryMode: .upper)
      .runtime(startingAt: 0, target: target)

    let positions = (1...frames).map {
      runtime.evaluate(target: target, at: Float($0) * frameSeconds)
    }

    #expect(positions.allSatisfy { (0...Self.boundary).contains($0) }, "\(positions)")
    #expect(positions.suffix(20).contains { $0 < 0.1 })
    #expect(runtime.isAnimating(at: Float(frames) * frameSeconds))
  }

  /// It hardly moves, and its target is just beyond the boundary: the way there takes long.
  @Test(arguments: [Float(0.016): Float(0.964159), 10: 0])
  func aStronglyDampedSpringIsNotAtItsBoundaryAtOnce(seconds: Float, expected: Float) throws {
    let target: Float = -0.05830584
    let runtime = try SpringDescription(
      stiffness: 100.74795, damping: 23.819868, boundaryMode: .lower
    ).runtime(startingAt: 0.9759269, target: target)

    Self.expect(
      runtime, follows: [SpringFrame(seconds, target: target, expected)],
      tolerance: Self.digitsTolerance)
  }

  /// Its first target was so far that it takes the spring from boundary to boundary in one frame.
  @Test func aFastSpringStaysBetweenItsBoundaries() throws {
    let (farTarget, target, throwSeconds): (Float, Float, Float) = (2000, -10, 0.008)
    let runtime = try SpringDescription(stiffness: 1400, damping: 6, boundaryMode: .lowerAndUpper)
      .runtime(startingAt: 0, target: farTarget)
    _ = runtime.evaluate(target: farTarget, at: throwSeconds)

    let positions = (1...100).map {
      runtime.evaluate(target: target, at: throwSeconds + Float($0) * 0.016)
    }

    #expect(positions.allSatisfy { (0...Self.boundary).contains($0) }, "\(positions)")
  }

  /// It starts beyond the boundary, which throws it back to 0.8, and it goes on from there. Its clock
  /// starts at 0 s, also when the target is first read later.
  @Test func aFirstTargetBeyondTheBoundaryIsNotARest() throws {
    let description = SpringDescription(stiffness: 100, damping: 6, boundaryMode: .upper)
    let atOnce = try description.runtime(startingAt: Self.heldTarget)
    let readLate = try description.runtime()

    #expect(atOnce.isAnimating(at: 0))
    Self.expect(
      atOnce,
      follows: [
        SpringFrame(0.016, target: Self.heldTarget, 0.80495),
        SpringFrame(0.048, target: Self.heldTarget, 0.841174),
        SpringFrame(0.2, target: Self.heldTarget, 0.900855),
      ], tolerance: Self.digitsTolerance)
    Self.expect(
      readLate,
      follows: [
        SpringFrame(0.5, target: Self.heldTarget, 0.972043),
        SpringFrame(0.516, target: Self.heldTarget, 0.983015),
        SpringFrame(0.564, target: Self.heldTarget, 0.978729),
      ], tolerance: Self.digitsTolerance)
  }
}
