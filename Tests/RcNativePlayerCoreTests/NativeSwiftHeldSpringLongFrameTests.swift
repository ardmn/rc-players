import Foundation
import Testing

@testable import RcNativePlayerCore

/// Frames in which a held spring bounces more often than is worked out one by one. Expected values:
/// `HeldMotion`, a solution of the spring's equation of its own, checked here against 60 digits.
struct NativeSwiftHeldSpringLongFrameTests {
  private typealias State = NativeSwiftHeldSpring.State

  /// A spring released at the other end of its range, 1 away from the boundary that holds it.
  struct HeldSpring: CustomTestStringConvertible, Sendable {
    let boundaryMode: NativeSwiftSpringBoundaryMode
    let isHeldAbove: Bool
    /// How far its target is beyond its boundary.
    let targetBeyond: Double
    let stiffness: Double
    let dampingRatio: Double
    var stopThreshold = 0.001

    var damping: Double { dampingRatio * 2 * stiffness.squareRoot() }
    var target: Double { isHeldAbove ? 1 + targetBeyond : -targetBeyond }
    var released: HeldMotion { motion(away: 1, speed: 0) }
    var testDescription: String {
      "\(boundaryMode) to \(target), stiffness \(stiffness), damping ratio \(dampingRatio)"
    }

    func motion(away: Double, speed: Double) -> HeldMotion {
      HeldMotion(
        targetBeyond: targetBeyond, stiffness: stiffness, damping: damping,
        hasFarBoundary: boundaryMode == .lowerAndUpper, away: away, speed: speed)
    }

    /// The speed of an undamped spring at `away`, let go at `height`.
    func speed(at away: Double, afterRestAt height: Double) -> Double {
      (stiffness * (height - away) * (2 * targetBeyond + height + away)).squareRoot()
    }

    /// The motion the player shows after `seconds`, or nil at rest.
    func shown(after seconds: Double, from motion: HeldMotion) -> HeldMotion? {
      let direction: Double = isHeldAbove ? -1 : 1
      let spring = NativeSwiftHeldSpring(
        boundaryMode: boundaryMode, target: target, stopThreshold: stopThreshold,
        stiffness: stiffness, damping: damping)
      let position = isHeldAbove ? 1 - motion.away : motion.away
      let state = spring.state(
        after: seconds, from: State(position: position, velocity: direction * motion.speed))
      return state.map {
        self.motion(
          away: isHeldAbove ? 1 - $0.position : $0.position, speed: direction * $0.velocity)
      }
    }
  }

  private static let sides: [(NativeSwiftSpringBoundaryMode, Bool)] = [
    (.upper, true), (.lower, false), (.lowerAndUpper, true), (.lowerAndUpper, false),
  ]
  private static let stiffnesses: [Double] = [100, 1600, 10_000]

  private static func springs(targetsBeyond: [Double], dampingRatios: [Double]) -> [HeldSpring] {
    sides.flatMap { boundaryMode, isHeldAbove in
      targetsBeyond.flatMap { targetBeyond in
        stiffnesses.flatMap { stiffness in
          dampingRatios.map {
            HeldSpring(
              boundaryMode: boundaryMode, isHeldAbove: isHeldAbove, targetBeyond: targetBeyond,
              stiffness: stiffness, dampingRatio: $0)
          }
        }
      }
    }
  }

  private static let farTarget = 5000.0
  private static let dampedRatios = [0.001, 0.05, 0.2, 0.5, 1]
  static let dampedSprings = springs(
    targetsBeyond: [0.02, 50, farTarget], dampingRatios: dampedRatios)
  static let undampedSprings = springs(targetsBeyond: [0.02, 50, farTarget], dampingRatios: [0])
  static let allSprings = undampedSprings + dampedSprings

  private static let tolerance = 0.000_001
  /// Of an energy: the pace of a flight changes a little on its way.
  private static let energyTolerance = 0.01

  // MARK: Up to 8 bounces

  /// The places are solved with 60 digits.
  @Test(arguments: [
    (1600, 0, 0.02, 0.601085, 0.708284), (1600, 0.05, 0.5, 0.426203, 0.271853),
    (10_000, 0.2, 50, 0.0168803, 0.474011), (100, 0.5, 5000, 0.0295078, 0.614244),
    (100, 1, 5000, 0.0106324, 0.646947), (10_000, 0.001, 5000, 0.00309942, 0.749663),
  ])
  func aFrameOfAFewBouncesEndsWhereTheEquationSays(
    stiffness: Double, dampingRatio: Double, targetBeyond: Double, seconds: Double, away: Double
  ) throws {
    let spring = HeldSpring(
      boundaryMode: .upper, isHeldAbove: true, targetBeyond: targetBeyond, stiffness: stiffness,
      dampingRatio: dampingRatio)

    let shown = try #require(spring.shown(after: seconds, from: spring.released))

    #expect(abs(shown.away - away) < Self.tolerance)
    #expect(abs(spring.released.played(for: seconds).away - away) < Self.tolerance)
  }

  /// Each frame ends in the first quarter of a flight, so that eight bounces take less than 8 flights.
  @Test(arguments: allSprings)
  func upToEightBouncesInAFrameFollowTheEquation(spring: HeldSpring) throws {
    try expectTheEquation(of: spring, from: spring.released)
  }

  /// The slower it is, the longer each way between the boundaries takes.
  @Test(arguments: [0.05, 0.5, 1], [300.0, 800, 900, 3000, -300, -800, -900, -3000])
  func aSpringSlowedBetweenBothBoundariesFollowsTheEquation(
    dampingRatio: Double, speed: Double
  ) throws {
    for isHeldAbove in [true, false] {
      let spring = HeldSpring(
        boundaryMode: .lowerAndUpper, isHeldAbove: isHeldAbove, targetBeyond: 0.5,
        stiffness: 1600, dampingRatio: dampingRatio)
      try expectTheEquation(of: spring, from: spring.motion(away: 0.5, speed: speed))
    }
  }

  private func expectTheEquation(of spring: HeldSpring, from start: HeldMotion) throws {
    var spring = spring
    spring.stopThreshold = 1e-9
    var (motion, seconds) = (start, 0.0)

    for bounces in 1...8 {
      seconds += motion.bounce()
      let frame = seconds + motion.secondsToBounce / 4
      let expected = start.played(for: frame)
      guard expected.height > spring.stopThreshold else { return }

      let shown = try #require(spring.shown(after: frame, from: start))
      #expect(abs(shown.away - expected.away) < Self.tolerance, "\(bounces) bounces")
      #expect(abs(shown.speed - expected.speed) < Self.tolerance * start.topSpeed)
    }
  }

  // MARK: More than 8 bounces

  @Test(arguments: allSprings, [8.5, 12, 40, 1000])
  func aLongerFrameEndsAtItsBoundaryWithTheEnergyLeft(spring: HeldSpring, flights: Double) {
    var start = spring.released
    _ = start.bounce()
    let seconds = flights * start.secondsToBounce
    var expected = start.played(for: seconds, until: spring.stopThreshold)
    let energyBefore = expected.lastBounceEnergy

    guard let shown = spring.shown(after: seconds, from: start) else {
      #expect(expected.height <= spring.stopThreshold * (1 + Self.energyTolerance))
      return
    }

    #expect((0...1).contains(shown.away))
    #expect(shown.energy <= start.energy * (1 + Self.tolerance))
    if expected.bounces > 9 {
      #expect(shown.away == 0)
      #expect(shown.speed > 0)
    }
    guard expected.height > spring.stopThreshold else { return }
    // Within a flight energy is not lost evenly, so the next bounce is the lower bound.
    _ = expected.bounce()
    #expect(shown.energy >= expected.energy * (1 - Self.energyTolerance))
    if spring.dampingRatio == 0 {
      #expect(abs(shown.energy / start.energy - 1) < Self.tolerance)
    } else if spring.targetBeyond == Self.farTarget {
      #expect(shown.energy <= energyBefore * (1 + Self.energyTolerance))
    }
  }

  /// Thrown from boundary to boundary, it is shown at the one before its target, whichever it met
  /// first.
  @Test(arguments: [(0, true), (0, false), (0.05, true), (0.05, false)], [1000.0, -1000])
  func aSpringThrownBetweenBothBoundariesEndsAtItsOwn(
    held: (dampingRatio: Double, isAbove: Bool), speed: Double
  ) throws {
    let spring = HeldSpring(
      boundaryMode: .lowerAndUpper, isHeldAbove: held.isAbove, targetBeyond: 0.5, stiffness: 1600,
      dampingRatio: held.dampingRatio)
    let start = spring.motion(away: 0.5, speed: speed)
    let seconds = 0.1

    let shown = try #require(spring.shown(after: seconds, from: start))

    var expected = start.played(for: seconds)
    while expected.away > 0 || expected.bounces == 0 { _ = expected.bounce() }
    #expect(shown.away == 0)
    #expect(shown.speed > 0)
    #expect(shown.energy <= start.energy * (1 + Self.tolerance))
    #expect(shown.energy >= expected.energy * (1 - Self.energyTolerance))
    if held.dampingRatio == 0 {
      #expect(abs(shown.energy / start.energy - 1) < Self.tolerance)
    }
  }

  // MARK: Rest

  /// Frames as parts of the time in which the damping takes a spring's speed.
  private static let framePatterns = [[0.02], [0.3], [2], [50], [0.02, 2]]

  @Test(arguments: dampedSprings)
  func aDampedSpringRestsWhenItsEquationDoes(spring: HeldSpring) {
    // Off a far target's boundary the speed falls at a third of the damping.
    let start = spring.released
    let secondsToRest =
      spring.targetBeyond < 1
      ? start.secondsToRest(within: spring.stopThreshold)
      : 1.5 / spring.damping * log(start.height / spring.stopThreshold)
    // A swing loses its speed at half the damping, throws off one boundary at a third.
    let latest = 1.5 * secondsToRest

    for frames in Self.framePatterns {
      var (motion, seconds, frame): (HeldMotion?, Double, Double) = (start, 0, 0)
      for index in 0... {
        guard let moving = motion, seconds <= latest + frame else { break }
        frame = frames[index % frames.count] / spring.damping
        motion = spring.shown(after: frame, from: moving)
        seconds += frame
      }

      #expect(motion == nil, "frames \(frames): moving at \(seconds) s, rest at \(secondsToRest) s")
      #expect(seconds >= secondsToRest * (1 - Self.energyTolerance), "frames \(frames)")
    }
  }

  /// Also a target so near that the spring only touches it.
  private static let motions = [0.0001, 0.02, 50, farTarget].flatMap { targetBeyond in
    [0.01, 0.05, 0.075, 0.2, 0.5, 1].map {
      HeldSpring(
        boundaryMode: .upper, isHeldAbove: true, targetBeyond: targetBeyond, stiffness: 1,
        dampingRatio: $0)
    }
  }

  @Test(arguments: motions, [0.001, 0.02, 0.2])
  func aDampedSpringRestsInOneFrameThatOutlastsItsMotion(
    motion: HeldSpring, stopThreshold: Double
  ) {
    // Each start has the energy of the first, so none rises to the other boundary.
    let halfway = 0.5
    let speed = motion.speed(at: halfway, afterRestAt: 1)
    let starts = [
      (1, 0), (halfway, speed), (halfway, -speed), (0, motion.speed(at: 0, afterRestAt: 1)),
    ]
    for (away, speed) in starts {
      let secondsToRest = motion.motion(away: away, speed: speed).secondsToRest(
        within: stopThreshold)

      // A stiffer spring makes the same motion, faster by the root of its stiffness.
      for (boundaryMode, isHeldAbove) in Self.sides {
        for stiffness in Self.stiffnesses {
          let spring = HeldSpring(
            boundaryMode: boundaryMode, isHeldAbove: isHeldAbove,
            targetBeyond: motion.targetBeyond, stiffness: stiffness,
            dampingRatio: motion.dampingRatio, stopThreshold: stopThreshold)
          let pace = stiffness.squareRoot()

          let shown = spring.shown(
            after: 1.5 * secondsToRest / pace,
            from: spring.motion(away: away, speed: speed * pace))
          #expect(shown == nil, "\(spring) from \(away) at \(speed * pace)")
        }
      }
    }
  }

  /// The frame ends within its tenth flight, at whose turn damping has hardly slowed it yet.
  @Test(arguments: [(stiffness: 3600.0, frame: 1.0 / 60), (stiffness: 0.0625, frame: 4.0)])
  func aSpringDoesNotRestBeforeItsLastFlightEnds(stiffness: Double, frame: Double) throws {
    let spring = HeldSpring(
      boundaryMode: .upper, isHeldAbove: true, targetBeyond: 1.2, stiffness: stiffness,
      dampingRatio: 11.0 / 12)
    let start = spring.motion(away: 0.003_388, speed: 0)

    let expected = start.played(for: frame, until: spring.stopThreshold)
    #expect(expected.bounces == 9)
    #expect(expected.height > spring.stopThreshold)
    let shown = try #require(spring.shown(after: frame, from: start))
    #expect(spring.shown(after: frame / 1000, from: shown) != nil)
  }

  @Test(arguments: undampedSprings, [1.0, 3600, 1_000_000])
  func anUndampedSpringMovesOnAfterAnyPause(spring: HeldSpring, pause: Double) throws {
    var motion = spring.released

    for _ in 1...20 {
      motion = try #require(spring.shown(after: pause, from: motion))
    }

    #expect(abs(motion.energy / spring.released.energy - 1) < Self.tolerance)
    let next = motion.secondsToBounce / 4
    let moved = try #require(spring.shown(after: next, from: motion))
    #expect(abs(moved.away - motion.played(for: next).away) < Self.tolerance)
  }

  // MARK: 60 frames a second

  @Test(arguments: allSprings)
  func at60FramesASecondNoFlightLongerThanAnEighthOfAFrameIsLeftOut(spring: HeldSpring) {
    let frame = 1.0 / 60
    let acceleration = spring.stiffness * spring.targetBeyond
    let highestLeftOut = acceleration * (frame / 8) * (frame / 8) / 8
    var (shown, expected): (HeldMotion?, HeldMotion) = (spring.released, spring.released)
    var mostBounces = 0

    for index in 1...60 {
      let next = expected.played(for: frame, until: spring.stopThreshold)
      mostBounces = max(mostBounces, next.bounces - expected.bounces)
      expected = next
      shown = shown.flatMap { spring.shown(after: frame, from: $0) }
      let isResting = shown == nil || expected.height <= spring.stopThreshold
      let left = max(isResting ? spring.stopThreshold : 0, mostBounces < 8 ? 0 : highestLeftOut)

      // The spring's own force makes a flight up to a hundredth higher than its first acceleration.
      #expect(
        abs((shown?.away ?? 0) - expected.away) <= left * 1.01 + Self.tolerance, "frame \(index)")
    }
  }

  // MARK: A new target

  @Test(arguments: allSprings)
  func aNewTargetIsFollowedFromTheShownPlace(spring: HeldSpring) throws {
    let pause = 20 * spring.released.secondsToBounce
    guard let shown = spring.shown(after: pause, from: spring.released) else { return }
    let retargeted = HeldSpring(
      boundaryMode: spring.boundaryMode, isHeldAbove: spring.isHeldAbove, targetBeyond: 0.5,
      stiffness: spring.stiffness, dampingRatio: spring.dampingRatio, stopThreshold: 1e-9)
    let start = retargeted.motion(away: shown.away, speed: shown.speed)
    let frame = start.secondsToBounce / 2

    let moved = try #require(retargeted.shown(after: frame, from: start))

    #expect(abs(moved.away - start.played(for: frame).away) < Self.tolerance)
  }

  /// Undamped, it leaves its boundary as fast as the way from 0 made it.
  @Test func aTargetWithinItsBoundariesIsFollowedAfterAPause() throws {
    let (held, target, pause, frame): (Float, Float, Float, Float) = (1.2, 0.5, 8, 1 / 64)
    let runtime = try NativeSwiftAnimationResolutionTests.SpringDescription(
      stiffness: 1600, damping: 0, boundaryMode: .upper
    ).runtime(startingAt: 0, target: held)
    let subStepTolerance = 0.005

    let paused = runtime.evaluate(target: held, at: pause)
    #expect(paused == 1)
    #expect(runtime.isAnimating(at: pause))
    _ = runtime.evaluate(target: target, at: pause)

    let (frequency, speed) = (40.0, 40 * (1.2 * 1.2 - 0.2 * 0.2).squareRoot())
    for index in 1...5 {
      let angle = frequency * Double(index) * Double(frame)
      let expected = 0.5 + 0.5 * cos(angle) - speed / frequency * sin(angle)
      let position = runtime.evaluate(target: target, at: pause + Float(index) * frame)
      #expect(abs(Double(position) - expected) < subStepTolerance, "frame \(index)")
    }
  }
}
