import Foundation

/// The equation of a spring that a boundary holds, solved from bounce to bounce by halving.
///
/// `away` is its distance from that boundary and `speed` how fast this grows. The other boundary,
/// if there is one, is at 1.
struct HeldMotion {
  let targetBeyond: Double
  let stiffness: Double
  let damping: Double
  let hasFarBoundary: Bool
  var away: Double
  var speed: Double
  private(set) var bounces = 0
  private(set) var lastBounceEnergy = 0.0

  init(
    targetBeyond: Double, stiffness: Double, damping: Double, hasFarBoundary: Bool, away: Double,
    speed: Double
  ) {
    (self.targetBeyond, self.stiffness, self.damping) = (targetBeyond, stiffness, damping)
    (self.hasFarBoundary, self.away, self.speed) = (hasFarBoundary, away, speed)
  }

  private var pull: Double { stiffness * targetBeyond }
  /// Measured from its boundary, for a mass of 1.
  var energy: Double { speed * speed / 2 + pull * away + stiffness * away * away / 2 }
  /// How far from its boundary this energy can take it.
  var height: Double {
    2 * energy / (pull + (pull * pull + 2 * stiffness * energy).squareRoot())
  }
  /// Its speed if it were at its boundary.
  var topSpeed: Double { (2 * energy).squareRoot() }

  /// Where it is after a time without a boundary, for a damping ratio of at most 1.
  func free(for seconds: Double) -> HeldMotion {
    let fromTarget = away + targetBeyond
    let decay = damping / 2
    let frequency = max(stiffness - decay * decay, 0).squareRoot()
    let cosine = cos(frequency * seconds)
    let sine = frequency > 0 ? sin(frequency * seconds) / frequency : seconds
    let left = exp(-decay * seconds)
    var moved = self
    moved.away = left * (fromTarget * cosine + (speed + decay * fromTarget) * sine) - targetBeyond
    moved.speed = left * (speed * cosine - (decay * speed + stiffness * fromTarget) * sine)
    return moved
  }

  /// The end of the time in which `holds` is true, within `range`.
  private func end(within range: ClosedRange<Double>, of holds: (HeldMotion) -> Bool) -> Double {
    var (low, high) = (range.lowerBound, range.upperBound)
    while case let middle = (low + high) / 2, high - low > 1e-15 * high {
      if holds(free(for: middle)) { low = middle } else { high = middle }
    }
    return high
  }

  /// The first of doubled times, from less than a flight, at which `holds` is false.
  private func bound(from start: Double, while holds: (HeldMotion) -> Bool) -> Double {
    var step = min(topSpeed / (pull + damping * topSpeed), 1 / stiffness.squareRoot()) / 4
    while holds(free(for: start + step)) { step *= 2 }
    return start + step
  }

  /// The next meeting with a boundary.
  private var meeting: (seconds: Double, atFarBoundary: Bool) {
    let rises: (HeldMotion) -> Bool = { $0.speed > 0 }
    let turn = speed > 0 ? end(within: 0...bound(from: 0, while: rises), of: rises) : 0
    // Released at the far boundary it comes back to it, but for the last digits.
    if hasFarBoundary, free(for: turn).away > 1 + 1e-9 {
      return (end(within: 0...turn) { $0.away < 1 }, true)
    }
    let isAway: (HeldMotion) -> Bool = { $0.away > 0 }
    return (end(within: turn...bound(from: turn, while: isAway), of: isAway), false)
  }

  var secondsToBounce: Double { meeting.seconds }

  /// Moves it to its next bounce and returns the time this took.
  @discardableResult
  mutating func bounce() -> Double {
    bounce(at: meeting)
  }

  private mutating func bounce(at meeting: (seconds: Double, atFarBoundary: Bool)) -> Double {
    let (seconds, atFarBoundary) = meeting
    speed = -free(for: seconds).speed
    away = atFarBoundary ? 1 : 0
    bounces += 1
    lastBounceEnergy = energy
    return seconds
  }

  /// The motion after `seconds`, or at the bounce from which it goes no higher than `restHeight`.
  func played(for seconds: Double, until restHeight: Double = 0) -> HeldMotion {
    var (motion, left) = (self, seconds)
    while motion.height > restHeight {
      let next = motion.meeting
      guard next.seconds <= left else { return motion.free(for: left) }
      left -= motion.bounce(at: next)
    }
    return motion
  }

  /// The time after which it goes no higher than `restHeight`.
  func secondsToRest(within restHeight: Double) -> Double {
    let isHigher: (HeldMotion) -> Bool = { $0.height > restHeight }
    var (next, last, seconds) = (self, self, 0.0)
    while isHigher(next) {
      last = next
      seconds += next.bounce()
    }
    let lastFlight = last.secondsToBounce
    return seconds - lastFlight + last.end(within: 0...lastFlight, of: isHigher)
  }
}
