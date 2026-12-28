import Testing

@testable import RcNativePlayerCore

/// Springs that stop far from their target, or at speed. Expected values: printed by AndroidX
/// 81a15b38f0c7, `FloatExpression` and `SpringStopEngine`.
extension NativeSwiftAnimationResolutionTests {
  private static let springsWithATargetNearerThanTheThreshold = [
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.05, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(target: 0.04, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.05, boundaryMode: .upper, start: 0.5,
      legs: [
        SpringLeg(target: 0.54, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(target: 0.25, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0.5,
      legs: [
        SpringLeg(target: 0.75, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(target: 0.5, every: 0.016, restingFrames: 3)
      ]),
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .lowerAndUpper, start: 0.5,
      legs: [
        SpringLeg(target: 1, every: 0.016, restingFrames: 3)
      ]),
  ]

  @Test(arguments: springsWithATargetNearerThanTheThreshold)
  func aRestingSpringTakesATargetNearerThanItsThresholdAtOnce(spring: RetargetedSpring) throws {
    try Self.expectAndroidXsFrames(of: spring)
  }

  /// A spring stops on its target but keeps its velocity, which the next target finds.
  private static let springsRetargetedRightAfterTheyStop = [
    // Free.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.05, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.096,
          moving: [
            0, 0.356199, 0.973995, 1.338159, 1.323553, 1.105492, 0.914488, 0.862575, 0.922523,
            1.006473, 1.049468,
          ], restingFrames: 1),
        SpringLeg(target: 2, every: 0.096, moving: [1, 1.351722, 1.969904]),
      ]),
    // Free, and called back.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048,
          moving: [
            0, 0.102903, 0.356204, 0.672531, 0.974002, 1.205141, 1.338163, 1.3715, 1.32355, 1.22407,
          ], restingFrames: 1),
        SpringLeg(target: 0, every: 0.048, moving: [1, 0.832272, 0.543098]),
      ]),
    // Free, called back after a frame at rest.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048,
          moving: [
            0, 0.102903, 0.356204, 0.672531, 0.974002, 1.205141, 1.338163, 1.3715, 1.32355, 1.22407,
          ], restingFrames: 2),
        SpringLeg(target: 0, every: 0.048, moving: [1, 0.854551, 0.577706]),
      ]),
    // Free, to a target nearer than the threshold.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048,
          moving: [
            0, 0.102903, 0.356204, 0.672531, 0.974002, 1.205141, 1.338163, 1.3715, 1.32355, 1.22407,
          ], restingFrames: 1),
        SpringLeg(target: 1.2, every: 0.048, restingFrames: 3),
      ]),
    // Free, stopped at speed.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048, moving: [0, 0.102903, 0.356204, 0.672531, 0.974002],
          restingFrames: 1),
        SpringLeg(target: 0, every: 0.048, moving: [1, 0.998256, 0.80094]),
      ]),
    // Free and stiff.
    RetargetedSpring(
      stiffness: 1400, damping: 1, stopThreshold: 0.505, boundaryMode: .none, start: 0,
      legs: [
        SpringLeg(
          target: 0.6, every: 0.05,
          moving: [0, 0.765319, 1.075515, 0.16886, 0.396004, 1.127608, 0.490157, 0.161393],
          restingFrames: 1),
        SpringLeg(target: 0, every: 0.05, moving: [0.6, -0.258433, -0.421884]),
      ]),
    // Bounded.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.05, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.75, every: 0.096,
          moving: [
            0, 0.267149, 0.730496, 0.996194, 0.82064, 0.676135, 0.642808, 0.693596, 0.758729,
          ], restingFrames: 1),
        SpringLeg(target: 0.2, every: 0.096, moving: [0.75, 0.555654, 0.215732]),
      ]),
    // Bounded, stopped after its turn.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.75, every: 0.048,
          moving: [0, 0.077178, 0.267153, 0.504398, 0.730502, 0.903856], restingFrames: 1),
        SpringLeg(target: 0.2, every: 0.048, moving: [0.75, 0.656382, 0.496578]),
      ]),
    // Bounded on both sides.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .lowerAndUpper, start: 0,
      legs: [
        SpringLeg(
          target: 0.75, every: 0.048, moving: [0, 0.077178, 0.267153, 0.504398], restingFrames: 1),
        SpringLeg(target: 0.2, every: 0.048, moving: [0.75, 0.805863, 0.728785]),
      ]),
    // Stiff, hardly damped and bounded.
    RetargetedSpring(
      stiffness: 1400, damping: 1, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.6, every: 0.1,
          moving: [
            0, 0.279421, 0.853246, 0.645512, 0.165052, 0.528427, 0.882271, 0.214842, 0.904446,
            0.470307, 0.528239, 0.830066,
          ], restingFrames: 1),
        SpringLeg(target: 0.1, every: 0.1, moving: [0.6, -0.313779, 0.297511]),
      ]),
    // The same, stopped at speed.
    RetargetedSpring(
      stiffness: 1400, damping: 1, stopThreshold: 0.505, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.6, every: 0.016,
          moving: [
            0, 0.103783, 0.37712, 0.723015, 0.978727, 0.680249, 0.358821, 0.125706, 0.05993,
            0.181529, 0.445576, 0.75871, 0.987588, 0.729901,
          ], restingFrames: 1),
        SpringLeg(target: 0.1, every: 0.016, moving: [0.6, 0.298567, -0.066589]),
      ]),
    // The same, to a target nearer than the threshold.
    RetargetedSpring(
      stiffness: 1400, damping: 1, stopThreshold: 0.505, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.6, every: 0.05, moving: [0, 0.765319, 0.28728, 0.268207, 0.868357],
          restingFrames: 1),
        SpringLeg(target: 0.1, every: 0.05, restingFrames: 3),
      ]),
  ]

  @Test(arguments: springsRetargetedRightAfterTheyStop)
  func aSpringThatHasJustStoppedTakesItsVelocityToTheNextTarget(spring: RetargetedSpring) throws {
    try Self.expectAndroidXsFrames(of: spring)
  }

  private static let springsWithATargetAtTheirBoundary = [
    // On the upper boundary.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048,
          moving: [
            0, 0.102903, 0.356204, 0.672531, 0.974002, 0.794859, 0.661837, 0.628501, 0.67645,
            0.775931,
          ], restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [1, 0.883725, 0.7212]),
      ]),
    // On it, then to a target nearer than the threshold.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048, moving: [0, 0.102903, 0.356204, 0.672531, 0.974002],
          restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [1], restingFrames: 2),
      ]),
    // On the lower boundary.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .lower, start: 1,
      legs: [
        SpringLeg(
          target: 0, every: 0.048,
          moving: [
            1, 0.897096, 0.643797, 0.327469, 0.025998, 0.205141, 0.338163, 0.371499, 0.32355,
            0.224069,
          ], restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [0, 0.116276, 0.2788]),
      ]),
    // From one boundary to the other and back.
    RetargetedSpring(
      stiffness: 400, damping: 4, stopThreshold: 0.3, boundaryMode: .lowerAndUpper, start: 0,
      legs: [
        SpringLeg(
          target: 1, every: 0.048,
          moving: [
            0, 0.400802, 0.803426, 0.299215, 0.426909, 0.977024, 0.551133, 0.510047, 0.856352,
            0.746368, 0.615313, 0.805677, 0.886417,
          ], restingFrames: 1),
        SpringLeg(target: 0, every: 0.048, moving: [1, 0.584756, 0.211728]),
      ]),
    // Just inside it.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.95, every: 0.048,
          moving: [
            0, 0.097758, 0.338393, 0.638904, 0.925302, 0.850351, 0.702697, 0.640549, 0.654714,
          ], restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [0.95, 0.849938, 0.706204]),
      ]),
    // Just inside it, nearer than the first frame beyond it.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.505, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 0.99, every: 0.048, moving: [0, 0.101874, 0.352641, 0.665805, 0.964262],
          restingFrames: 1),
        SpringLeg(target: 0.5, every: 0.048, moving: [0.99], restingFrames: 2),
      ]),
    // Just beyond it.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1.05, every: 0.048,
          moving: [
            0, 0.108049, 0.374014, 0.706157, 0.977333, 0.745985, 0.632221, 0.628956, 0.70918,
            0.83625,
          ], restingFrames: 1, landsBeyondBoundary: true),
        SpringLeg(target: 0.5, every: 0.048, moving: [1.05, 0.970999, 0.894531]),
      ]),
    // Stops beyond it, where the next frame turns it back.
    RetargetedSpring(
      stiffness: 100, damping: 6, stopThreshold: 0.3, boundaryMode: .upper, start: 0,
      legs: [
        SpringLeg(
          target: 1.2, every: 0.048,
          moving: [
            0, 0.123484, 0.427444, 0.807037, 0.839886, 0.634679, 0.591822, 0.679106, 0.846827,
            0.959333, 0.835569, 0.814332, 0.874135, 0.982958, 0.922025, 1.2, 0.822575, 0.913502,
          ])
      ]),
  ]

  @Test(arguments: springsWithATargetAtTheirBoundary)
  func aSpringStopsAtItsBoundaryAndLeavesIt(spring: RetargetedSpring) throws {
    try Self.expectAndroidXsFrames(of: spring)
  }
}
