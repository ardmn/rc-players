import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs held at a boundary that is before their target.
///
/// Expected values: the spring's equation solved exactly from bounce to bounce, where a bounce turns
/// the velocity around and adds none.
extension NativeSwiftAnimationResolutionTests {
  /// Of stiffness 1600, from 0 towards 1.2 with a boundary at 1.
  static func heldSpring(
    damping: Float, stopThreshold: Float = 0.001
  ) throws -> NativeSwiftFloatAnimationRuntime {
    try SpringDescription(
      stiffness: 1600, damping: damping, stopThreshold: stopThreshold, boundaryMode: .upper
    ).runtime(startingAt: 0, target: heldTarget)
  }
  static let heldTarget: Float = 1.2
  static let boundary: Float = 1

  /// The expected values have six digits.
  static let digitsTolerance: Float = 0.000_01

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

  @Test func aHeldSpringIsAtRestAfterAMinute() throws {
    let runtime = try SpringDescription(stiffness: 400, damping: 4, boundaryMode: .upper)
      .runtime(startingAt: 0, target: Self.heldTarget)

    let position = runtime.evaluate(target: Self.heldTarget, at: 64)

    #expect(position == Self.boundary)
    #expect(runtime.evaluate(target: Self.heldTarget, at: 64.016) == Self.boundary)
    #expect(!runtime.isAnimating(at: 64.016))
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
  @Test(arguments: [Float(1), 1.2], [Float(0.25), 0.5, 1, 2, 4])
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
