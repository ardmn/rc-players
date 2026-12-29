import Foundation

/// AndroidX `FloatAnimation` easing ids, from the authoritative Easing wire implementation.
public enum NativeSwiftFloatEasingType: UInt32, Sendable {
  case cubicStandard = 1
  case cubicAccelerate = 2
  case cubicDecelerate = 3
  case cubicLinear = 4
  case cubicAnticipate = 5
  case cubicOvershoot = 6
  case cubicCustom = 11
  case splineCustom = 12
  case easeOutBounce = 13
  case easeOutElastic = 14

  var acceptsParameters: Bool {
    self == .cubicCustom || self == .splineCustom
  }
}

enum NativeSwiftFloatDirectionalSnap: Int {
  case none = 0
  case snapOnDecrease = 1
  case snapOnIncrease = 2
}

/// Known spring boundary modes are the two independent edge flags and their combination.
enum NativeSwiftSpringBoundaryMode: Int {
  case none = 0
  case lower = 1
  case upper = 2
  case lowerAndUpper = 3

  var includesLower: Bool { self == .lower || self == .lowerAndUpper }
  var includesUpper: Bool { self == .upper || self == .lowerAndUpper }

  func allows(_ position: Double) -> Bool { nearestAllowed(to: position) == position }

  /// `position`, or the boundary before it.
  func nearestAllowed(to position: Double) -> Double {
    if includesLower, position < 0 { return 0 }
    return includesUpper && position > 1 ? 1 : position
  }
}

enum NativeSwiftFloatAnimationMetadata {
  static let springMarker: Float = 0
  static let springDescriptorWordCount = 5
  static let easingTypeMask: UInt32 = 0xff
  static let wrapFlag: UInt32 = 1 << 8
  static let initialValueFlag: UInt32 = 1 << 9
  static let directionalSnapShift = 10
  static let directionalSnapMask: UInt32 = 0x3
  static let propagationFlag: UInt32 = 1 << 12
  static let parameterCountShift = 16
}

/// Stateful evaluator for AndroidX's optional animation payload on a float expression.
final class NativeSwiftFloatAnimationRuntime {
  private enum Curve {
    case cubic(Float, Float, Float, Float)
    case bounce
    case elastic
    case spline(NativeSwiftMonotonicCurve)

    func value(at x: Float) -> Float {
      switch self {
      case .cubic(let x1, let y1, let x2, let y2):
        return Self.cubic(x, x1: x1, y1: y1, x2: x2, y2: y2)
      case .bounce:
        let n: Float = 7.5625
        let d: Float = 2.75
        if x < 0 { return 0 }
        if x < 1 / d { return (n * x * x + x) / (1 + 1 / d) }
        if x < 2 / d {
          let t = x - 1.5 / d
          return n * t * t + 0.75
        }
        if x < 2.5 / d {
          let t = x - 2.25 / d
          return n * t * t + 0.9375
        }
        if x <= 1 {
          let t = x - 2.625 / d
          return n * t * t + 0.984375
        }
        return 1
      case .elastic:
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        return powf(2, -10 * x) * sinf((x * 10 - 0.75) * (2 * .pi / 3)) + 1
      case .spline(let curve):
        return x < 0 ? 0 : (x > 1 ? 1 : curve.value(at: Double(x)))
      }
    }

    private static func cubic(
      _ x: Float, x1: Float, y1: Float, x2: Float, y2: Float
    ) -> Float {
      if x <= 0 { return 0 }
      if x >= 1 { return 1 }
      func coordinate(_ t: Float, _ first: Float, _ second: Float) -> Float {
        let inverse = 1 - t
        return first * 3 * inverse * inverse * t
          + second * 3 * inverse * t * t + t * t * t
      }
      var t: Float = 0.5
      var range: Float = 0.5
      while range > 0.01 {
        let tx = coordinate(t, x1, x2)
        range *= 0.5
        if tx < x { t += range } else { t -= range }
      }
      let lowerX = coordinate(t - range, x1, x2)
      let upperX = coordinate(t + range, x1, x2)
      let lowerY = coordinate(t - range, y1, y2)
      let upperY = coordinate(t + range, y1, y2)
      guard upperX != lowerX else { return lowerY }
      return (upperY - lowerY) * (x - lowerX) / (upperX - lowerX) + lowerY
    }
  }

  /// `easingType`'s curve at `fraction` of its duration, as `FloatAnimation` eases a value that
  /// names a preset curve and no parameters: the cubic presets, bounce and elastic. A type that
  /// needs parameters, or one the reference does not define, eases on the standard curve, which is
  /// the curve a `FloatAnimation` starts with and keeps when `create` matches no type.
  static func easedFraction(_ fraction: Float, easingType: Int) -> Float {
    let type = NativeSwiftFloatEasingType(rawValue: UInt32(truncatingIfNeeded: max(easingType, 0)))
    return (type.flatMap(presetCurve) ?? standardCurve).value(at: fraction)
  }

  private static let standardCurve = Curve.cubic(0.4, 0, 0.2, 1)

  /// The curve a preset easing type names, or nil for one that takes parameters.
  private static func presetCurve(_ type: NativeSwiftFloatEasingType) -> Curve? {
    switch type {
    case .cubicStandard: return standardCurve
    case .cubicAccelerate: return .cubic(0.4, 0.05, 0.8, 0.7)
    case .cubicDecelerate: return .cubic(0, 0, 0.2, 0.95)
    case .cubicLinear: return .cubic(1, 1, 0, 0)
    case .cubicAnticipate: return .cubic(0.36, 0, 0.66, -0.56)
    case .cubicOvershoot: return .cubic(0.34, 1.56, 0.64, 1)
    case .easeOutBounce: return .bounce
    case .easeOutElastic: return .elastic
    case .cubicCustom, .splineCustom: return nil
    }
  }

  private let duration: Float
  private let curve: Curve?
  private let wrap: Float?
  private let directionalSnap: NativeSwiftFloatDirectionalSnap
  private var initialValue: Float
  private var targetValue = Float.nan
  private var lastTarget = Float.nan
  private var lastChange = Float.nan

  private let springStiffness: Double?
  private let springDamping: Double
  private let springStopThreshold: Double
  private let springBoundaryMode: NativeSwiftSpringBoundaryMode
  private var springTarget = 0.0
  private var springPosition: Double = 0
  private var springVelocity = 0.0
  private var springLastTime: Float = 0
  /// Whether the last frame moved the spring.
  private var springHasMoved = false

  /// - Parameter offset: the declaring `ANIMATED_FLOAT`'s byte offset, reported by any error.
  init(animationWords words: [UInt32], offset: Int) throws {
    func malformed(_ reason: String) -> NativeSwiftCoreError {
      .malformed(offset: offset, reason: "invalid float animation: \(reason)")
    }

    guard !words.isEmpty else { throw malformed("missing animation duration") }
    let first = Float(bitPattern: words[0])
    let isSpring =
      words.count >= NativeSwiftFloatAnimationMetadata.springDescriptorWordCount
      && first == NativeSwiftFloatAnimationMetadata.springMarker
    if isSpring {
      let stiffness = Double(Float(bitPattern: words[1]))
      let damping = Double(Float(bitPattern: words[2]))
      let threshold = Double(Float(bitPattern: words[3]))
      let boundaryModeValue = Int(Int32(bitPattern: words[4]))
      guard words.count == NativeSwiftFloatAnimationMetadata.springDescriptorWordCount else {
        throw malformed("spring descriptor must have five words")
      }
      guard let boundaryMode = NativeSwiftSpringBoundaryMode(rawValue: boundaryModeValue) else {
        throw malformed("unknown spring boundary mode \(boundaryModeValue)")
      }
      guard stiffness.isFinite, stiffness > 0, damping.isFinite, damping >= 0,
        threshold.isFinite, threshold > 0
      else { throw malformed("invalid spring parameters") }
      duration = 0
      curve = nil
      wrap = nil
      directionalSnap = .none
      initialValue = .nan
      springStiffness = stiffness
      springDamping = damping
      springStopThreshold = threshold
      springBoundaryMode = boundaryMode
      return
    }

    guard first.isFinite, first > 0 else { throw malformed("duration must be finite and positive") }
    // AndroidX accepts a one-word description as the compact default animation: duration followed
    // by implicit CUBIC_STANDARD metadata. Catalog exports use this form for otherwise-static
    // values that participate in a component transition. Requiring the optional metadata word
    // rejected those documents before UIKit could install a view.
    let hasExplicitMetadata = words.count > 1
    let metadata = hasExplicitMetadata ? words[1] : NativeSwiftFloatEasingType.cubicStandard.rawValue
    let easingTypeValue = metadata & NativeSwiftFloatAnimationMetadata.easingTypeMask
    guard let easingType = NativeSwiftFloatEasingType(rawValue: easingTypeValue) else {
      throw NativeSwiftCoreError.unsupported(
        opcode: NativeSwiftWireOpcode.animatedFloat, offset: offset,
        reason: "float animation easing type \(easingTypeValue) is not supported")
    }
    let hasWrap = metadata & NativeSwiftFloatAnimationMetadata.wrapFlag != 0
    let hasInitial = metadata & NativeSwiftFloatAnimationMetadata.initialValueFlag != 0
    let directionalValue =
      Int(
        (metadata >> NativeSwiftFloatAnimationMetadata.directionalSnapShift)
          & NativeSwiftFloatAnimationMetadata.directionalSnapMask)
    guard let directional = NativeSwiftFloatDirectionalSnap(rawValue: directionalValue) else {
      throw malformed("unknown directional snap mode \(directionalValue)")
    }
    let parameterCount = Int(metadata >> NativeSwiftFloatAnimationMetadata.parameterCountShift)
    let parameterStart = hasExplicitMetadata ? 2 : 1
    let tail = parameterStart + parameterCount
    let expectedCount = tail + (hasInitial ? 1 : 0) + (hasWrap ? 1 : 0)
    guard words.count == expectedCount else {
      throw malformed("metadata requires \(expectedCount) words, found \(words.count)")
    }
    let parameters = words[parameterStart..<tail].map { Float(bitPattern: $0) }
    guard parameters.allSatisfy(\.isFinite) else { throw malformed("non-finite curve parameter") }
    let parsedCurve: Curve
    switch easingType {
    case .cubicStandard, .cubicAccelerate, .cubicDecelerate, .cubicLinear, .cubicAnticipate,
      .cubicOvershoot:
      parsedCurve = Self.presetCurve(easingType) ?? Self.standardCurve
    case .cubicCustom:
      guard parameters.count == 4 else {
        throw malformed("custom cubic easing needs four parameters")
      }
      parsedCurve = .cubic(parameters[0], parameters[1], parameters[2], parameters[3])
    case .splineCustom:
      guard parameters.count >= 2 else {
        throw malformed("spline easing needs at least two points")
      }
      parsedCurve = .spline(NativeSwiftMonotonicCurve(points: parameters))
    case .easeOutBounce:
      guard parameters.isEmpty else { throw malformed("bounce easing takes no parameters") }
      parsedCurve = Self.presetCurve(easingType) ?? Self.standardCurve
    case .easeOutElastic:
      guard parameters.isEmpty else { throw malformed("elastic easing takes no parameters") }
      parsedCurve = Self.presetCurve(easingType) ?? Self.standardCurve
    }
    if !easingType.acceptsParameters, !parameters.isEmpty {
      throw malformed("preset easing type \(easingType.rawValue) takes no parameters")
    }
    let initialIndex = tail
    let wrapIndex = tail + (hasInitial ? 1 : 0)
    let configuredInitial = hasInitial ? Float(bitPattern: words[initialIndex]) : .nan
    let configuredWrap = hasWrap ? Float(bitPattern: words[wrapIndex]) : .nan
    guard !hasInitial || configuredInitial.isFinite,
      !hasWrap || (configuredWrap.isFinite && configuredWrap > 0)
    else { throw malformed("invalid initial or wrap value") }

    duration = first
    curve = parsedCurve
    wrap = hasWrap ? configuredWrap : nil
    directionalSnap = directional
    initialValue = configuredInitial
    springStiffness = nil
    springDamping = 0
    springStopThreshold = 0
    springBoundaryMode = .none
  }

  private init(copying other: NativeSwiftFloatAnimationRuntime) {
    duration = other.duration
    curve = other.curve
    wrap = other.wrap
    directionalSnap = other.directionalSnap
    initialValue = other.initialValue
    targetValue = other.targetValue
    lastTarget = other.lastTarget
    lastChange = other.lastChange
    springStiffness = other.springStiffness
    springDamping = other.springDamping
    springStopThreshold = other.springStopThreshold
    springBoundaryMode = other.springBoundaryMode
    springTarget = other.springTarget
    springPosition = other.springPosition
    springVelocity = other.springVelocity
    springLastTime = other.springLastTime
    springHasMoved = other.springHasMoved
  }

  func detachedCopy() -> NativeSwiftFloatAnimationRuntime {
    NativeSwiftFloatAnimationRuntime(copying: self)
  }

  func evaluate(target: Float, at time: Float) -> Float {
    if let springStiffness {
      let isSameTarget = target == lastTarget || (target.isNaN && springTarget.isNaN)
      if isSameTarget, time == springLastTime { return Float(springPosition) }

      let lastPosition = lastTarget.isNaN ? .nan : Float(springPosition)
      if !isSameTarget {
        // The first target, or one after a step towards a NaN or infinite target left the spring
        // non-finite: the spring is at rest there.
        if lastTarget.isNaN || !springIsFinite {
          settleSpring(at: Double(target))
        } else if springIsStopped(stiffness: springStiffness) {
          // Its clock stands since the last frame it asked for.
          advanceSpring(to: time, stiffness: springStiffness)
        }
        springTarget = Double(target)
        lastTarget = target
      }
      advanceSpring(to: time, stiffness: springStiffness)
      let position = Float(springPosition)
      // Its first value is no move, unless it is beyond a boundary, which throws it back.
      springHasMoved = lastPosition.isNaN ? !springIsAtRest : position != lastPosition
      return position
    }

    if target != lastTarget {
      if lastTarget.isNaN {
        setTarget(target)
        if initialValue.isNaN { setInitial(target) }
      } else {
        setInitial(targetValue)
        setTarget(target)
      }
      lastTarget = target
      lastChange = time
    }
    if lastChange.isNaN { lastChange = time }
    let progress = (time - lastChange) / duration
    if directionalSnap == .snapOnDecrease, targetValue < initialValue {
      initialValue = targetValue
      return targetValue
    }
    if directionalSnap == .snapOnIncrease, targetValue > initialValue {
      initialValue = targetValue
      return targetValue
    }
    return curve!.value(at: progress) * (targetValue - initialValue) + initialValue
  }

  func isAnimating(at time: Float) -> Bool {
    if let springStiffness {
      // The frame in which it stops leaves it a velocity, or a target beyond a boundary, for the
      // next one to use up.
      let isMoving = !springIsStopped(stiffness: springStiffness) || springHasMoved
      // Towards a NaN target no frame is needed (AndroidX `FloatExpression.apply`), nor once the
      // state is NaN or infinite: no frame can change that.
      return isMoving && springIsFinite && !springTarget.isNaN
    }
    return !initialValue.isNaN && !targetValue.isNaN && initialValue != targetValue
      && time - lastChange < duration
  }

  private func setInitial(_ value: Float) {
    initialValue = wrap.map { value.truncatingRemainder(dividingBy: $0) } ?? value
  }

  private func setTarget(_ value: Float) {
    targetValue = value
    guard let wrap else { return }
    initialValue = positiveWrap(initialValue, by: wrap)
    targetValue = positiveWrap(targetValue, by: wrap)
    if initialValue.isNaN { initialValue = targetValue }
    let distance = wrapDistance(from: initialValue, to: targetValue, wrap: wrap)
    if distance > 0, targetValue < initialValue {
      targetValue += wrap
    } else if distance < 0, directionalSnap != .none {
      if directionalSnap == .snapOnDecrease, targetValue > initialValue {
        initialValue = targetValue
      }
      if directionalSnap == .snapOnIncrease, targetValue < initialValue {
        initialValue = targetValue
      }
      targetValue -= wrap
    }
  }

  private func positiveWrap(_ value: Float, by wrap: Float) -> Float {
    let remainder = value.truncatingRemainder(dividingBy: wrap)
    return remainder < 0 ? remainder + wrap : remainder
  }

  private func wrapDistance(from: Float, to: Float, wrap: Float) -> Float {
    var delta = (to - from).truncatingRemainder(dividingBy: wrap)
    if delta < -wrap / 2 { delta += wrap } else if delta > wrap / 2 { delta -= wrap }
    return delta
  }

  /// Whether the spring's position and velocity are finite (CL 4474215's `isFinite`).
  private var springIsFinite: Bool { springPosition.isFinite && springVelocity.isFinite }

  /// Whether the spring has no energy to go farther than its threshold.
  private func springIsStopped(stiffness: Double) -> Bool {
    let displacement = springPosition - springTarget
    return springVelocity * springVelocity + stiffness * displacement * displacement
      <= stiffness * springStopThreshold * springStopThreshold
  }

  /// Whether nothing moves the spring until its target changes.
  private var springIsAtRest: Bool {
    springVelocity == 0 && springPosition == springTarget
      && springBoundaryMode.allows(springPosition)
  }

  /// Puts the spring at rest on `position`.
  private func settleSpring(at position: Double) {
    springTarget = position
    springPosition = position
    springVelocity = 0
  }

  /// Takes the spring to `time`; one that has come to a stop there stands on its target.
  private func advanceSpring(to time: Float, stiffness: Double) {
    let delta = Double(time - springLastTime)
    springLastTime = time
    guard !springIsAtRest else { return }

    if delta > 0 { integrateSpring(over: delta, stiffness: stiffness) }
    // It keeps what is left of the velocity: a new target takes it along.
    guard springIsStopped(stiffness: stiffness) else { return }

    if springIsHeld, springBoundaryMode.allows(springPosition) {
      settleSpring(at: springBoundaryMode.nearestAllowed(to: springTarget))
    } else {
      springPosition = springTarget
    }
  }

  /// Ported from AndroidX `SpringStopEngine.compute` (SpringStopEngine.java:222-262 @81a15b38f0c7).
  /// Without its rounding of each sub-step to `Float`, which holds a slow spring in place far from
  /// zero. Sub-steps are taken in one where the boundaries allow it.
  private func integrateSpring(over delta: Double, stiffness: Double) {
    // There is no way to go; the next finite target settles the spring.
    guard springTarget.isFinite else {
      springPosition = .nan
      return
    }

    let limit = springIsHeld ? Self.maximumSubStepsOfHeldSpring : Self.maximumSubSteps
    let count = Int(min(1 + 9 * (sqrt(stiffness) * delta * 4), limit))
    let step = SpringStep(
      interval: delta / Double(count), stiffness: stiffness, damping: springDamping)
    guard step.isStable else {
      return creepSpring(over: delta, stiffness: stiffness)
    }

    let state = SpringState(position: springPosition, velocity: springVelocity)
    guard springReachesOnlyItsTargetsBoundary(step.reach(state, around: springTarget)) else {
      return bounceSpring(from: state, by: step, count: count)
    }
    moveSpring(to: step.motion.repeated(count, from: state, around: springTarget))
    turnSpringAtBoundary()
  }

  private func moveSpring(to state: SpringState) {
    (springPosition, springVelocity) = (state.position, state.velocity)
  }

  /// AndroidX's own limit; a longer pause makes the sub-steps coarser.
  private static let maximumSubSteps = 1_000.0
  /// Coarser ones would move a held spring that had come to rest long before.
  private static let maximumSubStepsOfHeldSpring = 100_000.0

  /// Whether a boundary keeps the spring from its target.
  private var springIsHeld: Bool { !springBoundaryMode.allows(springTarget) }

  /// Whether a spring that goes no farther than `reach` from its target can pass no boundary but one
  /// the target is on. That one turns the displacement and the velocity around alike, so all
  /// sub-steps can go first.
  private func springReachesOnlyItsTargetsBoundary(_ reach: Double) -> Bool {
    (!springBoundaryMode.includesLower || springTarget == 0 || springTarget - reach >= 0)
      && (!springBoundaryMode.includesUpper || springTarget == 1 || springTarget + reach <= 1)
  }

  private func turnSpringAtBoundary() {
    var state = SpringState(position: springPosition, velocity: springVelocity)
    state.mirror(at: springBoundaryMode)
    moveSpring(to: state)
  }

  /// The sub-steps where a boundary may turn the spring. Between two turns it goes one way only, so
  /// many are taken in one up to the last before a bounce.
  ///
  /// A boundary before the target holds the spring, which rests there once it cannot leave it by
  /// more than the stop threshold.
  private func bounceSpring(from start: SpringState, by step: SpringStep, count: Int) {
    let boundaries = springBoundaryMode
    let restingPlace = boundaries.nearestAllowed(to: springTarget)
    let isHeld = springIsHeld
    let motions = (one: step.motion, four: step.motion.power4, sixteen: step.motion.power4.power4)
    var state = start
    var left = count
    var jump = step.longestJump
    while true {
      let isInside = boundaries.allows(state.position)
      if isHeld, isInside,
        step.keeps(state, within: springStopThreshold, of: restingPlace, before: springTarget)
      {
        return settleSpring(at: restingPlace)
      }
      guard left > 0 else { return moveSpring(to: state) }
      let reach = step.reach(state, around: springTarget)
      if !isHeld, springReachesOnlyItsTargetsBoundary(reach) {
        moveSpring(to: motions.one.repeated(left, from: state, around: springTarget))
        return turnSpringAtBoundary()
      }

      while jump > left { jump /= 4 }
      let motion = jump == 16 ? motions.sixteen : jump == 4 ? motions.four : motions.one
      let next = motion.after(state, around: springTarget)
      let staysInside = isInside && boundaries.allows(next.position)
      let isTurning = state.velocity * next.velocity < 0
      if jump > 1 {
        // A turn inside the jump may have been beyond the boundary on that side.
        let farthest = springTarget + copysign(reach, state.velocity)
        guard staysInside, !isTurning || boundaries.allows(farthest) else {
          jump /= 4
          continue
        }
      }
      left -= jump
      if staysInside {
        state = next
      } else if isHeld, isInside {
        let start = state
        state.bounce(
          within: boundaries, onTheWayTo: next, for: step.interval, damping: springDamping)
        step.takeEnergyAdded(to: &state, since: start, around: springTarget)
      } else {
        state = next
        state.mirror(at: boundaries)
      }
      if !staysInside || isTurning { jump = step.longestJump }
    }
  }

  /// For sub-steps too long to follow the spring: of a huge damping, or of a long pause. It takes
  /// only the slow part of the motion, `exp(-k / c * t)`.
  private func creepSpring(over delta: Double, stiffness: Double) {
    let rate = stiffness / springDamping
    let exponent = -rate * delta
    let start = springPosition - springTarget
    // Each form keeps the digits the other loses: of a small move, and of a small distance left.
    let end =
      exponent > -1
      ? springPosition + start * expm1(exponent) : springTarget + start * exp(exponent)
    springPosition = springBoundaryMode.nearestAllowed(to: end)
    // The velocity of that slow part, with which shorter frames go on.
    let displacement = springPosition - springTarget
    springVelocity = displacement == 0 ? 0 : -rate * displacement
    // A boundary before its target ends the motion.
    if springPosition != springTarget,
      springPosition == springBoundaryMode.nearestAllowed(to: springTarget)
    {
      settleSpring(at: springPosition)
    }
  }

  private struct SpringState {
    var position: Double
    var velocity: Double

    /// Turns the spring back at a boundary it has passed, by as much as it is beyond it.
    mutating func mirror(at boundaries: NativeSwiftSpringBoundaryMode) {
      if boundaries.includesLower, position < 0 { (position, velocity) = (-position, -velocity) }
      if boundaries.includesUpper, position > 1 { (position, velocity) = (2 - position, -velocity) }
    }

    /// Goes on for `interval` with the acceleration that leads to `end`, a place beyond a boundary,
    /// and turns where it meets one. So a bounce loses no time.
    ///
    /// A spring that comes back to the same boundary within the interval stays there.
    mutating func bounce(
      within boundaries: NativeSwiftSpringBoundaryMode, onTheWayTo end: SpringState,
      for interval: Double, damping: Double
    ) {
      var acceleration = (end.velocity - velocity) / interval
      var left = interval
      var next = end.position
      for _ in 0..<Self.mostBouncesInAStep {
        let boundary = boundaries.nearestAllowed(to: next)
        let distance = boundary - position
        if distance == 0, velocity * (next - boundary) <= 0 {
          velocity = 0
          return
        }
        // It meets the boundary with the velocity that its way there gives it.
        let meetingVelocity = copysign(
          max(velocity * velocity + 2 * acceleration * distance, 0).squareRoot(), next - boundary)
        left = max(left - 2 * distance / (velocity + meetingVelocity), 0)
        (position, velocity) = (boundary, -meetingVelocity)
        // The damping turns with the velocity.
        acceleration += 2 * damping * meetingVelocity
        next = position + (velocity + acceleration * left / 2) * left
        if boundaries.allows(next) {
          position = next
          velocity += acceleration * left
          return
        }
      }
    }

    /// Only a spring thrown from hundreds of times the distance between its boundaries meets them
    /// more often in one sub-step.
    private static let mostBouncesInAStep = 8
  }

  /// What some time adds to any state of the spring: a matrix, as the equation is linear. The change
  /// alone keeps the digits of a small move towards a far target.
  private struct SpringMotion {
    let positionPerDisplacement: Double
    let positionPerVelocity: Double
    let velocityPerDisplacement: Double
    let velocityPerVelocity: Double

    func after(_ state: SpringState, around target: Double) -> SpringState {
      let displacement = state.position - target
      return SpringState(
        position: state.position
          + (positionPerVelocity * state.velocity)
          .addingProduct(positionPerDisplacement, displacement),
        velocity: state.velocity
          + (velocityPerVelocity * state.velocity)
          .addingProduct(velocityPerDisplacement, displacement))
    }

    /// This motion twice: `(1 + m)² - 1`.
    var squared: SpringMotion {
      let sum = 2 + (positionPerDisplacement + velocityPerVelocity)
      let product = positionPerVelocity * velocityPerDisplacement
      return SpringMotion(
        positionPerDisplacement: product.addingProduct(
          positionPerDisplacement, 2 + positionPerDisplacement),
        positionPerVelocity: positionPerVelocity * sum,
        velocityPerDisplacement: velocityPerDisplacement * sum,
        velocityPerVelocity: product.addingProduct(velocityPerVelocity, 2 + velocityPerVelocity))
    }

    var power4: SpringMotion { squared.squared }

    /// `start` after `count` times this motion, whose power is raised by squaring.
    func repeated(
      _ count: Int, from start: SpringState, around target: Double
    ) -> SpringState {
      var state = start
      var motion = self
      var left = count
      while true {
        if left & 1 == 1 { state = motion.after(state, around: target) }
        left >>= 1
        if left == 0 { return state }
        motion = motion.squared
      }
    }
  }

  /// One sub-step, with the acceleration at the middle of its interval.
  private struct SpringStep {
    let interval: Double
    let motion: SpringMotion
    /// How many steps, 1, 4 or 16, the spring takes in less than half a swing: it turns at most once.
    let longestJump: Int

    init(interval: Double, stiffness: Double, damping: Double) {
      let half = interval / 2
      let slowing = 1 - damping * half
      let velocityPerDisplacement =
        -interval * stiffness * (slowing - stiffness * half * half)
      let velocityPerVelocity = -interval * slowing * (stiffness * half + damping)
      self.interval = interval
      motion = SpringMotion(
        positionPerDisplacement: velocityPerDisplacement * half,
        positionPerVelocity: interval + velocityPerVelocity * half,
        velocityPerDisplacement: velocityPerDisplacement,
        velocityPerVelocity: velocityPerVelocity)
      let stepsInThreeRadians = 3 / (stiffness.squareRoot() * interval)
      longestJump = stepsInThreeRadians >= 16 ? 16 : stepsInThreeRadians >= 4 ? 4 : 1
    }

    /// Turns the square of a velocity into that of the displacement it carries the spring to.
    private var velocityWeight: Double {
      -motion.positionPerVelocity / motion.velocityPerDisplacement
    }

    /// The farthest from its target that sub-steps can carry the spring: no stable one makes this
    /// sum of squares larger. NaN when it cannot be told.
    func reach(_ state: SpringState, around target: Double) -> Double {
      let displacement = state.position - target
      return (displacement * displacement + velocityWeight * state.velocity * state.velocity)
        .squareRoot()
    }

    /// Whether the spring cannot go farther than `distance` back from `boundary`, which holds it
    /// before `target`. Measured from the boundary, as a far target hides such a distance.
    func keeps(
      _ state: SpringState, within distance: Double, of boundary: Double, before target: Double
    ) -> Bool {
      let held = abs(target - boundary)
      let left = abs(state.position - boundary)
      return left * (2 * held + left) + velocityWeight * state.velocity * state.velocity
        <= distance * (2 * held + distance)
    }

    /// Slows `state` to the velocity with which it reaches no farther than `start` did. The constant
    /// acceleration of a bounce is not quite the spring's, and would throw it farther each time.
    func takeEnergyAdded(
      to state: inout SpringState, since start: SpringState, around target: Double
    ) {
      let displacements = (start.position - target) + (state.position - target)
      let gained = (start.position - state.position) * displacements / velocityWeight
      let square = max(start.velocity * start.velocity + gained, 0)
      if state.velocity * state.velocity > square {
        state.velocity = copysign(square.squareRoot(), state.velocity)
      }
    }

    /// Whether sub-steps one after another come to the target: at 0 they leave a spring where it is.
    var isStable: Bool { motion.velocityPerDisplacement < 0 }
  }
}

/// AndroidX's monotonic spline fit used by custom spline easing descriptors.
struct NativeSwiftMonotonicCurve {
  private let times: [Double]
  private let values: [Double]
  private let tangents: [Double]

  init(points: [Float]) {
    let sourceCount = points.count
    let offset = sourceCount - 1
    let pointCount = sourceCount * 3 - 2
    let gap = 1.0 / Double(offset)
    var times = Array(repeating: 0.0, count: pointCount)
    var values = Array(repeating: 0.0, count: pointCount)
    for (index, point) in points.enumerated() {
      let value = Double(point)
      values[index + offset] = value
      times[index + offset] = Double(index) * gap
      if index > 0 {
        values[index + offset * 2] = value + 1
        times[index + offset * 2] = Double(index) * gap + 1
        values[index - 1] = value - 1 - gap
        times[index - 1] = Double(index) * gap - 1 - gap
      }
    }
    var slopes = Array(repeating: 0.0, count: pointCount - 1)
    var tangents = Array(repeating: 0.0, count: pointCount)
    for index in slopes.indices {
      slopes[index] = (values[index + 1] - values[index]) / (times[index + 1] - times[index])
      tangents[index] = index == 0 ? slopes[index] : (slopes[index - 1] + slopes[index]) * 0.5
    }
    tangents[tangents.count - 1] = slopes[slopes.count - 1]
    for index in slopes.indices {
      if slopes[index] == 0 {
        tangents[index] = 0
        tangents[index + 1] = 0
      } else {
        let a = tangents[index] / slopes[index]
        let b = tangents[index + 1] / slopes[index]
        let magnitude = hypot(a, b)
        if magnitude > 9 {
          let scale = 3 / magnitude
          tangents[index] = scale * a * slopes[index]
          tangents[index + 1] = scale * b * slopes[index]
        }
      }
    }
    self.times = times
    self.values = values
    self.tangents = tangents
  }

  func value(at position: Double) -> Float {
    // A NaN progress fails every comparison below, so the segment search found nothing and the
    // force unwrap trapped. AndroidX's `getPos` falls through its loop and answers 0.
    guard !position.isNaN else { return 0 }
    if position <= times[0] { return Float(values[0] + (position - times[0]) * tangents[0]) }
    if position >= times[times.count - 1] {
      return Float(
        values[values.count - 1] + (position - times[times.count - 1])
          * tangents[tangents.count - 1])
    }
    guard let index = times.indices.dropLast().first(where: { position < times[$0 + 1] }) else {
      return 0
    }
    let h = times[index + 1] - times[index]
    let x = (position - times[index]) / h
    let x2 = x * x
    let x3 = x2 * x
    let value =
      -2 * x3 * values[index + 1] + 3 * x2 * values[index + 1]
      + 2 * x3 * values[index] - 3 * x2 * values[index] + values[index]
      + h * tangents[index + 1] * x3 + h * tangents[index] * x3
      - h * tangents[index + 1] * x2 - 2 * h * tangents[index] * x2
      + h * tangents[index] * x
    return Float(value)
  }
}
