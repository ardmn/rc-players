import Foundation

/// A spring whose target is beyond a boundary, which it is thrown back from until it rests there.
///
/// Between two bounces it moves as the spring's equation says, solved in closed form, so the length of
/// a frame leaves no error.
struct NativeSwiftHeldSpring {
  struct State {
    var position: Double
    var velocity: Double
  }

  let boundaryMode: NativeSwiftSpringBoundaryMode
  let target: Double
  let stopThreshold: Double
  private let stiffness: Double
  /// Half the damping: the rate at which the swings die away.
  private let decay: Double
  private let isSwinging: Bool
  /// Of the swing, in radians a second; without one, how much the two rates of the way to the target
  /// differ from `decay`.
  private let frequency: Double
  /// The rate at which its slowest part dies away.
  private let slowRate: Double
  private let boundary: Double
  /// With no more the spring cannot go farther than the threshold back from its boundary.
  private var restEnergy: Double { energy(at: stopThreshold) }
  /// A small part of the time in which the acceleration changes.
  private let shortStep: Double

  /// The bounces of one frame that are worked out. Where there are more, each is too short to be seen
  /// at 60 frames a second, and after a pause nobody saw where the spring was.
  private static let mostBounces = 8

  init(
    boundaryMode: NativeSwiftSpringBoundaryMode, target: Double, stopThreshold: Double,
    stiffness: Double, damping: Double
  ) {
    self.boundaryMode = boundaryMode
    self.target = target
    self.stopThreshold = stopThreshold
    self.stiffness = stiffness
    decay = damping / 2
    let square = stiffness - decay * decay
    isSwinging = square > 0
    frequency = abs(square).squareRoot()
    slowRate = isSwinging ? decay : stiffness / (decay + frequency)
    boundary = boundaryMode.nearestAllowed(to: target)
    shortStep = 1e-4 / (stiffness.squareRoot() + decay)
  }

  /// The spring `seconds` after `start`; nil once it rests at its boundary.
  func state(after seconds: Double, from start: State) -> State? {
    var state = placedInside(start)
    if comesToRest(state, within: seconds) { return nil }

    var left = seconds
    var longest = longestWay
    // After the last bounce it may still fly to the end of the frame.
    for flights in 1...Self.mostBounces + 1 {
      // Off its boundary no flight is longer than the one before; any other may be, as damping slows
      // it on its way from one boundary to the other.
      let isShorterThanLast = flights > 1 && !mayReachOtherBoundary(state)
      let bounce = nextBounce(from: state, within: left)
      state = bounce.state
      left -= bounce.seconds
      if comesToRest(state, within: left) { return nil }
      if left <= 0 { return state }
      // The flights that may still be worked out would not reach the end of the frame.
      longest = isShorterThanLast ? bounce.seconds : longestWay
      if longest * Double(Self.mostBounces + 1 - flights) < left,
        isRestKnown(of: state, after: left, inFlightsOf: longest)
      {
        break
      }
    }
    return slowed(state, by: left, inFlightsOf: longest)
  }

  /// The spring at its boundary after `seconds` of bounces that are left out, none longer than
  /// `longest`; nil if it rests by then.
  private func slowed(_ state: State, by seconds: Double, inFlightsOf longest: Double) -> State? {
    // Damping takes little near the turn of a flight, so the last one may have lost nothing yet.
    let ended = max(seconds - longest, 0)
    let excess = excessEnergy(of: state, after: ended)
    guard excess > 0 else { return nil }

    // So the last flight alone does not bring it to rest, in this frame or the next.
    let speed = (restEnergy + excess * shareOfEnergy(leftAfter: seconds - ended)).squareRoot()
    return State(position: boundary, velocity: boundary == 1 ? -speed : speed)
  }

  /// Whether the spring rests by then, or still moves, wherever it is in its last flight.
  private func isRestKnown(
    of state: State, after seconds: Double, inFlightsOf longest: Double
  ) -> Bool {
    // Damping takes the most of a velocity that never falls.
    energy(of: state) * exp(-4 * decay * seconds) > restEnergy
      || excessEnergy(of: state, after: seconds - longest) <= 0
  }

  /// The energy above that of rest after `seconds` of bounces.
  private func excessEnergy(of state: State, after seconds: Double) -> Double {
    energy(of: state) * shareOfEnergy(leftAfter: seconds) - restEnergy
  }

  /// In a low flight damping takes a third of what it takes of a steady velocity, in a high one more.
  private func shareOfEnergy(leftAfter seconds: Double) -> Double {
    exp(-4 * decay * seconds / 3)
  }

  /// The spring as it leaves the next boundary it meets, or at the end of `limit` if that is sooner.
  private func nextBounce(from start: State, within limit: Double) -> (
    state: State, seconds: Double
  ) {
    let turnBeyond = turnBeyondOtherBoundary(of: start)
    let wall = turnBeyond == nil ? boundary : 1 - boundary
    // It meets the wall once between these two times: past it, it stays past it until `late`.
    var early = 0.0
    var late = min(turnBeyond ?? longestWay, limit)
    var isLateBeyondWall = false

    var seconds = min(max(way(to: wall, from: start), early), late)
    var velocity = start.velocity
    var lastStep = Double.infinity
    for _ in 0..<Self.mostSteps {
      let state = flight(from: start, for: seconds)
      let isBeyondWall = wall == 0 ? state.position < 0 : state.position > 1
      if !isBeyondWall, seconds == limit {
        // It may be a little beyond the other boundary, which it only touches.
        let position = boundaryMode.nearestAllowed(to: state.position)
        return (State(position: position, velocity: state.velocity), seconds)
      }

      // Before the end of the frame it is past the wall at `late`, though the rounding may hide it.
      if isBeyondWall || seconds == late {
        (late, isLateBeyondWall) = (seconds, true)
      } else {
        early = seconds
      }
      let step = way(to: wall, from: state)
      velocity = state.velocity
      seconds += step
      // A wall that it meets after the end of the frame is for the next one.
      if abs(step) < shortStep, isLateBeyondWall || seconds <= late {
        velocity = series(from: state, for: step).velocity
        break
      }
      // Steps that do not shrink fast come from a formula that does not hold there.
      if !(seconds > early && seconds < late && abs(step) < lastStep / 2) {
        seconds = isLateBeyondWall ? early + (late - early) / 2 : late
        // No time is left between the two.
        if isLateBeyondWall, seconds == early || seconds == late { break }
      }
      lastStep = abs(step)
    }
    return (State(position: wall, velocity: -velocity), min(max(seconds, early), late))
  }

  /// Two are enough but for a spring that hardly moves. The largest `Double` halved so many times is
  /// less than the smallest one.
  private static let mostSteps = 2_200

  /// The spring is beyond its target after half a swing, wherever it started before it.
  private var longestWay: Double { isSwinging ? .pi / frequency : .infinity }

  /// A spring that goes less far beyond the other boundary only touches it: the rounding of many
  /// bounces may take it that far.
  private static let touch = 1e-9

  /// When the spring turns, if it goes so far back that it meets the boundary at the other side.
  private func turnBeyondOtherBoundary(of state: State) -> Double? {
    // Mostly its energy tells that it is too slow.
    guard mayReachOtherBoundary(state) else { return nil }
    let turn = turn(of: state)
    guard turn > 0 else { return nil }
    let farthest = flight(from: state, for: turn).position
    return (boundary == 1 ? farthest < -Self.touch : farthest > 1 + Self.touch) ? turn : nil
  }

  private func mayReachOtherBoundary(_ state: State) -> Bool {
    boundaryMode == .lowerAndUpper && energy(of: state) > energy(at: 1)
  }

  /// Twice the energy that the spring has over the one at its boundary. Measured from there, as a
  /// far target hides a small distance.
  private func energy(of state: State) -> Double {
    energy(at: abs(state.position - boundary)) + state.velocity * state.velocity
  }

  private func energy(at distance: Double) -> Double {
    stiffness * distance * (2 * abs(target - boundary) + distance)
  }

  /// Whether the spring rests in `seconds` at the latest, known without its bounces until then.
  private func comesToRest(_ state: State, within seconds: Double) -> Bool {
    let energy = energy(of: state)
    guard energy > restEnergy else { return true }

    // Its energy dies away at twice the slowest rate, and at two thirds of that while it bounces off
    // one boundary: only half is counted on, and not from the start.
    let lost = slowRate * seconds - 1
    return lost > 0 && energy * exp(-lost) <= restEnergy
  }

  /// A place within the boundaries for a spring that starts outside: mirrored at them.
  private func placedInside(_ state: State) -> State {
    guard !boundaryMode.allows(state.position) else { return state }
    if boundaryMode == .lowerAndUpper {
      let turned = abs(state.position.remainder(dividingBy: 2))
      let isTurned = (turned - state.position).remainder(dividingBy: 2) != 0
      return State(position: turned, velocity: isTurned ? -state.velocity : state.velocity)
    }
    return State(position: 2 * boundary - state.position, velocity: -state.velocity)
  }

  /// When the spring turns towards its target, or did: before now if it is on the way there.
  private func turn(of state: State) -> Double {
    let displacement = state.position - target
    let slowing = stiffness * displacement + decay * state.velocity
    let isGoingAway = displacement * state.velocity > 0
    if isSwinging {
      let side = displacement < 0 ? -1.0 : 1
      return atan2(side * frequency * state.velocity, side * slowing) / frequency
    }
    guard isGoingAway else { return 0 }
    let push = stiffness * displacement + slowRate * state.velocity
    return frequency > 0
      ? log1p(2 * frequency * state.velocity / push) / (2 * frequency) : state.velocity / slowing
  }

  private func acceleration(of state: State) -> Double {
    stiffness * (target - state.position) - 2 * decay * state.velocity
  }

  /// How much `acceleration` grows in a second.
  private func growth(of acceleration: Double, at state: State) -> Double {
    -stiffness * state.velocity - 2 * decay * acceleration
  }

  /// After a short step, by the first terms of the solution's series: those left out would add up
  /// over the bounces.
  private func series(from start: State, for seconds: Double) -> State {
    let first = acceleration(of: start)
    let second = growth(of: first, at: start)
    let third = -stiffness * first - 2 * decay * second
    let meanVelocity =
      start.velocity + (first + (second + third * seconds / 4) * seconds / 3) * seconds / 2
    return State(
      position: start.position + meanVelocity * seconds,
      velocity: start.velocity + (first + (second + third * seconds / 3) * seconds / 2) * seconds)
  }

  /// The time to `wall`, better the shorter it is; negative once the spring is past it.
  private func way(to wall: Double, from state: State) -> Double {
    let acceleration = acceleration(of: state)
    let time = way(to: wall, from: state, acceleration: acceleration)
    // A growth moves the spring by a sixth of `time` cubed, an acceleration by half of its square.
    let change = growth(of: acceleration, at: state) * time / 3
    // Over a longer time the growth itself changes too much to be of use.
    guard abs(change) <= 3 * abs(acceleration) else { return time }

    return way(to: wall, from: state, acceleration: acceleration + change)
  }

  private func way(to wall: Double, from state: State, acceleration: Double) -> Double {
    let direction = wall == boundary ? target - boundary : boundary - target
    let distance = wall - state.position
    let square = state.velocity * state.velocity + 2 * acceleration * distance
    let velocity = copysign(max(square, 0).squareRoot(), direction)
    // The first form has no digits left where the velocity hardly changes.
    return state.velocity * velocity < 0
      ? (velocity - state.velocity) / acceleration : 2 * distance / (state.velocity + velocity)
  }

  /// The equation's solution where no boundary is met.
  private func flight(from start: State, for seconds: Double) -> State {
    // Here the parts of the solution would cancel each other and leave no digits of the way.
    if seconds < shortStep { return series(from: start, for: seconds) }

    // What is left of the start, or, as a far target hides a small way, first what is lost of it.
    let isMostlyLost = slowRate * seconds > 1
    func part(_ exponent: Double) -> Double { isMostlyLost ? exp(exponent) : expm1(exponent) }
    let ofDisplacement: Double
    let ofVelocity: Double
    let rise: Double
    if isSwinging {
      let half = frequency * seconds / 2
      let (halfSine, halfCosine) = (sin(half), cos(half))
      let left = part(-decay * seconds)
      let loss = isMostlyLost ? left : 1 + left
      let swing = left - 2 * loss * halfSine * halfSine
      rise = 2 * loss * halfSine * halfCosine / frequency
      ofDisplacement = swing + decay * rise
      ofVelocity = swing - decay * rise
    } else if frequency > 0 {
      // The difference of the two parts, which without this form would be lost near the least damping.
      rise = -exp(-slowRate * seconds) * expm1(-2 * frequency * seconds) / (2 * frequency)
      ofDisplacement = part(-slowRate * seconds) + slowRate * rise
      ofVelocity = part(-(decay + frequency) * seconds) - slowRate * rise
    } else {
      let loss = part(-decay * seconds)
      rise = seconds * exp(-decay * seconds)
      ofDisplacement = loss + decay * rise
      ofVelocity = loss - decay * rise
    }
    let displacement = start.position - target
    let (position, velocity) = isMostlyLost ? (target, 0) : (start.position, start.velocity)
    return State(
      position: position + ofDisplacement * displacement + rise * start.velocity,
      velocity: velocity - stiffness * rise * displacement + ofVelocity * start.velocity)
  }
}
