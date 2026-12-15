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
    /// Whether a refinement pass changed the installed frame and no paint has checked it since.
    var refinementPassIsOwed: Bool { get }
    /// One paint: the animation frame due on screen at `targetTimestamp` when given, then, while
    /// the player is shown, its refinement passes (more while refinement is paused).
    func paint(animationFrameDueAt targetTimestamp: TimeInterval?)
    /// Resolves and installs the frame the document's wake asked for.
    func drawWakeFrame()
  }

  /// Chooses when the AppKit player draws: on display refreshes while the document animates or a
  /// refinement pass is owed, else at its wake. Animation and the wake pause with the document's
  /// clock (app inactive, no window); an owed refinement pass runs while the player is shown in an
  /// active app with Reduce Motion off.
  @MainActor final class NativeMacFrameDriver {
    /// The display whose refreshes pace animation frames and owed refinement passes.
    private let displayFrames: any NativeMacDisplayFrames
    private let wakeClock: any NativeMacWakeClock
    private let applicationIsActive: @MainActor () -> Bool
    private let reduceMotionIsOn: @MainActor () -> Bool
    weak var owner: (any NativeMacFrameDriverOwner)?
    /// The time left until the document's wake, counted down on `wakeClock` from `wakeStartedAt`.
    private var remainingWake: TimeInterval?
    private var wakeStartedAt: TimeInterval?
    /// The mode the latest `update()` resolved; display refreshes draw by it.
    private var mode = NativeMacFrameDriverMode.idle
    /// Whether the current refinement pause has painted on a shown player; it paints once.
    private var pauseIsSettled = false
    /// Whether `stop()` ended the frames for good: a failed frame would fail again, so nothing
    /// restarts them until a new document gets a new driver.
    private var isStopped = false
    /// Counts the wakes scheduled or cancelled; a callback the clock posted for an earlier one is
    /// stale, as a cancel cannot recall a callback already posted to the main queue.
    private var wakeGeneration = 0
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
      guard !isStopped, let owner else { return }

      // A pass changed the frame: a display refresh checks it.
      if refinementWantsDisplayFrames(owner) { displayFrames.start(onRefresh: onRefresh) }
      guard let delay, delay < timeLeftUntilWake ?? .infinity else { return }

      remainingWake = delay
      wakeStartedAt = nil
      mode = animationMode(of: owner)
      resumeWakeCountdown()
    }

    /// The time left until the pending wake, nil when none is pending.
    private var timeLeftUntilWake: TimeInterval? {
      guard let remainingWake else { return nil }
      guard let wakeStartedAt else { return remainingWake }

      return max(remainingWake - max(wakeClock.time - wakeStartedAt, 0), 0)
    }

    /// Starts or stops the display refreshes and the wake for the owner's current state; the first
    /// update of a refinement pause that finds the player shown paints its owed passes once.
    func update() {
      guard !isStopped else { return }

      pauseWakeCountdown()
      guard let owner else { return stop() }

      if !refinementIsPaused { pauseIsSettled = false }
      settleForPause(owner)
      mode = animationMode(of: owner)
      resumeWakeCountdown()
      if mode == .displayLink || refinementWantsDisplayFrames(owner) {
        displayFrames.start(onRefresh: onRefresh)
      } else {
        displayFrames.stop()
      }
    }

    /// Stops the display refreshes and drops the wake, for good.
    func stop() {
      isStopped = true
      displayFrames.stop()
      cancelWake()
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

    /// Whether display refreshes will paint an owed refinement pass: in a visible window they run
    /// while the player is shown and resume when it is shown again, the app is active again or
    /// Reduce Motion goes off, until the driver stops.
    var refinementRefreshesWillCome: Bool { !isStopped && owner?.window?.isVisible == true }

    /// Whether refinement is paused: the app is inactive or Reduce Motion is on. A shown player's
    /// paint then runs a captured frame's passes, and owed passes get no display refreshes.
    var refinementIsPaused: Bool { !applicationIsActive() || reduceMotionIsOn() }

    /// Whether display refreshes run for an owed refinement pass: while the player is in a window,
    /// not hidden, and refinement is not paused or its pause has not yet settled. A paused pass
    /// waits; a new frame (a wake, an input) still refines. An ordered-out window's refreshes
    /// resume once ordered in.
    private func refinementWantsDisplayFrames(_ owner: any NativeMacFrameDriverOwner) -> Bool {
      owner.refinementPassIsOwed && owner.window != nil && !owner.isHiddenOrHasHiddenAncestor
        && !(refinementIsPaused && pauseIsSettled)
    }

    /// Paints a pause's owed passes once the player is shown, so they settle within a captured
    /// frame's passes instead of half-way; the refreshes then stop until the pause ends.
    private func settleForPause(_ owner: any NativeMacFrameDriverOwner) {
      guard refinementIsPaused, !pauseIsSettled, owner.isShown else { return }

      pauseIsSettled = true
      if owner.refinementPassIsOwed { owner.paint(animationFrameDueAt: nil) }
    }

    /// One refresh paints the animation frame (window and active app, as the base link checked)
    /// and the owed passes together (RemoteComposeView.java:1362-1372 @eea249910d72).
    private func displayDidRefresh(targetTimestamp: TimeInterval) {
      guard let owner else { return stop() }

      // A pass may have made the document animate since the latest update.
      if mode != .displayLink { mode = animationMode(of: owner) }
      let animates = mode == .displayLink && owner.window != nil && applicationIsActive()
      guard animates || refinementWantsDisplayFrames(owner) else { return update() }
      // A pause not yet settled keeps the refreshes only until its player is shown.
      guard animates || !refinementIsPaused else {
        settleForPause(owner)
        if pauseIsSettled { update() }
        return
      }

      owner.paint(animationFrameDueAt: animates ? targetTimestamp : nil)
    }

    private func wakeDidFire(generation: Int) {
      guard generation == wakeGeneration else { return }
      guard let owner, owner.window != nil, applicationIsActive() else { return update() }

      remainingWake = nil
      wakeStartedAt = nil
      owner.drawWakeFrame()
    }

    /// Schedules the pending wake on the wake clock while the owner's clock waits for it; else
    /// drops the scheduled one, keeping the time left.
    private func resumeWakeCountdown() {
      cancelWake()
      guard case .wake(let delay) = mode else { return }

      wakeStartedAt = wakeClock.time
      let generation = wakeGeneration
      wakeClock.scheduleWake(after: max(delay, 0)) { [weak self] in
        self?.wakeDidFire(generation: generation)
      }
    }

    private func cancelWake() {
      wakeGeneration += 1
      wakeClock.cancelWake()
    }

    private func pauseWakeCountdown() {
      remainingWake = timeLeftUntilWake
      wakeStartedAt = nil
    }
  }
#endif
