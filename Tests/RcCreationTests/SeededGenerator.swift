/// SplitMix64 with the constants of Steele, Lea and Flood, "Fast splittable pseudorandom number
/// generators": a seed gives the same random scenes on every run.
struct SeededGenerator: RandomNumberGenerator {
  private static let increment: UInt64 = 0x9E37_79B9_7F4A_7C15
  private static let firstMix: UInt64 = 0xBF58_476D_1CE4_E5B9
  private static let secondMix: UInt64 = 0x94D0_49BB_1331_11EB
  private static let (firstShift, secondShift, lastShift) = (30, 27, 31)  // lint-ok: SplitMix64's

  /// The seed, until the first number is drawn.
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= Self.increment
    let first = (state ^ (state >> Self.firstShift)) &* Self.firstMix
    let second = (first ^ (first >> Self.secondShift)) &* Self.secondMix
    return second ^ (second >> Self.lastShift)
  }
}
