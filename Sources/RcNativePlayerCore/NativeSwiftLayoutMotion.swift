import Foundation

#if canImport(CoreGraphics)
  import CoreGraphics
#endif

/// A component moving from the bounds it showed to the bounds layout gave it, in its parent's
/// layout space: AndroidX's `ComponentAnimation` geometry track (ComponentAnimation.java:67-78 at
/// androidx-main 2aaa8d5aa2cf).
public struct NativeSwiftLayoutMotion: Equatable, Sendable {
  /// The bounds shown when the motion started.
  public let origin: CGRect
  /// The bounds layout gave the component.
  public let target: CGRect
  /// The host clock, in seconds, when the motion started.
  public let startSeconds: TimeInterval
  /// The component's motion duration and easing.
  public let spec: NativeSwiftAnimationSpec

  /// Whether the whole duration has passed at `now`: AndroidX ends by elapsed time, so an
  /// overshooting curve plays to its end (`isGeomDone`, ComponentAnimation.java:422-427).
  public func isDone(at now: TimeInterval) -> Bool {
    elapsedMillis(at: now) >= durationMillis
  }

  /// The bounds shown at `now`: the origin while no time has elapsed, as after a clock that went
  /// back, and the target once the duration has passed (`evaluate`, ComponentAnimation.java:247-253).
  /// An overshooting curve may pass either end, but never to a negative size.
  public func bounds(at now: TimeInterval) -> CGRect {
    let progress = CGFloat(easedProgress(at: now))
    func mix(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * progress }
    return CGRect(
      x: mix(origin.minX, target.minX), y: mix(origin.minY, target.minY),
      width: max(mix(origin.width, target.width), 0),
      height: max(mix(origin.height, target.height), 0))
  }

  /// `sanitizeDuration` (ComponentAnimation.java:195-197); the decoder already refuses a negative
  /// or non-finite one.
  private var durationMillis: Double { Double(max(spec.motionDuration, 0)) }

  /// Elapsed whole milliseconds, as AndroidX's clock counts (`RemoteClock.millis()`,
  /// RemoteComposeView.java:135-141); rounding absorbs the error of seconds held in a `Double`.
  private func elapsedMillis(at now: TimeInterval) -> Double {
    (now * Self.millisecondsPerSecond).rounded()
      - (startSeconds * Self.millisecondsPerSecond).rounded()
  }

  /// `evalTrackProgress` (ComponentAnimation.java:227-244).
  private func easedProgress(at now: TimeInterval) -> Float {
    let elapsed = elapsedMillis(at: now)
    guard elapsed > 0 else { return 0 }
    guard elapsed < durationMillis else { return 1 }

    let linear = Float(elapsed / durationMillis)
    let eased = NativeSwiftFloatAnimationRuntime.easedFraction(
      linear, easingType: spec.motionEasingType)
    return eased.isNaN ? linear : eased
  }

  private static let millisecondsPerSecond: Double = 1_000
}

/// Where a component is after one layout pass: the bounds layout gave it, the motion it plays, and
/// the bounds it shows now.
public struct NativeSwiftLayoutPlacement: Equatable, Sendable {
  public let laidOut: CGRect
  public let motion: NativeSwiftLayoutMotion?
  public let shown: CGRect

  /// Places a component that layout put at `target` at host time `now`, as AndroidX's
  /// `Component.applyCompositionalLayout` does (Component.java:1250-1346).
  ///
  /// - Parameters:
  ///   - laidOut: The bounds the previous layout gave it; nil on its first layout or after it was
  ///     gone.
  ///   - motion: The motion it was playing.
  ///   - canAnimate: Whether the host and the component allow animating (AndroidX's `canAnimate`
  ///     without `mFirstLayout`, which `laidOut` carries).
  /// - Returns: A snap to `target` when it cannot animate; the running motion when the target did
  ///   not change; otherwise a new motion from the bounds shown now, starting now.
  public static func place(
    target: CGRect, laidOut: CGRect?, motion: NativeSwiftLayoutMotion?, canAnimate: Bool,
    spec: NativeSwiftAnimationSpec, now: TimeInterval
  ) -> NativeSwiftLayoutPlacement {
    let snap = NativeSwiftLayoutPlacement(laidOut: target, motion: nil, shown: target)
    guard canAnimate, let laidOut, now.isFinite, target.isFiniteRect else { return snap }

    let running = motion.flatMap { $0.isDone(at: now) ? nil : $0 }
    if target == laidOut {
      return running.map {
        NativeSwiftLayoutPlacement(laidOut: target, motion: $0, shown: $0.bounds(at: now))
      }
        ?? snap
    }
    let origin = running?.bounds(at: now) ?? laidOut
    let next = NativeSwiftLayoutMotion(
      origin: origin, target: target, startSeconds: now, spec: spec)
    guard !next.isDone(at: now) else { return snap }

    return NativeSwiftLayoutPlacement(laidOut: target, motion: next, shown: origin)
  }
}

extension CGRect {
  fileprivate var isFiniteRect: Bool {
    minX.isFinite && minY.isFinite && width.isFinite && height.isFinite
  }
}
