// Copyright (C) 2024 The Android Open Source Project. Licensed under the Apache License, Version 2.0.
// Ported from AndroidX VelocityEasing (androidx-main 66ea9cc404a4) so a paged scroll eases to rest on
// the reference player's curve: <https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/touch/VelocityEasing.java>.

import Foundation

/// A value moving at some velocity, brought to rest at a destination in one to three stages of
/// linearly changing velocity: AndroidX `VelocityEasing` without an end easing, as `TouchExpression`
/// uses it.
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
      return elapsed * NativeSwiftVelocityEasing.meanVelocity(startVelocity, velocity) + startPosition
    }
  }

  /// `config` moves a start that is already at the destination this far away, so it has a
  /// direction (VelocityEasing.java:138).
  private static let startNudgeOffTheDestination: Float = 1
  /// The velocity `config` gives a release at rest, towards the destination (VelocityEasing.java:150).
  private static let releaseAtRestVelocity: Float = 0.0001
  /// `rampUpCruseRampDown` gives the ramp up, the cruise and the ramp down a third of the time each.
  private static let equalStageCount: Float = 3
  /// A linear ramp between rest and a velocity covers this share of the distance cruising at that
  /// velocity would.
  private static let rampShareOfCruiseDistance: Float = 0.5
  /// `rampUpRampDown` re-plans ramps that end within this share of the time limit as two equal
  /// halves (VelocityEasing.java:233).
  private static let evenRampsTimeLimitShare: Float = 0.5
  /// `touchUp` allows `mMaxTime` for each `2 · mMaxVelocity` of distance (TouchExpression.java:571).
  private static let maximumVelocitiesPerMaximumTime: Float = 2

  private let stages: [Stage]
  /// Where the value comes to rest.
  let destination: Float
  /// How long the settle takes, in seconds.
  let duration: Float

  /// `TouchExpression.touchUp`'s configuration: the time its limits allow for the distance, at
  /// most ``NativeSwiftSettleLimits/longestSettleSeconds``.
  init(
    from position: Float, to destination: Float, velocity: Float, limits: NativeSwiftSettleLimits
  ) {
    let time = min(
      NativeSwiftSettleLimits.longestSettleSeconds,
      limits.maximumTime * abs(destination - position)
        / (Self.maximumVelocitiesPerMaximumTime * limits.maximumVelocity))
    self.init(
      from: position, to: destination, velocity: velocity, maximumTime: time,
      maximumAcceleration: limits.maximumAcceleration, maximumVelocity: limits.maximumVelocity)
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

  /// The mean of a linearly changing velocity: times the stage's time, the distance it covers.
  private static func meanVelocity(_ start: Float, _ end: Float) -> Float {
    (start + end) / 2
  }

  /// The sign `VelocityEasing` steers by, zero for zero: Swift's `sign` has no zero.
  private static func signum(_ value: Float) -> Float {
    switch value {
    case ..<0: -1
    case 0: 0
    default: 1
    }
  }

  private static func duration(of stages: [Stage]) -> Float {
    stages.last?.endTime ?? 0
  }

  /// Braking alone, when the velocity already points at the destination.
  private static func rampDown(
    from position: Float, to destination: Float, velocity: Float, maximumTime: Float
  ) -> [Stage]? {
    let timeToDestination = (destination - position) / meanVelocity(velocity, 0)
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
    let brakeDistance = meanVelocity(velocity, 0) * timeToBrake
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
      signum(acceleration)
      * (acceleration * distance + velocity * velocity * rampShareOfCruiseDistance).squareRoot()
    guard maximumVelocity / peakVelocity > 1 else { return nil }

    let fastest = rampUpAndDown(
      from: position, velocity: velocity, peakVelocity: peakVelocity, to: destination,
      rampUpTime: (peakVelocity - velocity) / acceleration,
      rampDownTime: peakVelocity / acceleration)
    let fastestDuration = duration(of: fastest)
    guard fastestDuration <= maximumTime else { return nil }

    let halfTime = fastestDuration / 2
    let planned =
      fastestDuration < maximumTime * evenRampsTimeLimitShare
      ? rampUpAndDown(
        from: position, velocity: velocity,
        peakVelocity: distance / halfTime - meanVelocity(velocity, 0), to: destination,
        rampUpTime: halfTime, rampDownTime: halfTime)
      : fastest
    return duration(of: planned) <= maximumTime ? planned : nil
  }

  private static func rampUpAndDown(
    from position: Float, velocity: Float, peakVelocity: Float, to destination: Float,
    rampUpTime: Float, rampDownTime: Float
  ) -> [Stage] {
    [
      Stage(
        startVelocity: velocity, endVelocity: peakVelocity, startPosition: position, startTime: 0,
        endTime: rampUpTime),
      Stage(
        startVelocity: peakVelocity, endVelocity: 0,
        startPosition: meanVelocity(velocity, peakVelocity) * rampUpTime + position,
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
    let cruiseTime = cruiseEndTime - rampUpEndTime
    let rampDownTime = maximumTime - cruiseEndTime
    // The distance is the start velocity's share of the ramp up plus the cruise velocity times the
    // stages' cruise-equivalent time; solved for the cruise velocity.
    let startVelocityDistance = meanVelocity(velocity, 0) * rampUpEndTime
    let cruiseEquivalentTime =
      rampUpEndTime * rampShareOfCruiseDistance + cruiseTime
      + rampDownTime * rampShareOfCruiseDistance
    let cruiseVelocity = (destination - position - startVelocityDistance) / cruiseEquivalentTime
    let rampUpDistance = meanVelocity(velocity, cruiseVelocity) * rampUpEndTime
    let cruiseDistance = cruiseVelocity * cruiseTime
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
