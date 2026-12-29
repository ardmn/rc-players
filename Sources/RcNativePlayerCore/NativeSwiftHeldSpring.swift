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
  private let boundary: Double
  /// A small part of the time in which the acceleration changes.
  private let shortStep: Double

  /// One frame ends after this many bounces, which only a very stiff spring meets in a long pause.
  /// It goes on bouncing from there in the next one.
  private static let mostBounces = 1_000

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
    boundary = boundaryMode.nearestAllowed(to: target)
    shortStep = 1e-3 / (stiffness.squareRoot() + decay)
  }

  /// The spring `seconds` after `start`; nil once it rests at its boundary.
  func state(after seconds: Double, from start: State) -> State? {
    var state = placedInside(start)
    var left = seconds
    for _ in 0..<Self.mostBounces {
      if isAtRest(state) { return nil }
      let bounce = nextBounce(from: state, within: left)
      state = bounce.state
      left -= bounce.seconds
      if left <= 0 { break }
    }
    return isAtRest(state) ? nil : state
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
    for _ in 0..<Self.mostSteps {
      let state = flight(from: start, for: seconds)
      let isBeyondWall = !boundaryMode.allows(state.position)
      if !isBeyondWall, seconds == late { return (state, seconds) }

      if isBeyondWall { (late, isLateBeyondWall) = (seconds, true) } else { early = seconds }
      let step = way(to: wall, from: state)
      velocity = self.velocity(of: state, after: step)
      seconds += step
      // A wall that it meets after the end of the frame is for the next one.
      if abs(step) < shortStep, isLateBeyondWall || seconds <= late { break }
      if !(seconds > early && seconds < late) {
        seconds = isLateBeyondWall ? early + (late - early) / 2 : late
      }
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
    let displacement = state.position - target
    let reach = displacement * displacement + state.velocity * state.velocity / stiffness
    let other = 1 - boundary - target
    return reach > other * other && !boundaryMode.allows(flight(from: state, for: turn).position)
  }

  /// Whether the spring cannot go farther than the threshold back from its boundary. Measured from
  /// there, as a far target hides such a distance.
  private func isAtRest(_ state: State) -> Bool {
    let held = abs(target - boundary)
    let left = abs(state.position - boundary)
    return stiffness * left * (2 * held + left) + state.velocity * state.velocity
      <= stiffness * stopThreshold * (2 * held + stopThreshold)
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

  /// The equation's solution where no boundary is met. It adds the change to the position: a far
  /// target hides a small one.
  private func flight(from start: State, for seconds: Double) -> State {
    // What is added for each unit of displacement, less that of `velocityChange`, and of velocity.
    let displacementChange: Double
    let velocityChange: Double
    let rise: Double
    if isSwinging {
      let (sine, cosine) = (sin(frequency * seconds), cos(frequency * seconds))
      let lossChange = expm1(-decay * seconds)
      let loss = 1 + lossChange
      let cosineChange = cosine > 0 ? -sine * sine / (1 + cosine) : cosine - 1
      let change = lossChange + loss * cosineChange
      rise = loss * sine / frequency
      displacementChange = change + decay * rise
      velocityChange = change - decay * rise
    } else if frequency > 0 {
      let slowRate = stiffness / (decay + frequency)
      let slow = expm1(-slowRate * seconds)
      let fast = expm1(-(decay + frequency) * seconds)
      rise = (slow - fast) / (2 * frequency)
      // Not from `rise`: for a weak spring the parts of `fast` would hide those of `slow`.
      let share = slowRate / (2 * frequency)
      displacementChange = slow + (slow - fast) * share
      velocityChange = fast - (slow - fast) * share
    } else {
      let change = expm1(-decay * seconds)
      rise = seconds * exp(-decay * seconds)
      displacementChange = change + decay * rise
      velocityChange = change - decay * rise
    }
    let displacement = start.position - target
    return State(
      position: start.position + displacementChange * displacement + rise * start.velocity,
      velocity: start.velocity - stiffness * rise * displacement + velocityChange * start.velocity)
  }
}
