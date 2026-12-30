import Foundation
import RcNativePlayerCore

@testable import RcNativePlayerUIKit

extension NativePlayerEngine {
  /// Applies `input` at the time a document opens, for the tests where the time plays no part.
  func apply(_ input: Input) throws -> Update { try apply(input, at: 0) }

  /// Applies `input` at one instant of the document's time and the host's wall clock.
  func apply(
    _ input: Input, at time: TimeInterval, wallClock: NativeSwiftWallClock? = nil
  ) throws -> Update {
    try apply(input, at: NativeDocumentInstant(time: time, wallClock: wallClock))
  }
}

/// A clock that stands at one reading.
private struct ClockStandingAt: RemoteComposeNativePlayerClock {
  let reading: TimeInterval

  func now() -> TimeInterval { reading }
}

extension NativeAnimationTimeline {
  /// The document's time at which an input happens when the clock reads `now`.
  mutating func inputTime(at now: TimeInterval, isShown: Bool) -> TimeInterval {
    inputInstant(on: ClockStandingAt(reading: now), happensNow: isShown)?.time ?? elapsed
  }
}
