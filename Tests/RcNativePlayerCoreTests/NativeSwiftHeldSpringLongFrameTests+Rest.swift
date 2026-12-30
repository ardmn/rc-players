import Foundation
import Testing

@testable import RcNativePlayerCore

/// When a spring held at its boundary comes to rest, however long the frames are.
extension NativeSwiftHeldSpringLongFrameTests {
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
}
