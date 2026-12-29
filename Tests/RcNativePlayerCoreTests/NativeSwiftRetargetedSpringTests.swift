import Foundation
import Testing

@testable import RcNativePlayerCore

/// Springs of any description that get new targets on their way. Expected values: printed by
/// AndroidX 81a15b38f0c7, `FloatExpression` and `SpringStopEngine`.
extension NativeSwiftAnimationResolutionTests {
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
