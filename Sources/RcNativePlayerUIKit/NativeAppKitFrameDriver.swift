#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  /// How the document's own clock asks for frames.
  enum NativeMacFrameDriverMode: Equatable {
    case idle
    case displayLink
    case wake(after: TimeInterval)

    static func resolve(
      needsContinuousFrames: Bool,
      requestsNextFrame: Bool,
      wakeAfter: TimeInterval?,
      isActive: Bool,
      isVisible: Bool,
      reduceMotion: Bool
    ) -> NativeMacFrameDriverMode {
      guard isActive, isVisible else { return .idle }
      if requestsNextFrame || (needsContinuousFrames && !reduceMotion) { return .displayLink }
      if let wakeAfter { return wakeAfter <= 0 ? .displayLink : .wake(after: wakeAfter) }
      return .idle
    }
  }

  /// The clock a document's wake (a wall-clock second, a `WAKE_IN`) is counted down and fired on.
  @MainActor protocol NativeMacWakeClock: AnyObject {
    /// The current time, in seconds.
    var time: TimeInterval { get }
    /// Calls `fire` once, `delay` seconds from now, replacing a wake not yet fired.
    func scheduleWake(after delay: TimeInterval, _ fire: @escaping @MainActor @Sendable () -> Void)
    /// Drops the wake not yet fired.
    func cancelWake()
  }

  /// The system's uptime clock, with a one-shot run-loop timer for the wake.
  @MainActor final class NativeMacUptimeWakeClock: NativeMacWakeClock {
    private var timer: Timer?

    var time: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func scheduleWake(after delay: TimeInterval, _ fire: @escaping @MainActor @Sendable () -> Void)
    {
      cancelWake()
      // The block is a nonisolated `@Sendable` closure, so it hops to the main queue.
      let timer = Timer(timeInterval: delay, repeats: false) { _ in
        DispatchQueue.main.async { fire() }
      }
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    func cancelWake() {
      timer?.invalidate()
      timer = nil
    }
  }

  /// The view a frame driver paces: what it reads to choose frames and what it asks to draw.
  @MainActor protocol NativeMacFrameDriverOwner: NSView {
    /// Whether the document animates on every display refresh: its clock or a moving marquee.
    var needsContinuousFrames: Bool { get }
    /// Whether the installed frame waits for a refinement pass.
    var refinementPassIsOwed: Bool { get }
    /// Resolves and installs the animation frame due on screen at `targetTimestamp`.
    func drawAnimationFrame(dueAt targetTimestamp: TimeInterval)
    /// Runs the owed refinement pass.
    func runOwedRefinementPass()
    /// Resolves and installs the frame the document's wake asked for.
    func drawWakeFrame()
  }

  /// Chooses when the AppKit player draws: on display refreshes while the document animates or a
  /// refinement pass is owed, else at its wake. Animation and the wake pause with the document's
  /// clock (app inactive, no window); an owed refinement pass runs whenever the player is shown.
  @MainActor final class NativeMacFrameDriver {
    /// The display whose refreshes pace animation frames and owed refinement passes.
    let displayFrames: any NativeMacDisplayFrames
    private let wakeClock: any NativeMacWakeClock
    private let applicationIsActive: @MainActor () -> Bool
    private let reduceMotionIsOn: @MainActor () -> Bool
    weak var owner: (any NativeMacFrameDriverOwner)?
    /// The time left until the document's wake, counted down on `wakeClock` from `wakeStartedAt`.
    private var remainingWake: TimeInterval?
    private var wakeStartedAt: TimeInterval?
    /// The mode the latest `update()` resolved; display refreshes draw by it.
    private var mode = NativeMacFrameDriverMode.idle
    /// The display's refresh callback, made once.
    private lazy var onRefresh: @MainActor (TimeInterval) -> Void = { [weak self] targetTime in
      self?.displayDidRefresh(targetTimestamp: targetTime)
    }

    init(
      displayFrames: any NativeMacDisplayFrames,
      wakeClock: any NativeMacWakeClock = NativeMacUptimeWakeClock(),
      applicationIsActive: @escaping @MainActor () -> Bool = { NSApplication.shared.isActive },
      reduceMotionIsOn: @escaping @MainActor () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      }
    ) {
      self.displayFrames = displayFrames
      self.wakeClock = wakeClock
      self.applicationIsActive = applicationIsActive
      self.reduceMotionIsOn = reduceMotionIsOn
    }

    /// Whether the app is active; the document's clock runs only while it is.
    var isApplicationActive: Bool { applicationIsActive() }

    /// Whether the user's Reduce Motion setting is on; continuous animation pauses while it is.
    var isReduceMotionOn: Bool { reduceMotionIsOn() }

    /// Takes an installed frame's wake, `delay` seconds from now: a new frame's replaces the pending
    /// one; a refinement pass's may only bring it forward (AndroidX `RemoteComposeState.wakeIn`).
    func frameInstalled(wakeAfter delay: TimeInterval?, isRefinementPass: Bool) {
      guard isRefinementPass else {
        remainingWake = delay
        wakeStartedAt = nil
        return
      }
      guard let delay, delay < timeLeftUntilWake ?? .infinity else { return }

      remainingWake = delay
      wakeStartedAt = nil
      if let owner { mode = animationMode(of: owner) }
      resumeWakeCountdown()
    }

    /// The time left until the pending wake, nil when none is pending.
    private var timeLeftUntilWake: TimeInterval? {
      guard let remainingWake else { return nil }
      guard let wakeStartedAt else { return remainingWake }

      return max(remainingWake - max(wakeClock.time - wakeStartedAt, 0), 0)
    }

    /// Starts or stops the display refreshes and the wake for the owner's current state.
    func update() {
      pauseWakeCountdown()
      guard let owner else { return stop() }

      mode = animationMode(of: owner)
      resumeWakeCountdown()
      if mode == .displayLink || refinementWantsDisplayFrames(owner) {
        displayFrames.start(onRefresh: onRefresh)
      } else {
        displayFrames.stop()
      }
    }

    /// Stops the display refreshes and drops the wake.
    func stop() {
      displayFrames.stop()
      wakeClock.cancelWake()
    }

    private func animationMode(of owner: any NativeMacFrameDriverOwner) -> NativeMacFrameDriverMode
    {
      NativeMacFrameDriverMode.resolve(
        needsContinuousFrames: owner.needsContinuousFrames,
        requestsNextFrame: false,
        wakeAfter: remainingWake,
        isActive: applicationIsActive(),
        isVisible: owner.window != nil,
        reduceMotion: reduceMotionIsOn())
    }

    /// Whether display refreshes run for an owed refinement pass.
    private func refinementWantsDisplayFrames(_ owner: any NativeMacFrameDriverOwner) -> Bool {
      owner.refinementPassIsOwed && owner.refreshPlacement.refreshesWaitForOwedPass
    }

    /// One display refresh: an animation frame while the player is in a window of an active app,
    /// as the base player's link checked; else the owed refinement pass of a shown player. A
    /// refresh that finds neither re-resolves the refreshes.
    private func displayDidRefresh(targetTimestamp: TimeInterval) {
      guard let owner else { return stop() }

      if mode == .displayLink, owner.window != nil, applicationIsActive() {
        owner.drawAnimationFrame(dueAt: targetTimestamp)
      } else if !refinementWantsDisplayFrames(owner) {
        update()
      } else if owner.isShown {
        owner.runOwedRefinementPass()
      }
    }

    private func wakeDidFire() {
      guard let owner, owner.window != nil, applicationIsActive() else { return update() }

      remainingWake = nil
      wakeStartedAt = nil
      owner.drawWakeFrame()
    }

    /// Schedules the pending wake on the wake clock while the owner's clock waits for it; else
    /// drops the scheduled one, keeping the time left.
    private func resumeWakeCountdown() {
      wakeClock.cancelWake()
      guard case .wake(let delay) = mode else { return }

      wakeStartedAt = wakeClock.time
      wakeClock.scheduleWake(after: max(delay, 0)) { [weak self] in self?.wakeDidFire() }
    }

    private func pauseWakeCountdown() {
      remainingWake = timeLeftUntilWake
      wakeStartedAt = nil
    }
  }
#endif
