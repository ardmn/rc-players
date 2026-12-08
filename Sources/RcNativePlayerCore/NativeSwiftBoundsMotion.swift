import Foundation

extension NativeSwiftComponentBoundsState {
  /// A running animation from `origin` to `target` over `spec`'s motion duration and easing.
  struct Motion: Equatable, Sendable {
    var origin: NativeSwiftComponentBounds
    var target: NativeSwiftComponentBounds
    /// Nil until a frame has a finite time; the motion starts on that frame.
    var startSeconds: TimeInterval?
    let spec: NativeSwiftAnimationSpec

    /// How long the motion has run at `timeSeconds`; 0 before it started.
    private func elapsedSeconds(at timeSeconds: TimeInterval) -> TimeInterval {
      startSeconds.map { timeSeconds - $0 } ?? 0
    }

    /// Whether the whole duration has passed. AndroidX ends on eased progress instead, cutting an
    /// overshoot short: bug D43, fixed in CL 4474075.
    func isDone(at timeSeconds: TimeInterval) -> Bool {
      guard hasDuration else { return true }

      return elapsedSeconds(at: timeSeconds) * Self.millisecondsPerSecond
        >= TimeInterval(durationMillis)
    }

    /// The duration in whole milliseconds; 0 when it is not finite and positive.
    private var durationMillis: Float {
      spec.motionDuration.isFinite ? max(spec.motionDuration.rounded(), 0) : 0
    }

    private var hasDuration: Bool { durationMillis > 0 }

    /// Eased progress at `timeSeconds`: 0 before the start, so a clock that went back replays
    /// from the origin, and 1 for a zero duration.
    private func easedProgress(at timeSeconds: TimeInterval) -> Float {
      guard hasDuration else { return 1 }

      let elapsedMillis = Float(elapsedSeconds(at: timeSeconds) * Self.millisecondsPerSecond)
      return NativeSwiftFloatAnimationRuntime.easedFraction(
        min(max(elapsedMillis / durationMillis, 0), 1), easingType: spec.motionEasingType)
    }

    /// The bounds shown at `timeSeconds`. An overshooting easing may move past either end, but
    /// never to a negative size.
    func bounds(at timeSeconds: TimeInterval) -> NativeSwiftComponentBounds {
      guard !isDone(at: timeSeconds) else { return target }

      var shown = NativeSwiftComponentBounds.interpolated(
        from: origin, to: target, progress: easedProgress(at: timeSeconds))
      guard shown.isFinite else { return target }
      shown.width = max(shown.width, 0)
      shown.height = max(shown.height, 0)
      return shown
    }

    /// A new motion to `target` from the bounds shown now. AndroidX keeps the old start time
    /// instead: bug D42, fixed in CL 4474075.
    func restarted(
      towards target: NativeSwiftComponentBounds, at timeSeconds: TimeInterval,
      shownBounds: NativeSwiftComponentBounds, clockWentBackSinceShown: Bool,
      startingAt startSeconds: TimeInterval?, spec newSpec: NativeSwiftAnimationSpec?
    ) -> Motion {
      // After the clock went back, `bounds(at:)` would replay from the origin; keep what is shown.
      let clockWentBack =
        clockWentBackSinceShown || (self.startSeconds.map { timeSeconds < $0 } ?? false)
      return Motion(
        origin: clockWentBack ? shownBounds : bounds(at: timeSeconds), target: target,
        startSeconds: startSeconds, spec: newSpec ?? .default)
    }

    private static let millisecondsPerSecond: TimeInterval = 1_000
  }
}
