import Foundation

#if canImport(QuartzCore)
  import QuartzCore
#endif

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// Injectable monotonic time source used by the native player's animation timeline.
public protocol RemoteComposeNativePlayerClock: Sendable {
  func now() -> TimeInterval

  /// The host's absolute time, for a document that reads a calendar or time-of-day variable.
  ///
  /// Defaulted to nil so a test clock stays a test clock: a document that never reads those
  /// variables is unaffected, and a test that wants them supplies a fixed instant rather than
  /// inheriting the wall clock and becoming time-dependent.
  func wallClock() -> NativeSwiftWallClock?
}

extension RemoteComposeNativePlayerClock {
  public func wallClock() -> NativeSwiftWallClock? { nil }
}

public struct RemoteComposeNativeSystemClock: RemoteComposeNativePlayerClock, Sendable {
  public init() {}

  /// Monotonic seconds on the same host time base as `CADisplayLink` timestamps.
  ///
  /// `CACurrentMediaTime()` rather than `ProcessInfo.systemUptime`: both read the mach host clock,
  /// but `systemUptime` is a required-reason API (system boot time) in Apple's privacy manifest
  /// rules, and an animation clock has no business depending on one.
  public func now() -> TimeInterval {
    #if canImport(QuartzCore)
      CACurrentMediaTime()
    #else
      ProcessInfo.processInfo.systemUptime
    #endif
  }

  public func wallClock() -> NativeSwiftWallClock? {
    let date = Date()
    let instant = Int64((date.timeIntervalSince1970 * 1000).rounded())
    return NativeSwiftWallClock(
      epochMillis: instant,
      offsetSeconds: TimeZone.current.secondsFromGMT(for: date), timeZone: .current)
  }
}

enum NativeFrameDriverMode: Equatable, Sendable {
  case idle
  case displayLink
  case wake(after: TimeInterval)
}

struct NativeFrameSchedule: Equatable, Sendable {
  var needsContinuousFrames: Bool
  var requestsNextFrame: Bool
  var wakeAfter: TimeInterval?

  static let idle = NativeFrameSchedule(
    needsContinuousFrames: false, requestsNextFrame: false, wakeAfter: nil)

  func driverMode(isActive: Bool, isVisible: Bool, reduceMotion: Bool) -> NativeFrameDriverMode {
    guard isActive, isVisible else { return .idle }
    if requestsNextFrame { return .displayLink }
    if needsContinuousFrames, !reduceMotion { return .displayLink }
    if let wakeAfter { return wakeAfter <= 0 ? .displayLink : .wake(after: wakeAfter) }
    return .idle
  }
}

/// Retains the remaining active delay while a view is hidden or the application is suspended.
struct NativeWakeCountdown: Equatable, Sendable {
  private(set) var remaining: TimeInterval?
  private var startedAt: TimeInterval?

  mutating func reset(after delay: TimeInterval?) {
    remaining = delay.map { max($0, 0) }
    startedAt = nil
  }

  mutating func pause(at now: TimeInterval) {
    guard let startedAt, let remaining else { return }
    self.remaining = max(remaining - max(now - startedAt, 0), 0)
    self.startedAt = nil
  }

  mutating func start(after fallbackDelay: TimeInterval, at now: TimeInterval) -> TimeInterval {
    pause(at: now)
    if remaining == nil { remaining = max(fallbackDelay, 0) }
    startedAt = now
    return remaining ?? 0
  }

  mutating func complete() {
    remaining = nil
    startedAt = nil
  }
}

/// One instant on both clocks of a document, which are only ever read and kept together.
struct NativeDocumentInstant: Sendable {
  /// The document's own time, in seconds.
  let time: TimeInterval
  let wallClock: NativeSwiftWallClock?
}

/// Accumulates only active monotonic time, so suspension never causes a resumed animation to jump.
struct NativeAnimationTimeline: Equatable, Sendable {
  private(set) var elapsed: TimeInterval = 0
  private var lastActiveTime: TimeInterval?
  private var lastPausedTime: TimeInterval?

  /// Whether active time is currently accumulating, i.e. the timeline is not paused.
  var isRunning: Bool { lastActiveTime != nil }

  mutating func reset(at now: TimeInterval, active: Bool) {
    elapsed = 0
    lastActiveTime = active ? now : nil
    lastPausedTime = active ? nil : now
  }

  mutating func sample(at now: TimeInterval) -> TimeInterval {
    if let lastActiveTime {
      elapsed += max(now - lastActiveTime, 0)
      self.lastActiveTime = max(now, lastActiveTime)
    } else {
      self.lastActiveTime = now
    }
    return elapsed
  }

  /// Advances logical time for functional one-shot work while decorative animation is paused.
  mutating func sampleFunctional(at now: TimeInterval) -> TimeInterval {
    guard let lastPausedTime else {
      self.lastPausedTime = now
      return elapsed
    }
    elapsed += max(now - lastPausedTime, 0)
    self.lastPausedTime = max(now, lastPausedTime)
    return elapsed
  }

  /// Now, on both clocks, for an input that `happensNow`: not a scroll layout, and somebody sees
  /// the player. Nil while paused too, for Reduce Motion, so that an input moves no decorative
  /// motion: the input then happens at the last instant.
  mutating func inputInstant(
    on clock: any RemoteComposeNativePlayerClock, happensNow: Bool
  ) -> NativeDocumentInstant? {
    guard happensNow, isRunning else { return nil }
    return NativeDocumentInstant(time: sample(at: clock.now()), wallClock: clock.wallClock())
  }

  mutating func advance(to time: TimeInterval, at now: TimeInterval) -> TimeInterval {
    guard time.isFinite else { return elapsed }
    elapsed = max(elapsed, time)
    if lastActiveTime != nil {
      lastActiveTime = now
    } else {
      lastPausedTime = now
    }
    return elapsed
  }

  mutating func pause(at now: TimeInterval) {
    if lastActiveTime != nil { _ = sample(at: now) }
    lastActiveTime = nil
    lastPausedTime = now
  }

  mutating func resume(at now: TimeInterval) {
    guard lastActiveTime == nil else { return }
    lastActiveTime = now
    lastPausedTime = nil
  }
}
