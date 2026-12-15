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

  /// What draws the AppKit player's next frame: the one state its frame driver decides by.
  enum NativeMacFrameSource: Equatable {
    /// Refinement runs; the document's clock draws as the mode says.
    case running(NativeMacFrameDriverMode)
    /// Refinement is paused and has not painted on a shown player; a timed wake still counts down.
    case pauseSettling(wakeAfter: TimeInterval?)
    /// The pause has painted on a shown player and holds; only a timed wake draws.
    case pauseHolding(wakeAfter: TimeInterval?)
    /// The pause holds, and the next display refresh draws a zero wake a pass asked for, once.
    case pauseDeliveringZeroWake

    /// The wake the wake clock fires, in seconds.
    var timedWake: TimeInterval? {
      switch self {
      case .running(.wake(let delay)): delay
      case .pauseSettling(let delay), .pauseHolding(let delay): delay
      case .running, .pauseDeliveringZeroWake: nil
      }
    }

    /// Whether each display refresh draws a frame of the document's clock.
    var drawsOnDisplayRefresh: Bool {
      self == .running(.displayLink) || self == .pauseDeliveringZeroWake
    }

    /// Whether the pause has painted on a shown player.
    var pauseHasPainted: Bool {
      switch self {
      case .pauseHolding, .pauseDeliveringZeroWake: true
      case .running, .pauseSettling: false
      }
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
  /// active app with Reduce Motion off. Under Reduce Motion the zero wake its frames ask for draws once.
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
    /// What draws the next frame, as the latest `update()` or installed pass resolved it.
    private var source = NativeMacFrameSource.running(.idle)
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

      guard let delay, delay < timeLeftUntilWake ?? .infinity else {
        // A pass changed the frame: a display refresh checks it.
        if refinementWantsDisplayFrames(owner) { displayFrames.start(onRefresh: onRefresh) }
        return
      }

      remainingWake = delay
      wakeStartedAt = nil
      source = nextSource(of: owner, passAskedForAZeroWake: delay <= 0)
      applySource(to: owner)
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

      // A wake the clock was counting down that is due now stays a timed wake, not a zero one.
      let wakeWasCounting = wakeStartedAt != nil
      pauseWakeCountdown()
      guard let owner else { return stop() }

      source = nextSource(of: owner, wakeWasCounting: wakeWasCounting)
      settleForPause(owner)
      applySource(to: owner)
    }

    /// Stops the display refreshes and drops the wake, for good.
    func stop() {
      isStopped = true
      displayFrames.stop()
      cancelWake()
    }

    /// The source for the owner's current state: the document's clock while refinement runs;
    /// while it is paused, a timed wake (one the clock was counting down even once due), and a
    /// zero wake only when a pass asked for it after the pause painted, so a document whose frames
    /// ask for one each draws once.
    private func nextSource(
      of owner: any NativeMacFrameDriverOwner, passAskedForAZeroWake: Bool = false,
      wakeWasCounting: Bool = false
    ) -> NativeMacFrameSource {
      let clockRuns = applicationIsActive() && owner.window != nil
      guard refinementIsPaused else {
        return .running(
          NativeMacFrameDriverMode.resolve(
            needsContinuousFrames: owner.needsContinuousFrames,
            requestsNextFrame: false,
            wakeAfter: remainingWake,
            isActive: applicationIsActive(),
            isVisible: owner.window != nil,
            reduceMotion: reduceMotionIsOn()))
      }

      let timedWake =
        clockRuns ? remainingWake.flatMap { $0 > 0 || wakeWasCounting ? $0 : nil } : nil
      guard source.pauseHasPainted else { return .pauseSettling(wakeAfter: timedWake) }

      let deliversZeroWake = source == .pauseDeliveringZeroWake || passAskedForAZeroWake
      return deliversZeroWake && clockRuns
        ? .pauseDeliveringZeroWake : .pauseHolding(wakeAfter: timedWake)
    }

    /// Schedules the source's wake and runs the display refreshes it, or an owed pass, needs.
    private func applySource(to owner: any NativeMacFrameDriverOwner) {
      resumeWakeCountdown()
      if source.drawsOnDisplayRefresh || refinementWantsDisplayFrames(owner) {
        displayFrames.start(onRefresh: onRefresh)
      } else {
        displayFrames.stop()
      }
    }

    /// Whether display refreshes will paint an owed refinement pass: in a visible window they run
    /// while the player is shown and resume when it is shown again, the app is active again or
    /// Reduce Motion goes off, until the driver stops.
    var refinementRefreshesWillCome: Bool { !isStopped && owner?.window?.isVisible == true }

    /// Whether refinement is paused: the app is inactive or Reduce Motion is on. A shown player's
    /// paint then runs a captured frame's passes, and owed passes get no display refreshes.
    var refinementIsPaused: Bool { !applicationIsActive() || reduceMotionIsOn() }

    /// Whether display refreshes run for an owed pass: the player is in a window, not hidden, and
    /// no pause has settled; a layout (a resize) still refines while paused.
    private func refinementWantsDisplayFrames(_ owner: any NativeMacFrameDriverOwner) -> Bool {
      owner.refinementPassIsOwed && owner.window != nil && !owner.isHiddenOrHasHiddenAncestor
        && !source.pauseHasPainted
    }

    /// Paints a pause's owed passes once the player is shown, so they settle within a captured
    /// frame's passes instead of half-way, drawing a zero wake due first; then the pause holds.
    private func settleForPause(_ owner: any NativeMacFrameDriverOwner) {
      guard case .pauseSettling(let timedWake) = source, owner.isShown else { return }

      source = .pauseHolding(wakeAfter: timedWake)
      if remainingWake == 0, applicationIsActive() {
        drawZeroWakeFrame(owner)
      } else if owner.refinementPassIsOwed {
        owner.paint(animationFrameDueAt: nil)
      }
    }

    /// Draws the zero wake's frame and its layout's passes; the wake that frame asks for holds.
    private func drawZeroWakeFrame(_ owner: any NativeMacFrameDriverOwner) {
      remainingWake = nil
      wakeStartedAt = nil
      owner.drawWakeFrame()
      guard !isStopped else { return }

      owner.paint(animationFrameDueAt: nil)
    }

    /// One refresh paints the animation frame (window and active app, as the base link checked)
    /// and the owed passes together (RemoteComposeView.java:1362-1372 @eea249910d72).
    private func displayDidRefresh(targetTimestamp: TimeInterval) {
      guard let owner else { return stop() }

      // A pass may have made the document animate since the latest update.
      if source != .running(.displayLink) { source = nextSource(of: owner) }
      if source == .pauseDeliveringZeroWake {
        source = .pauseHolding(wakeAfter: nil)
        drawZeroWakeFrame(owner)
        return update()
      }
      let animates =
        source == .running(.displayLink) && owner.window != nil && applicationIsActive()
      guard animates || refinementWantsDisplayFrames(owner) else { return update() }
      // A pause not yet settled keeps the refreshes only until its player is shown.
      guard animates || !refinementIsPaused else {
        settleForPause(owner)
        if source.pauseHasPainted { update() }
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
      guard let delay = source.timedWake else { return }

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
