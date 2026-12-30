import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs that need many frames for their way. Expected values: the spring's equation, solved
/// exactly.
extension NativeSwiftAnimationResolutionTests {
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
}
