import Foundation

/// A spring whose target is beyond a boundary, which it is thrown back from until it rests there.
///
/// Between two bounces it moves as the spring's equation says, solved in closed form, so neither the
/// length of a frame nor the number of bounces in it leaves an error.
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

  /// After so many bounces in one frame all others are taken to be like the last one.
  private static let differentBounces = 1_000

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
    shortStep = 1e-3 / (stiffness.squareRoot() + decay)
  }

  /// The spring `seconds` after `start`; nil once it rests at its boundary.
  func state(after seconds: Double, from start: State) -> State? {
    var state = placedInside(start)
    if comesToRest(state, within: seconds) { return nil }

    var left = seconds
    // As it left its boundary for the last time.
    var lastStart: (velocity: Double, left: Double)?
    for count in 1...2 * Self.differentBounces {
      let bounce = nextBounce(from: state, within: left)
      state = bounce.state
      left -= bounce.seconds
      if left <= 0 { break }
      if comesToRest(state, within: left) { return nil }
      guard state.position == boundary else { continue }

      if let lastStart, decay == 0 || count >= Self.differentBounces {
        skipRounds(of: &state, left: &left, since: lastStart)
      }
      lastStart = (state.velocity, left)
    }
    return energy(of: state) <= restEnergy ? nil : state
  }

  /// Takes all whole rounds, from the boundary and back to it, at once: each is as long as the last
  /// one and loses the same part of the velocity, which without damping is none.
  private func skipRounds(
    of state: inout State, left: inout Double, since start: (velocity: Double, left: Double)
  ) {
    let round = start.left - left
    guard round > 0 else { return }

    let rounds = (left / round).rounded(.down)
    left -= rounds * round
    if decay > 0 { state.velocity *= pow(min(state.velocity / start.velocity, 1), rounds) }
  }

  /// The spring as it leaves the next boundary it meets, or at the end of `limit` if that is sooner.
  private func nextBounce(from start: State, within limit: Double) -> (
    state: State, seconds: Double
  ) {
    let turn = self.turn(of: start)
    let isThrownAcross = passesOtherBoundary(start, until: turn)
    let wall = isThrownAcross ? 1 - boundary : boundary
    // It meets the wall once between these two times: past it, it stays past it until `late`.
    var early = isThrownAcross ? 0 : min(max(turn, 0), limit)
    var late = min(isThrownAcross ? turn : max(turn, 0) + longestWayBack, limit)
    var isLateBeyondWall = false

    var seconds = min(max(way(to: wall, from: start), early), late)
    var velocity = start.velocity
    var lastStep = Double.infinity
    for _ in 0..<Self.mostSteps {
      let state = flight(from: start, for: seconds)
      let isBeyondWall = !boundaryMode.allows(state.position)
      if !isBeyondWall, seconds == late { return (state, seconds) }

      if isBeyondWall { (late, isLateBeyondWall) = (seconds, true) } else { early = seconds }
      let step = way(to: wall, from: state)
      velocity = state.velocity
      seconds += step
      // A wall that it meets after the end of the frame is for the next one.
      if abs(step) < shortStep, isLateBeyondWall || seconds <= late {
        velocity = self.velocity(of: state, after: step)
        break
      }
      // Steps that do not shrink fast come from a formula that does not hold there.
      if !(seconds > early && seconds < late && abs(step) < lastStep / 2) {
        seconds = isLateBeyondWall ? early + (late - early) / 2 : late
      }
      lastStep = abs(step)
    }
    return (State(position: wall, velocity: -velocity), min(max(seconds, early), late))
  }

  /// Two are enough but for a spring that hardly moves; so many halve any time to nothing.
  private static let mostSteps = 60

  /// From a turn the spring needs less than this to its target, which is beyond the boundary.
  private var longestWayBack: Double { isSwinging ? .pi / frequency : .infinity }

  /// Whether the spring goes so far back that it meets the boundary at the other side.
  private func passesOtherBoundary(_ state: State, until turn: Double) -> Bool {
    guard boundaryMode == .lowerAndUpper, turn > 0 else { return false }
    return !boundaryMode.allows(flight(from: state, for: turn).position)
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

    // Without bounces its energy dies away at twice the slowest rate, and with them no slower: only
    // half of that is counted on, and not from the start.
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
    return frequency > 0
      ? atanh(min(frequency * state.velocity / slowing, 1)) / frequency : state.velocity / slowing
  }

  private func acceleration(of state: State) -> Double {
    stiffness * (target - state.position) - 2 * decay * state.velocity
  }

  /// How much `acceleration` grows in a second.
  private func growth(of acceleration: Double, at state: State) -> Double {
    -stiffness * state.velocity - 2 * decay * acceleration
  }

  /// After so short a time that the acceleration grows evenly.
  private func velocity(of state: State, after seconds: Double) -> Double {
    let acceleration = acceleration(of: state)
    return state.velocity
      + (acceleration + growth(of: acceleration, at: state) * seconds / 2) * seconds
  }

  /// The time to `wall`, better the shorter it is; negative once the spring is past it.
  private func way(to wall: Double, from state: State) -> Double {
    let acceleration = acceleration(of: state)
    let time = way(to: wall, from: state, acceleration: acceleration)
    // A growth moves the spring by a sixth of `time` cubed, an acceleration by half of its square.
    return way(
      to: wall, from: state,
      acceleration: acceleration + growth(of: acceleration, at: state) * time / 3)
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
    if seconds < shortStep {
      let acceleration = acceleration(of: start)
      let growth = growth(of: acceleration, at: start)
      let meanVelocity = start.velocity + (acceleration + growth * seconds / 3) * seconds / 2
      return State(
        position: start.position + meanVelocity * seconds,
        velocity: velocity(of: start, after: seconds))
    }

    // What is left of the start, or, as a far target hides a small way, first what is lost of it.
    let isMostlyLost = slowRate * seconds > 1
    func part(_ exponent: Double) -> Double { isMostlyLost ? exp(exponent) : expm1(exponent) }
    let ofDisplacement: Double
    let ofVelocity: Double
    let rise: Double
    if isSwinging {
      let (sine, cosine) = (sin(frequency * seconds), cos(frequency * seconds))
      let loss = exp(-decay * seconds)
      let swing = isMostlyLost ? loss * cosine : expm1(-decay * seconds) + loss * (cosine - 1)
      rise = loss * sine / frequency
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
