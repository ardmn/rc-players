/// SplitMix64, constants as in Java's `SplittableRandom` (Steele, Lea, Flood, OOPSLA 2014): the
/// same seed gives the same sequence on any host, so a seeded test replays exactly.
public struct SplitMix64: RandomNumberGenerator {
  private var state: UInt64

  public init(seed: UInt64) { state = seed }

  public mutating func next() -> UInt64 {
    state = state &+ 0x9E37_79B9_7F4A_7C15  // lint-ok: SplitMix64
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9  // lint-ok: SplitMix64
    mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB  // lint-ok: SplitMix64
    return mixed ^ (mixed >> 31)  // lint-ok: SplitMix64
  }

  /// A value below `upperBound`, or 0 when it is 0.
  public mutating func next(upperBound: UInt64) -> UInt64 {
    upperBound == 0 ? 0 : next() % upperBound
  }
}
