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
  @Test func anUndampedSpringIsInItsPlaceAfterThousandsOfBounces() throws {
    let (frame, frames) = (1.0 / 64, 64)
    let spring = NativeSwiftHeldSpring(
      boundaryMode: .upper, target: 10_000_000, stopThreshold: 0.001, stiffness: 1600, damping: 0)

    let state = try (0..<frames).reduce(Self.atZero) { state, _ in
      try #require(spring.state(after: frame, from: state))
    }

    // The solution between two bounces, with 50 digits.
    let expected = 0.516033
    #expect(abs(state.position - expected) < Self.digitsTolerance)
  }

  /// Its target is beyond 1, so far that it bounces more than 1000 times in a frame.
  struct FarThrownSpring: CustomTestStringConvertible {
    var boundaries = NativeSwiftSpringBoundaryMode.upper
    let target: Double
    let damping: Double
    let seconds: Double

    var testDescription: String {
      "\(boundaries) to \(target), damping \(damping), in \(seconds) s"
    }
  }

  static let farThrownSprings = [
    FarThrownSpring(target: 100_000, damping: 0, seconds: 0.25),
    // It loses less in a bounce than a `Double` shows.
    FarThrownSpring(target: 100_000, damping: 1e-12, seconds: 0.25),
    FarThrownSpring(target: 1e8, damping: 0.2, seconds: 1.0 / 64),
    FarThrownSpring(target: 1e6, damping: 4, seconds: 0.5),
    FarThrownSpring(boundaries: .lowerAndUpper, target: 1e6, damping: 4, seconds: 0.5),
    FarThrownSpring(target: 1e6, damping: 0, seconds: 1),
  ]

  /// In parts of the frame it bounces less often, so each bounce is worked out.
  @Test(arguments: farThrownSprings)
  func aFrameOfManyBouncesLeavesAsMuchEnergyAsItsParts(thrown: FarThrownSpring) throws {
    let stiffness = 1600.0
    let spring = NativeSwiftHeldSpring(
      boundaryMode: thrown.boundaries, target: thrown.target, stopThreshold: 0.001,
      stiffness: stiffness, damping: thrown.damping)
    func energy(of state: NativeSwiftHeldSpring.State) -> Double {
      state.velocity * state.velocity
        + stiffness * (1 - state.position) * (2 * (thrown.target - 1) + 1 - state.position)
    }

    let whole = try #require(spring.state(after: thrown.seconds, from: Self.atZero))

    let parts = 256
    let expected = try (0..<parts).reduce(Self.atZero) { state, _ in
      try #require(spring.state(after: thrown.seconds / Double(parts), from: state))
    }
    let oneHundredth = 0.01
    #expect(abs(energy(of: whole) / energy(of: expected) - 1) < oneHundredth)
  }

  /// Thrown at a far target it passes both boundaries for a while, then the target comes near.
  @Test func aSpringThatIsMuchTooFastSlowsDownInAPauseAsItsDampingSays() throws {
    let (pause, parts) = (0.5, 64)
    func spring(to target: Double) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: .lowerAndUpper, target: target, stopThreshold: 0.001, stiffness: 1600,
        damping: 40)
    }
    let thrown = try #require(spring(to: 1e20).state(after: 2.5e-12, from: Self.atZero))

    let paused = try #require(spring(to: 1.5).state(after: pause, from: thrown))

    let expected = try (0..<parts).reduce(thrown) { state, _ in
      try #require(spring(to: 1.5).state(after: pause / Double(parts), from: state))
    }
    let oneHundredth = 0.01
    #expect(abs(abs(paused.velocity / expected.velocity) - 1) < oneHundredth)
  }

  /// First it bounces between both boundaries, later off the upper one alone, and longer there.
  @Test func aSpringThatNoLongerReachesTheOtherBoundaryIsNotAtRestTooSoon() throws {
    let (farTarget, target, pause) = (1e8, 1e5, 2.0)
    // After the pause it goes 0.0419 back from its boundary, worked out bounce by bounce.
    let threshold = 0.0415
    func spring(to target: Double) -> NativeSwiftHeldSpring {
      NativeSwiftHeldSpring(
        boundaryMode: .lowerAndUpper, target: target, stopThreshold: threshold, stiffness: 1600,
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
