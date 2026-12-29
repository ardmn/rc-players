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

  /// It is thrown from 0 against its boundary and falls back as far each time.
  struct UndampedSpring: CustomTestStringConvertible {
    let target: Double
    let seconds: Double
    var frames = 1
    /// The solution between two bounces, with 50 digits.
    let expected: Double

    var testDescription: String { "to \(target) in \(frames) frames of \(seconds) s" }
  }

  static let undampedSprings = [
    UndampedSpring(target: 10_000_000, seconds: 1.0 / 64, frames: 64, expected: 0.516033),
    UndampedSpring(target: 100_000_000_376_832, seconds: 1, expected: 0.984978),
    UndampedSpring(target: 999_999_984_306_749_440, seconds: 1.0 / 64, expected: 0.598830),
  ]

  @Test(arguments: undampedSprings)
  func anUndampedSpringIsInItsPlaceAfterMillionsOfBounces(undamped: UndampedSpring) throws {
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: undamped.target, stopThreshold: 0.001, stiffness: 1600,
      damping: 0)

    let state = try (0..<undamped.frames).reduce(Self.atZero) { state, _ in
      try #require(spring.state(after: undamped.seconds, from: state))
    }

    #expect(abs(state.position - undamped.expected) < Self.digitsTolerance)
  }

  /// First it bounces between both boundaries, later off the upper one alone, and longer there.
  @Test func aSpringThatNoLongerReachesTheOtherBoundaryIsNotAtRestTooSoon() throws {
    let (farTarget, target, pause) = (1e8, 1e5, 2.0)
    func spring(to target: Double) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: .lowerAndUpper, target: target, stopThreshold: 0.001, stiffness: 1600,
        damping: 4)
    }
    let thrown = try #require(spring(to: farTarget).state(after: 1.0 / 524_288, from: Self.atZero))

    #expect(spring(to: target).state(after: pause, from: thrown) != nil)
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

  /// It bounces thousands of times in the pause, and each bounce is lower than the one before.
  @Test func aPauseOfThousandsOfBouncesTakesAsMuchHeightAsShortFrames() throws {
    let (pause, shortFrames) = (0.5, 256)
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: 1_000_000, stopThreshold: 0.001, stiffness: 1600, damping: 4)
    let afterPause = try #require(spring.state(after: pause, from: Self.atZero))

    let afterShortFrames = try (0..<shortFrames).reduce(Self.atZero) { state, _ in
      try #require(spring.state(after: pause / Double(shortFrames), from: state))
    }

    let difference =
      try bounceHeight(of: spring, from: afterPause)
      - bounceHeight(of: spring, from: afterShortFrames)
    #expect(abs(difference) < 0.01)
  }

  /// How far back it comes from its boundary in the next bounces, of less than 0.1 ms each.
  private func bounceHeight(
    of spring: NativeSwiftHeldSpring, from state: NativeSwiftHeldSpring.State
  ) throws -> Double {
    let (watchedSeconds, watchedFrames) = (0.001, 400)
    let positions = try (1...watchedFrames).map { frame in
      try #require(
        spring.state(after: watchedSeconds * Double(frame) / Double(watchedFrames), from: state)
      ).position
    }
    return 1 - (try #require(positions.min()))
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
