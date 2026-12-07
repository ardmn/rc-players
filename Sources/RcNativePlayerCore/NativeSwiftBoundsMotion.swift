import Foundation

extension NativeSwiftBoundsAnimator {
  /// A running animation from `origin` to `target` over `spec`'s motion duration and easing.
  struct Motion: Equatable, Sendable {
    var origin: NativeSwiftComponentBounds
    var target: NativeSwiftComponentBounds
    var startSeconds: TimeInterval
    let spec: NativeSwiftAnimationSpec

    /// Whether the whole duration has passed. AndroidX ends on eased progress instead, cutting an
    /// overshoot short: bug D43, fixed by CL 4474075 (not on androidx-main yet).
    func isDone(at timeSeconds: TimeInterval) -> Bool {
      guard hasDuration else { return true }

      return (timeSeconds - startSeconds) * Self.millisecondsPerSecond
        >= TimeInterval(durationMillis)
    }

    /// The duration in whole milliseconds; 0 when it is not finite and positive.
    private var durationMillis: Float {
      spec.motionDuration.isFinite ? max(spec.motionDuration.rounded(), 0) : 0
    }

    private var hasDuration: Bool { durationMillis > 0 }

    /// Eased progress at `timeSeconds`: 0 before the start and 1 for a zero duration.
    private func easedProgress(at timeSeconds: TimeInterval) -> Float {
      guard hasDuration else { return 1 }

      let elapsedMillis = Float((timeSeconds - startSeconds) * Self.millisecondsPerSecond)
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

    /// A new motion to `target` from `origin`, by default the bounds shown at `timeSeconds`.
    /// AndroidX keeps the old start time instead: bug D42, fixed by CL 4474075.
    func restarted(
      towards target: NativeSwiftComponentBounds, at timeSeconds: TimeInterval,
      from origin: NativeSwiftComponentBounds? = nil, spec newSpec: NativeSwiftAnimationSpec?
    ) -> Motion {
      Motion(
        origin: origin ?? bounds(at: timeSeconds), target: target, startSeconds: timeSeconds,
        spec: newSpec ?? .default)
    }

    private static let millisecondsPerSecond = TimeInterval(
      NativeSwiftDocumentSession.millisecondsPerSecond)
  }
}
