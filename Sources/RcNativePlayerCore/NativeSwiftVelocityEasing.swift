// Copyright (C) 2024 The Android Open Source Project. Licensed under the Apache License, Version 2.0.
// Ported from AndroidX VelocityEasing (androidx-main 66ea9cc404a4) so a paged scroll eases to rest on
// the reference player's curve: <https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/touch/VelocityEasing.java>.

import Foundation

/// A value moving at some velocity, brought to rest at a destination in one to three stages of
/// linearly changing velocity: AndroidX `VelocityEasing` as `TouchExpression` uses it.
struct NativeSwiftVelocityEasing: Sendable, Equatable {
  /// A stretch of time over which the velocity changes linearly (`VelocityEasing.Stage`).
  private struct Stage: Sendable, Equatable {
    let startVelocity: Float
    let endVelocity: Float
    let startPosition: Float
    let startTime: Float
    let endTime: Float

    func position(at time: Float) -> Float {
      let elapsed = time - startTime
      let progress = elapsed / (endTime - startTime)
      let velocity = startVelocity + (endVelocity - startVelocity) * progress
      return NativeSwiftVelocityEasing.distance(from: startVelocity, to: velocity, over: elapsed)
        + startPosition
    }
  }

  /// `config` moves a start that is already at the destination this far away, so it has a
  /// direction (VelocityEasing.java:138).
  private static let startNudgeOffTheDestination: Float = 1
  /// The velocity `config` gives a release at rest, towards the destination (VelocityEasing.java:150).
  private static let releaseAtRestVelocity: Float = 0.0001
  /// `rampUpCruseRampDown` gives the ramp up, the cruise and the ramp down a third of the time each
  /// (VelocityEasing.java:269).
  private static let equalStageCount: Float = 3
  /// Braking linearly to rest takes twice as long as cruising the distance (VelocityEasing.java:168).
  private static let brakeTimePerCruiseTime: Float = 2
  /// `rampUpRampDown` re-plans ramps that end within this share of the time limit as two equal
  /// halves (VelocityEasing.java:233).
  private static let evenRampsTimeLimitShare: Float = 0.5

  private let stages: [Stage]
  /// Where the value comes to rest.
  let destination: Float
  /// How long the settle takes, in seconds.
  let duration: Float

  /// `TouchExpression.touchUp`'s configuration, within the time its limits allow for the distance.
  /// Limits whose curve is not finite snap to the destination, where AndroidX's settle would write
  /// a NaN or never end.
  init(
    from position: Float, to destination: Float, velocity: Float, limits: NativeSwiftSettleLimits
  ) {
    let timeLimit = limits.touchUpTimeLimit(forDistance: destination - position)
    let configured = Self(
      from: position, to: destination, velocity: velocity, maximumTime: timeLimit,
      maximumAcceleration: limits.maximumAcceleration, maximumVelocity: limits.maximumVelocity)
    self = configured.isFinite ? configured : Self(snappingTo: destination)
  }

  /// Already at `destination`, and over at once.
  private init(snappingTo destination: Float) {
    stages = []
    self.destination = destination
    duration = 0
  }

  /// Whether every stage and the duration are finite numbers, so no frame reads a NaN.
  private var isFinite: Bool {
    duration.isFinite
      && stages.allSatisfy { stage in
        [
          stage.startVelocity, stage.endVelocity, stage.startPosition, stage.startTime,
          stage.endTime,
        ]
        .allSatisfy(\.isFinite)
      }
  }

  /// `VelocityEasing.config`: the first plan that fits the time limit, in AndroidX's order.
  init(
    from currentPosition: Float, to destination: Float, velocity currentVelocity: Float,
    maximumTime: Float, maximumAcceleration: Float, maximumVelocity: Float
  ) {
    let position =
      currentPosition == destination
      ? currentPosition + Self.startNudgeOffTheDestination : currentPosition
    let direction = Self.signum(destination - position)
    let velocity =
      currentVelocity == 0 ? Self.releaseAtRestVelocity * direction : currentVelocity
    let directedAcceleration = maximumAcceleration * direction
    let stages =
      Self.rampDown(from: position, to: destination, velocity: velocity, maximumTime: maximumTime)
      ?? Self.cruiseThenRampDown(
        from: position, to: destination, velocity: velocity, maximumTime: maximumTime,
        acceleration: directedAcceleration)
      ?? Self.rampUpRampDown(
        from: position, to: destination, velocity: velocity, maximumTime: maximumTime,
        acceleration: directedAcceleration, maximumVelocity: maximumVelocity * direction)
      ?? Self.rampUpCruiseRampDown(
        from: position, to: destination, velocity: velocity, maximumTime: maximumTime)
    self.stages = stages
    self.destination = destination
    duration = Self.duration(of: stages)
  }

  /// The value `time` seconds after the release: `VelocityEasing.getPos`.
  func position(at time: Float) -> Float {
    stages.first { $0.endTime > time }?.position(at: time) ?? destination
  }

  /// The distance covered while the velocity changes linearly: the trapezoid under the velocity,
  /// in AndroidX's operation order so it overflows where AndroidX does.
  private static func distance(from startVelocity: Float, to endVelocity: Float, over time: Float)
    -> Float
  {
    (startVelocity + endVelocity) * time / 2
  }

  /// Java's `Math.signum`, which `VelocityEasing` steers by: ±1, or a zero or NaN unchanged, so a
  /// negative zero keeps its sign. Swift's `sign` has no zero.
  private static func signum(_ value: Float) -> Float {
    switch value {
    case ..<0: -1
    case let positive where positive > 0: 1
    default: value
    }
  }

  private static func duration(of stages: [Stage]) -> Float {
    stages.last?.endTime ?? 0
  }

  /// Braking alone, when the velocity already points at the destination.
  private static func rampDown(
    from position: Float, to destination: Float, velocity: Float, maximumTime: Float
  ) -> [Stage]? {
    let timeToDestination = brakeTimePerCruiseTime * ((destination - position) / velocity)
    guard timeToDestination > 0, timeToDestination <= maximumTime else { return nil }

    return [
      Stage(
        startVelocity: velocity, endVelocity: 0, startPosition: position, startTime: 0,
        endTime: timeToDestination)
    ]
  }

  /// Cruising at the velocity, then braking at the largest acceleration.
  private static func cruiseThenRampDown(
    from position: Float, to destination: Float, velocity: Float, maximumTime: Float,
    acceleration: Float
  ) -> [Stage]? {
    let timeToBrake = velocity / acceleration
    let brakeDistance = distance(from: velocity, to: 0, over: timeToBrake)
    let cruiseDistance = destination - position - brakeDistance
    let cruiseTime = cruiseDistance / velocity
    let totalTime = cruiseTime + timeToBrake
    guard totalTime > 0, totalTime < maximumTime else { return nil }

    return [
      Stage(
        startVelocity: velocity, endVelocity: velocity, startPosition: position, startTime: 0,
        endTime: cruiseTime),
      Stage(
        startVelocity: velocity, endVelocity: 0, startPosition: position + cruiseDistance,
        startTime: cruiseTime, endTime: totalTime),
    ]
  }

  /// Speeding up to a peak and braking, at the largest acceleration or, when that is done within
  /// half the time limit, over two equal halves of its time.
  private static func rampUpRampDown(
    from position: Float, to destination: Float, velocity: Float, maximumTime: Float,
    acceleration: Float, maximumVelocity: Float
  ) -> [Stage]? {
    let distance = destination - position
    // peak² = a·d + v²/2: the ramp up and the ramp down together cover the distance.
    let peakVelocity =
      signum(acceleration) * (acceleration * distance + velocity * velocity / 2).squareRoot()
    guard maximumVelocity / peakVelocity > 1 else { return nil }

    let atMaximumAcceleration = rampUpAndDown(
      from: position, velocity: velocity, peakVelocity: peakVelocity,
      rampUpTime: (peakVelocity - velocity) / acceleration,
      rampDownTime: peakVelocity / acceleration)
    let fastestDuration = duration(of: atMaximumAcceleration)
    // AndroidX rejects only a longer duration, so a NaN one passes (VelocityEasing.java:230).
    guard !(fastestDuration > maximumTime) else { return nil }

    // Two equal halves keep the duration, so the time limit still holds.
    let halfTime = fastestDuration / 2
    // Solves d = (v + peak)·t/2 + peak·t/2 for the peak.
    let evenPeakVelocity = (2 * distance / halfTime - velocity) / 2
    let inEqualHalves = rampUpAndDown(
      from: position, velocity: velocity, peakVelocity: evenPeakVelocity, rampUpTime: halfTime,
      rampDownTime: halfTime)
    return fastestDuration < maximumTime * evenRampsTimeLimitShare
      ? inEqualHalves : atMaximumAcceleration
  }

  private static func rampUpAndDown(
    from position: Float, velocity: Float, peakVelocity: Float, rampUpTime: Float,
    rampDownTime: Float
  ) -> [Stage] {
    [
      Stage(
        startVelocity: velocity, endVelocity: peakVelocity, startPosition: position, startTime: 0,
        endTime: rampUpTime),
      Stage(
        startVelocity: peakVelocity, endVelocity: 0,
        startPosition: distance(from: velocity, to: peakVelocity, over: rampUpTime) + position,
        startTime: rampUpTime, endTime: rampDownTime + rampUpTime),
    ]
  }

  /// A ramp up, a cruise and a ramp down of equal times, filling the whole time limit.
  private static func rampUpCruiseRampDown(
    from position: Float, to destination: Float, velocity: Float, maximumTime: Float
  ) -> [Stage] {
    let stageTime = maximumTime / equalStageCount
    let rampUpEndTime = stageTime
    let cruiseEndTime = rampUpEndTime + stageTime
    let cruiseTime = cruiseEndTime - rampUpEndTime  // AndroidX's `dt2`, kept for its float order
    let rampDownTime = maximumTime - cruiseEndTime
    // Solves d = (v + c)·t₁/2 + c·t₂ + c·t₃/2 for the cruise velocity c.
    let cruiseVelocity =
      (2 * (destination - position) - velocity * rampUpEndTime)
      / (rampUpEndTime + 2 * cruiseTime + rampDownTime)
    let rampUpDistance = distance(from: velocity, to: cruiseVelocity, over: rampUpEndTime)
    let cruiseDistance = distance(from: cruiseVelocity, to: cruiseVelocity, over: cruiseTime)
    return [
      Stage(
        startVelocity: velocity, endVelocity: cruiseVelocity, startPosition: position,
        startTime: 0, endTime: rampUpEndTime),
      Stage(
        startVelocity: cruiseVelocity, endVelocity: cruiseVelocity,
        startPosition: position + rampUpDistance, startTime: rampUpEndTime,
        endTime: cruiseEndTime),
      Stage(
        startVelocity: cruiseVelocity, endVelocity: 0,
        startPosition: position + rampUpDistance + cruiseDistance, startTime: cruiseEndTime,
        endTime: maximumTime),
    ]
  }
}
