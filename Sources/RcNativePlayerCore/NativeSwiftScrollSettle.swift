// Ported from AndroidX (Apache 2.0) androidx-main 66ea9cc4, remote-core TouchExpression.java and
// utilities/touch/VelocityEasing.java, so a paged scroll comes to rest as the reference player's does.

import Foundation

/// The touch expression inside a scroll modifier, as the decoder reads it: what a release of the
/// scroll needs to settle it on a stop.
struct NativeSwiftScrollStop: Sendable, Equatable {
  /// The float the touch expression writes: the scroll's position.
  let positionID: Int
  /// One of ``NativeSwiftTouchStopMode``.
  let mode: Int
  /// The expression mapping the touch point to the position, as float words.
  let expressionWords: [UInt32]
  let minimumWord: UInt32
  let maximumWord: UInt32
  /// The stop spec as float words: for even notches, the count and an optional notch maximum.
  let specWords: [UInt32]
  let limits: NativeSwiftSettleLimits

  /// Whether a release settles here: only even notches, and never in AndroidX's wrap mode (a
  /// minimum that names id 0), which a scroll does not use.
  var settlesOnEvenNotches: Bool {
    mode == NativeSwiftTouchStopMode.notchesEven
      && NativeSwiftFloatExpression.referenceID(minimumWord)
        != NativeSwiftTouchStopMode.wrapMinimumID
  }

  /// The settle a release starts (`TouchExpression.touchUp`), with every word resolved against
  /// the frame's `values`; nil when the stop does not settle.
  func settle(
    releasedWith sample: NativeSwiftPointerSample, values: [Int: Float], at time: TimeInterval
  ) throws -> NativeSwiftScrollSettle? {
    func resolve(_ word: UInt32) -> Float {
      NativeSwiftFloatExpression.resolve(word, values: values)
    }
    let position = values[positionID] ?? 0
    let maximum = resolve(maximumWord)
    let spec = specWords.map(resolve)
    let slope = try releaseSlope(sample, values: values)
    guard settlesOnEvenNotches, let count = spec.first,
      let destination = NativeSwiftEvenNotches.destination(
        from: position, slope: slope, minimum: resolve(minimumWord), maximum: maximum,
        count: count, notchMaximum: spec.count > 1 ? spec[1] : maximum)
    else { return nil }

    return NativeSwiftScrollSettle(
      easing: NativeSwiftVelocityEasing(
        from: position, to: destination, velocity: slope, limits: limits),
      releasedAt: time, minimumWord: minimumWord, maximumWord: maximumWord)
  }

  /// How fast the position moves with the finger at release: the expression at the release point
  /// and `slopeIntervalSeconds` further along the finger's velocity (`touchUp`'s slope).
  private func releaseSlope(_ sample: NativeSwiftPointerSample, values: [Int: Float]) throws
    -> Float
  {
    let interval = NativeSwiftScrollSettle.slopeIntervalSeconds
    func positionWithFinger(at x: Float, _ y: Float) throws -> Float {
      var fingerValues = values
      fingerValues[NativeSwiftSystemVariables.touchX] = x
      fingerValues[NativeSwiftSystemVariables.touchY] = y
      return try NativeSwiftFloatExpression.evaluate(
        expressionWords, values: fingerValues, opcode: NativeSwiftWireOpcode.touchExpression,
        offset: 0)
    }
    let atRelease = try positionWithFinger(at: sample.x, sample.y)
    let moved = try positionWithFinger(
      at: sample.x + sample.velocityX * interval, sample.y + sample.velocityY * interval)
    return (moved - atRelease) / interval
  }
}

/// The scrolls settling after a release, one per position slot, as each `TouchExpression` keeps its
/// own `mEasingToStop`.
struct NativeSwiftScrollSettles: Sendable {
  private var settlesByPositionID: [Int: NativeSwiftScrollSettle] = [:]

  var isEmpty: Bool { settlesByPositionID.isEmpty }

  mutating func start(_ settle: NativeSwiftScrollSettle, of positionID: Int) {
    settlesByPositionID[positionID] = settle
  }

  /// Ends the settle of `positionID`, if any: a write that is not the settle's own keeps its value,
  /// as `TouchExpression.apply` adopts an override.
  mutating func end(of positionID: Int) {
    settlesByPositionID[positionID] = nil
  }

  /// Ends the settle of `positionID` and returns where it has the scroll at `time`, or nil when
  /// it was not settling. `range` reads a minimum or maximum word's current value.
  mutating func stop(
    _ positionID: Int, at time: TimeInterval, range: (UInt32) -> Float
  ) -> Float? {
    settlesByPositionID.removeValue(forKey: positionID)?.position(at: time, range: range)
  }

  /// Each settling slot's position at `time`, ending every settle whose curve is over. O(s) in
  /// the settles, a handful.
  mutating func advance(to time: TimeInterval, range: (UInt32) -> Float) -> [Int: Float] {
    let positions = settlesByPositionID.mapValues { $0.position(at: time, range: range) }
    settlesByPositionID = settlesByPositionID.filter { !$0.value.isFinished(at: time) }
    return positions
  }
}

/// The limits `TouchExpression` hands `VelocityEasing`: a time scale and the largest acceleration
/// and velocity.
struct NativeSwiftSettleLimits: Sendable, Equatable {
  let maximumTime: Float
  let maximumAcceleration: Float
  let maximumVelocity: Float

  /// `TouchExpression`'s `mMaxTime`, `mMaxAcceleration` and `mMaxVelocity` defaults.
  static let androidXDefault = NativeSwiftSettleLimits(
    maximumTime: 1, maximumAcceleration: 5, maximumVelocity: 7)
  /// The longest settle `TouchExpression.touchUp` asks for, in seconds.
  static let longestSettleSeconds: Float = 2
  /// The easing spec carries limits only when it is at least this long and starts with a zero tag.
  private static let limitsSpecLength = 4

  init(maximumTime: Float, maximumAcceleration: Float, maximumVelocity: Float) {
    self.maximumTime = maximumTime
    self.maximumAcceleration = maximumAcceleration
    self.maximumVelocity = maximumVelocity
  }

  /// The limits an easing spec sets, as `TouchExpression`'s constructor reads them, else the
  /// defaults.
  init(easingSpec: [UInt32]) {
    let carriesLimits = easingSpec.count >= Self.limitsSpecLength && easingSpec[0] == 0
    let values = easingSpec.map(Float.init(bitPattern:))
    self =
      carriesLimits
      ? NativeSwiftSettleLimits(
        maximumTime: values[1], maximumAcceleration: values[2], maximumVelocity: values[3])
      : .androidXDefault
  }
}

/// Where a release comes to rest on even notches: `TouchExpression.getStopPosition`.
enum NativeSwiftEvenNotches {
  /// The fling carries the position half its slope further, clamped to the range, and that rounds
  /// to the nearest of `count` equal steps over `[minimum, notchMaximum]`, clamped to the range.
  /// Nil when the count truncates to zero, where AndroidX divides by zero and loads a NaN.
  static func destination(
    from position: Float, slope: Float, minimum: Float, maximum: Float, count: Float,
    notchMaximum: Float
  ) -> Float? {
    let wholeCount = truncatedToInt32(count)
    guard wholeCount != 0 else { return nil }

    let target = min(max(position + slope / 2, minimum), maximum)
    let step = (notchMaximum - minimum) / wholeCount
    let notchIndex = truncatedToInt32(0.5 + (target - minimum) / step)
    return min(max(minimum + step * notchIndex, minimum), maximum)
  }

  /// `value` truncated toward zero and saturated to 32 bits, NaN as zero: what a Java `(int)` cast
  /// leaves of a float.
  static func truncatedToInt32(_ value: Float) -> Float {
    guard !value.isNaN else { return 0 }
    return min(max(value, Float(Int32.min)), Float(Int32.max)).rounded(.towardZero)
  }
}

/// One scroll settling after its release: `TouchExpression`'s `mEasyTouch` while `mEasingToStop`.
struct NativeSwiftScrollSettle: Sendable, Equatable {
  /// The step `touchUp` measures the release's slope over, in seconds (its `dt`).
  static let slopeIntervalSeconds: Float = 0.0001

  let easing: NativeSwiftVelocityEasing
  /// When the finger let go, on the session's frame clock: `mTouchUpTime`.
  let releasedAt: TimeInterval
  let minimumWord: UInt32
  let maximumWord: UInt32

  /// The position at `time`, held inside `[minimum, maximum]` as `apply` holds it.
  func position(at time: TimeInterval, minimum: Float, maximum: Float) -> Float {
    min(max(easing.position(at: elapsed(at: time)), minimum), maximum)
  }

  /// The position at `time`, inside the range its words name now, as `range` reads them.
  func position(at time: TimeInterval, range: (UInt32) -> Float) -> Float {
    position(at: time, minimum: range(minimumWord), maximum: range(maximumWord))
  }

  /// Whether the frame at `time` is past the curve: `apply` ends the settle once
  /// `getDuration() < time`.
  func isFinished(at time: TimeInterval) -> Bool {
    easing.duration < elapsed(at: time)
  }

  /// Seconds since the release; a frame stamped before it reads the release itself.
  private func elapsed(at time: TimeInterval) -> Float {
    Float(max(time - releasedAt, 0))
  }
}

/// AndroidX `VelocityEasing` without an end easing (`TouchExpression` passes none): a value moving
/// at a velocity brought to rest at a destination in up to three linear-velocity stages.
struct NativeSwiftVelocityEasing: Sendable, Equatable {
  private struct Stage: Sendable, Equatable {
    var startVelocity: Float
    var startPosition: Float
    var startTime: Float
    var endTime: Float
    var deltaVelocity: Float

    init(
      startVelocity: Float, startPosition: Float, startTime: Float, endVelocity: Float,
      endTime: Float
    ) {
      self.startVelocity = startVelocity
      self.startPosition = startPosition
      self.startTime = startTime
      self.endTime = endTime
      deltaVelocity = endVelocity - startVelocity
    }

    func position(at time: Float) -> Float {
      let elapsed = time - startTime
      let velocity = startVelocity + deltaVelocity * (elapsed / (endTime - startTime))
      return elapsed * (startVelocity + velocity) / 2 + startPosition
    }
  }

  /// The nudge `config` gives a zero velocity so the stage arithmetic has a direction.
  private static let restingVelocity: Float = 0.0001

  private var stages: [Stage] = []
  /// Where the value comes to rest.
  let destination: Float
  /// How long the settle takes, in seconds.
  private(set) var duration: Float = 0

  /// `TouchExpression.touchUp`'s configuration: `maximumTime · |distance| / (2 · maximumVelocity)`
  /// seconds, at most ``NativeSwiftSettleLimits/longestSettleSeconds``.
  init(
    from position: Float, to destination: Float, velocity: Float, limits: NativeSwiftSettleLimits
  ) {
    let time = min(
      NativeSwiftSettleLimits.longestSettleSeconds,
      limits.maximumTime * abs(destination - position) / (2 * limits.maximumVelocity))
    self.init(
      from: position, to: destination, velocity: velocity, maximumTime: time,
      maximumAcceleration: limits.maximumAcceleration, maximumVelocity: limits.maximumVelocity)
  }

  /// `VelocityEasing.config`, stage for stage.
  init(
    from currentPosition: Float, to destination: Float, velocity currentVelocity: Float,
    maximumTime: Float, maximumAcceleration: Float, maximumVelocity: Float
  ) {
    let position = currentPosition == destination ? currentPosition + 1 : currentPosition
    self.destination = destination
    let direction = Self.signum(destination - position)
    let velocity = currentVelocity == 0 ? Self.restingVelocity * direction : currentVelocity
    let maxA = maximumAcceleration * direction
    let maxV = maximumVelocity * direction
    if !rampDown(position, destination, velocity, maximumTime),
      !cruiseThenRampDown(position, destination, velocity, maximumTime, maxA),
      !rampUpRampDown(position, destination, velocity, maxA, maxV, maximumTime)
    {
      rampUpCruiseRampDown(position, destination, velocity, maximumTime)
    }
  }

  /// The sign `VelocityEasing` steers by, zero for zero: Swift's `sign` has no zero.
  private static func signum(_ value: Float) -> Float {
    value > 0 ? 1 : (value < 0 ? -1 : 0)
  }

  /// The value `time` seconds after the release: `VelocityEasing.getPos`.
  func position(at time: Float) -> Float {
    stages.first { $0.endTime > time }?.position(at: time) ?? destination
  }

  private mutating func rampDown(
    _ position: Float, _ destination: Float, _ velocity: Float, _ maximumTime: Float
  ) -> Bool {
    let timeToDestination = 2 * ((destination - position) / velocity)
    guard timeToDestination > 0, timeToDestination <= maximumTime else { return false }

    stages = [
      Stage(
        startVelocity: velocity, startPosition: position, startTime: 0, endVelocity: 0,
        endTime: timeToDestination)
    ]
    duration = timeToDestination
    return true
  }

  private mutating func cruiseThenRampDown(
    _ position: Float, _ destination: Float, _ velocity: Float, _ maximumTime: Float,
    _ maxA: Float
  ) -> Bool {
    let timeToBrake = velocity / maxA
    let brakeDistance = velocity * timeToBrake / 2
    let cruiseDistance = destination - position - brakeDistance
    let cruiseTime = cruiseDistance / velocity
    let totalTime = cruiseTime + timeToBrake
    guard totalTime > 0, totalTime < maximumTime else { return false }

    stages = [
      Stage(
        startVelocity: velocity, startPosition: position, startTime: 0, endVelocity: velocity,
        endTime: cruiseTime),
      Stage(
        startVelocity: velocity, startPosition: position + cruiseDistance, startTime: cruiseTime,
        endVelocity: 0, endTime: totalTime),
    ]
    duration = totalTime
    return true
  }

  private mutating func rampUpRampDown(
    _ position: Float, _ destination: Float, _ velocity: Float, _ maxA: Float, _ maxV: Float,
    _ maximumTime: Float
  ) -> Bool {
    var peak =
      Self.signum(maxA) * (maxA * (destination - position) + velocity * velocity / 2).squareRoot()
    guard maxV / peak > 1 else { return false }

    var rampUp = (peak - velocity) / maxA
    var rampUpEnd = (peak + velocity) * rampUp / 2 + position
    var rampDown = peak / maxA
    setTwoStages(velocity, position, peak, rampUpEnd, rampUp, rampDown, destination)
    guard duration <= maximumTime else { return false }

    if duration < maximumTime / 2 {
      rampUp = duration / 2
      rampDown = rampUp
      peak = (2 * (destination - position) / rampUp - velocity) / 2
      rampUpEnd = (peak + velocity) * rampUp / 2 + position
      setTwoStages(velocity, position, peak, rampUpEnd, rampUp, rampDown, destination)
      guard duration <= maximumTime else { return false }
    }
    return true
  }

  private mutating func setTwoStages(
    _ velocity: Float, _ position: Float, _ peak: Float, _ rampUpEnd: Float, _ rampUp: Float,
    _ rampDown: Float, _ destination: Float
  ) {
    stages = [
      Stage(
        startVelocity: velocity, startPosition: position, startTime: 0, endVelocity: peak,
        endTime: rampUp),
      Stage(
        startVelocity: peak, startPosition: rampUpEnd, startTime: rampUp, endVelocity: 0,
        endTime: rampDown + rampUp),
    ]
    duration = rampDown + rampUp
  }

  private mutating func rampUpCruiseRampDown(
    _ position: Float, _ destination: Float, _ velocity: Float, _ maximumTime: Float
  ) {
    let firstEnd = maximumTime / 3
    let secondEnd = firstEnd * 2
    let distance = destination - position
    let cruise =
      (2 * distance - velocity * firstEnd)
      / (firstEnd + 2 * (secondEnd - firstEnd) + (maximumTime - secondEnd))
    let firstDistance = (velocity + cruise) * firstEnd / 2
    let secondDistance = (cruise + cruise) * (secondEnd - firstEnd) / 2
    stages = [
      Stage(
        startVelocity: velocity, startPosition: position, startTime: 0, endVelocity: cruise,
        endTime: firstEnd),
      Stage(
        startVelocity: cruise, startPosition: position + firstDistance, startTime: firstEnd,
        endVelocity: cruise, endTime: secondEnd),
      Stage(
        startVelocity: cruise, startPosition: position + firstDistance + secondDistance,
        startTime: secondEnd, endVelocity: 0, endTime: maximumTime),
    ]
    duration = maximumTime
  }
}
