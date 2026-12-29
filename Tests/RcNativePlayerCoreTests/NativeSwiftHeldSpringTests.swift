import Foundation
import Testing

@testable import RcNativePlayerCore

/// `NativeSwiftHeldSpring` by itself: motions that short frames of a document do not lead to.
struct NativeSwiftHeldSpringTests {
  /// Its boundary is 1.
  struct Motion: CustomTestStringConvertible {
    let name: String
    let damping: Double
    let target: Double
    let position: Double
    let velocity: Double
    let seconds: Double
    let expected: Double

    var testDescription: String { name }
  }

  /// Expected positions are the solution of `x'' = target - x - damping * x'` with 80 digits.
  static let motionsWithoutABounce = [
    Motion(
      name: "just beyond the least damping without a swing", damping: 2 + 2e-14, target: 600_000,
      position: 0, velocity: 0, seconds: 0.00125, expected: 0.468360),
    Motion(
      name: "an acceleration that grows within a short frame", damping: 2, target: 4_000_000,
      position: 0, velocity: 0, seconds: 1.0 / 2048, expected: 0.476682),
    Motion(
      name: "thrown, then crawling", damping: 1e7, target: 1.001,
      position: 0, velocity: 1e6, seconds: 750_000, expected: 0.165103),
    Motion(
      name: "thrown far, then crawling", damping: 1e7, target: 1.001,
      position: 0.25, velocity: 5e6, seconds: 3_000_000, expected: 0.815055),
    Motion(
      name: "crawling to a farther target", damping: 1e7, target: 1.05,
      position: 0, velocity: 1e5, seconds: 200_000, expected: 0.030593),
  ]

  private static let digitsTolerance = 0.000_001
  private static let atZero = NativeSwiftHeldSpring.State(position: 0, velocity: 0)

  @Test(arguments: motionsWithoutABounce)
  func aSpringThatMeetsNoBoundaryIsWhereItsEquationSays(motion: Motion) throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: motion.target, stopThreshold: 0.001, stiffness: 1,
      damping: motion.damping)

    let moved = try #require(
      spring.state(
        after: motion.seconds,
        from: .init(position: motion.position, velocity: motion.velocity)))

    #expect(abs(moved.position - motion.expected) < Self.digitsTolerance)
  }

  /// The way to its boundary takes a tenth of a second, each bounce there less, and it loses its
  /// velocity at 30 times a second.
  @Test func aStronglyDampedSpringWithAFarTargetRestsInAPause() {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: 62, stopThreshold: 0.001, stiffness: 1, damping: 30)

    let rested = spring.state(after: 40, from: .init(position: 0.5, velocity: 0))

    #expect(rested == nil)
  }

  /// About 700 times in each frame it is thrown from 0 against its boundary and falls back as far.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.upper, .lowerAndUpper])
  func anUndampedSpringIsInItsPlaceAfterThousandsOfBounces(
    boundaryMode: NativeSwiftSpringBoundaryMode
  ) throws {
    let (frame, frames) = (1.0 / 64, 64)
    let spring = NativeSwiftHeldSpring(
      boundaryMode: boundaryMode, target: 10_000_000, stopThreshold: 0.001, stiffness: 1600,
      damping: 0)

    let state = try (0..<frames).reduce(Self.atZero) { state, _ in
      try #require(spring.state(after: frame, from: state))
    }

    // The solution between two bounces, with 50 digits.
    let expected = 0.516033
    #expect(abs(state.position - expected) < Self.digitsTolerance)
  }

  /// Without damping: it has the energy it starts with at 0.
  private static func springThrownUp(to target: Double) -> NativeSwiftHeldSpring {
    NativeSwiftHeldSpring(
      boundaryMode: .upper, target: target, stopThreshold: 0.001, stiffness: 1600, damping: 0)
  }

  /// The solution between two bounces, with 60 digits. Each target gives 1000 bounces.
  @Test(arguments: [20_460_000: 0.954156, 20_465_000: 0.536650, 20_490_000: 0.238352])
  func aFrameOfAThousandBouncesIsPlayedToItsEnd(target: Double, expected: Double) throws {
    let moved = try #require(
      Self.springThrownUp(to: target).state(after: 1.0 / 64, from: Self.atZero))

    #expect(abs(moved.position - expected) < Self.digitsTolerance)
  }

  /// It never rests, and stops at a bounce, as fast as its energy says.
  @Test func anUndampedSpringIsLeftAtItsLastBounceOfAFrame() throws {
    let target = 81_920_000.0

    let moved = try #require(
      Self.springThrownUp(to: target).state(after: 1.0 / 64, from: Self.atZero))

    let speed = (1600 * (2 * target - 1)).squareRoot()
    #expect(moved.position == 1)
    #expect(abs(moved.velocity / -speed - 1) < Self.digitsTolerance)
  }

  /// First off the upper boundary: the thousandth bounce is off the lower one.
  @Test func anUndampedSpringBetweenBoundariesIsLeftAfterAThousandBounces() throws {
    let (velocity, halfASecond) = (300_000.0, 0.5)
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 1.5, stopThreshold: 0.001, stiffness: 1600, damping: 0)

    let moved = try #require(
      spring.state(after: halfASecond, from: .init(position: 0.5, velocity: velocity)))

    #expect(moved.position == 0)
    #expect(moved.velocity > 0)
  }

  /// Its energy takes it back to 0 and no farther.
  @Test func aSpringThatOnlyTouchesTheOtherBoundaryIsNotThrownBackThere() throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 1e7, stopThreshold: 0.001, stiffness: 1600, damping: 0)

    let moved = try #require(spring.state(after: 1.0 / 64, from: Self.atZero))

    // The solution between two bounces, with 60 digits.
    #expect(abs(moved.position - 0.209330) < Self.digitsTolerance)
  }

  /// Released inside its boundaries, it never comes back farther than it started.
  @Test(arguments: [1.007643, 1.773152, 24, 724, 11_422.922054], [0, 1e-9, 4])
  func aReleasedSpringMovesAsWithoutTheOtherBoundary(target: Double, damping: Double) {
    func positions(within boundaryMode: NativeSwiftSpringBoundaryMode, every seconds: Double)
      -> [Double]
    {
      let spring = NativeSwiftHeldSpring(
        boundaryMode: boundaryMode, target: target, stopThreshold: 0.001, stiffness: 1600,
        damping: damping)
      return sequence(first: Self.atZero) { spring.state(after: seconds, from: $0) }
        .prefix(65).map(\.position)
    }

    for seconds in [1.0 / 120, 1.0 / 64, 0.1] {
      let expected = positions(within: .upper, every: seconds)
      let moved = positions(within: .lowerAndUpper, every: seconds)

      #expect(moved.count == expected.count)
      #expect(zip(moved, expected).allSatisfy { abs($0 - $1) < Self.digitsTolerance })
    }
  }

  /// It hardly slows down at first, as its target is so near: its way back takes half a swing.
  @Test func aFastSpringWithItsTargetNextToItsBoundaryComesBackAfterHalfASwing() throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: 1.001, stopThreshold: 0.001, stiffness: 1600, damping: 0)

    let moved = try #require(spring.state(after: 0.1, from: .init(position: 1, velocity: 13_409)))

    // The solution between two bounces, with 50 digits.
    #expect(abs(moved.position - -252.700077) < Self.digitsTolerance)
  }

  /// It is back at its boundary after half a swing, 637 times in this frame.
  @Test func aSpringWithItsTargetAtItsBoundaryBouncesOnceInHalfASwing() throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lower, target: -1e-17, stopThreshold: 0.001, stiffness: 4_000_000, damping: 1)

    let moved = try #require(spring.state(after: 1, from: .init(position: 1, velocity: 0)))

    // The free swing about 0, of which the boundary turns every second half over.
    let frequency = (4_000_000 - 0.25).squareRoot()
    let expected = abs(exp(-0.5) * (cos(frequency) + sin(frequency) / (2 * frequency)))
    #expect(abs(moved.position - expected) < Self.digitsTolerance)
  }

  /// Its first target leaves it the speed to come back a hair beyond 0, hundreds of times.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.upper, .lowerAndUpper])
  func aSpringThatComesBackAHairBeyondTheOtherBoundaryIsNotThrownBack(
    boundaryMode: NativeSwiftSpringBoundaryMode
  ) throws {
    let target: Float = 1.5
    func spring(to target: Float) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: boundaryMode, target: Double(target), stopThreshold: 0.001,
        stiffness: 1_638_400, damping: 1e-12)
    }
    let start = NativeSwiftHeldSpring.State(position: 2.157495337939963e-8, velocity: 0)

    let thrown = try #require(spring(to: target.nextUp).state(after: 1.0 / 2048, from: start))
    let moved = try #require(spring(to: target).state(after: 1, from: thrown))

    // With only one boundary there is nothing it could be thrown back from.
    #expect(abs(moved.position - 0.134809) < Self.digitsTolerance)
  }

  /// After one bounce it is back at 0 when the frame ends.
  @Test func aSpringThatEndsAFrameAtTheOtherBoundaryStaysThere() throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 24, stopThreshold: 0.001, stiffness: 1600, damping: 0)

    let moved = try #require(spring.state(after: 0.014484349638223648, from: Self.atZero))

    #expect((0...Self.digitsTolerance).contains(moved.position))
  }

  /// It is at 1e-20 with a speed that takes it to 0, too small beside the energy of its place.
  @Test func aVerySlowSpringIsNotThrownToTheFarBoundary() throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 1.5, stopThreshold: 1e-21, stiffness: 1e-16, damping: 0)

    let moved = try #require(
      spring.state(after: 0.05, from: .init(position: 1e-20, velocity: -1e-17)))

    #expect((0..<1e-17).contains(moved.position))
  }

  /// Each bounce takes less of its speed than a `Double` shows.
  @Test(arguments: [NativeSwiftSpringBoundaryMode.upper, .lowerAndUpper])
  func aDampedSpringWithTooManyBouncesInAFrameRests(
    boundaryMode: NativeSwiftSpringBoundaryMode
  ) {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: boundaryMode, target: 1e30, stopThreshold: 0.001, stiffness: 1600, damping: 4)

    #expect(spring.state(after: 1.0 / 64, from: Self.atZero) == nil)
  }

  /// It crawls away from its target when the target changes, and has time to come back.
  @Test func aStronglyDampedSpringTurnsToItsTarget() throws {
    let damped = 1e18
    func spring(to target: Double) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: .lowerAndUpper, target: target, stopThreshold: 0.001, stiffness: damped,
        damping: damped)
    }
    let thrown = try #require(
      spring(to: -1e17).state(after: 1e-18, from: .init(position: 0.6, velocity: 0)))

    #expect(spring(to: 1.5).state(after: 1, from: thrown) == nil)
  }

  /// The damping alone stops it, after a way of its velocity over the damping. Its target is too
  /// weak to move it in a second.
  @Test func aStronglyDampedSpringThrownAwayFromItsTargetIsTurnedAtTheOtherBoundary() throws {
    let (damping, way) = (1e10, 0.75)
    let start = NativeSwiftHeldSpring.State(position: 0.25, velocity: -way * damping)
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 1.5, stopThreshold: 0.001, stiffness: 1,
      damping: damping)

    let moved = try #require(spring.state(after: 1, from: start))

    #expect(abs(moved.position - (way - start.position)) < Self.digitsTolerance)
  }

  /// It meets its boundary after 1e-20 of the pause, then crawls back to it.
  @Test func aBounceAtTheVeryStartOfAPauseIsFound() throws {
    func spring(to target: Double) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: .upper, target: target, stopThreshold: 0.001, stiffness: 1e10, damping: 1e20)
    }
    let thrown = try #require(spring(to: 1.03e30).state(after: 1e-20, from: Self.atZero))

    let paused = try #require(spring(to: 1.5).state(after: 1, from: thrown))

    let first = try #require(spring(to: 1.5).state(after: 1e-18, from: thrown))
    let expected = try #require(spring(to: 1.5).state(after: 1, from: first))
    #expect(abs(paused.position - expected.position) < Self.digitsTolerance)
    #expect(paused.position < 1)
  }

  /// Mirrored an odd number of times it moves the other way.
  @Test(arguments: [-0.5: 0.421453, -2.25: 0.176404, 2.25: 0.3731])
  func aSpringOutsideItsBoundariesIsMirroredWithItsVelocity(
    position: Double, expected: Double
  ) throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .lowerAndUpper, target: 1.5, stopThreshold: 0.001, stiffness: 100, damping: 1)

    let moved = try #require(
      spring.state(after: 0.02, from: .init(position: position, velocity: 5)))

    #expect(abs(moved.position - expected) < Self.digitsTolerance)
  }
}
