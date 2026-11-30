import Foundation

/// AndroidX's `MarqueeModifierOperation`, with its float fields resolved for the frame.
///
/// A marquee does not set `needsContinuousFrames`: content that fits its box never moves, and only
/// the host's measurement knows whether it does. A host keeps the frames coming while `moves` holds,
/// as the Compose player acquires frame demand only for an overflowing marquee.
public struct NativeSwiftMarqueeSnapshot: Equatable, Sendable {
  /// How many sweeps to run; -1 repeats forever. The reference's sinusoidal timeline ignores it.
  public let iterations: Int
  /// 0 starts immediately, 1 only while focused.
  public let animationMode: Int
  public let repeatDelayMillis: Float
  public let initialDelayMillis: Float
  /// The gap after the content before it repeats, in the document's dimension units.
  public let spacing: Float
  /// Speed in dp per second.
  public let velocity: Float

  public init(
    iterations: Int, animationMode: Int, repeatDelayMillis: Float, initialDelayMillis: Float,
    spacing: Float, velocity: Float
  ) {
    self.iterations = iterations
    self.animationMode = animationMode
    self.repeatDelayMillis = repeatDelayMillis
    self.initialDelayMillis = initialDelayMillis
    self.spacing = spacing
    self.velocity = velocity
  }

  /// The horizontal offset the content is drawn at, `elapsedSeconds` after the first paint.
  ///
  /// The reference's (`androidXMarqueeOffset` in `RcMarqueeTimeline.kt`) sinusoidal timeline:
  /// `MarqueeModifierOperation` latches its start as *first paint + initial delay*, holds still
  /// until a further initial delay has passed, and then takes its phase from that latched start —
  /// so the content rests for twice the delay, and the cycle it then joins is already one delay in.
  /// Rebasing the phase to the moment motion begins would run a delay behind AndroidX throughout.
  ///
  /// - Parameter overflowDistance: how far the content, plus `spacing`, overruns the component.
  public func offset(
    overflowDistance: Float, density: Float, elapsedSeconds: TimeInterval
  ) -> Float {
    guard let durationSeconds = sweepSeconds(overflowDistance: overflowDistance, density: density)
    else { return 0 }
    let initialDelaySeconds = initialDelayMillis / 1_000
    let sinceStartSeconds = Float(elapsedSeconds) - initialDelaySeconds
    guard sinceStartSeconds > initialDelaySeconds else { return 0 }
    let phase = sinceStartSeconds.truncatingRemainder(dividingBy: durationSeconds) / durationSeconds
    return -overflowDistance * ((1 - cos(phase * 2 * Float.pi)) / 2)
  }

  /// Whether the content ever leaves its rest position, so a host needs frames for it: only with a
  /// sweep `offset` can run.
  public func moves(overflowDistance: Float, density: Float) -> Bool {
    sweepSeconds(overflowDistance: overflowDistance, density: density) != nil
  }

  /// One sweep's duration, or nil when it is not finite and positive (no overflow, a velocity of 0
  /// or NaN), where `androidXMarqueeOffset` holds the content still. AndroidX divides by the signed
  /// velocity, but its phase only feeds a cosine, so a negative velocity sweeps as its magnitude.
  private func sweepSeconds(overflowDistance: Float, density: Float) -> Float? {
    guard overflowDistance > 0 else { return nil }
    let durationSeconds = overflowDistance / (density * velocity.magnitude)
    return durationSeconds.isFinite && durationSeconds > 0 ? durationSeconds : nil
  }
}
