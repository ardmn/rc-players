import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs thrown against both their boundaries. Expected values: the spring's equation solved exactly
/// from bounce to bounce, where a bounce turns the velocity around and adds none.
extension NativeSwiftAnimationResolutionTests {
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
    // Both boundaries, 19 times in the last frame: too many to play them all.
    ThrownSpring(
      stiffness: 1400, damping: 0, boundaryMode: .lowerAndUpper, start: 0,
      frames: [
        SpringFrame(0, target: 1e6, 0), SpringFrame(0.00002, target: 1e6, 0.28),
        SpringFrame(0.00072, target: -10, 0),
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
    // In so short a time the cosine of its swing is 1 but for the last digits.
    ThrownSpring(
      stiffness: 100, damping: 2, boundaryMode: .upper, start: 0.5,
      frames: [SpringFrame(0, target: 1e14, 0.5), SpringFrame(0x1p-23, target: 1e14, 0.503126)]),
    // After a pause of 850 bounces it leaves its boundary as fast as at the first one.
    ThrownSpring(
      stiffness: 1600, damping: 0, boundaryMode: .upper, start: 0,
      frames: [
        SpringFrame(0, target: heldTarget, 0), SpringFrame(60, target: heldTarget, 1),
        SpringFrame(60.015625, target: heldTarget, 0.345511),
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
}
