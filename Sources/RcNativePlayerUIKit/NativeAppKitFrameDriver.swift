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
  /// refinement pass is owed, at the document's wake otherwise. Animation and the wake pause while
  /// the app is inactive or the player is out of a window, as the document's clock does; an owed
  /// refinement pass runs whenever the player is shown.
  @MainActor final class NativeMacFrameDriver {
    /// The display whose refreshes pace animation frames and owed refinement passes.
    let displayFrames: any NativeMacDisplayFrames
    private let wakeClock: any NativeMacWakeClock
    private let applicationIsActive: @MainActor () -> Bool
    weak var owner: (any NativeMacFrameDriverOwner)?
    /// The time left until the document's wake, counted down on `wakeClock` from `wakeStartedAt`.
    private var remainingWake: TimeInterval?
    private var wakeStartedAt: TimeInterval?

    init(
      displayFrames: any NativeMacDisplayFrames,
      wakeClock: any NativeMacWakeClock = NativeMacUptimeWakeClock(),
      applicationIsActive: @escaping @MainActor () -> Bool = { NSApplication.shared.isActive }
    ) {
      self.displayFrames = displayFrames
      self.wakeClock = wakeClock
      self.applicationIsActive = applicationIsActive
    }

    /// Whether the app is active; the document's clock runs only while it is.
    var isApplicationActive: Bool { applicationIsActive() }

    /// Starts the countdown of a new frame's wake, `delay` seconds (nil: none), at the next `update`.
    func armWake(after delay: TimeInterval?) {
      remainingWake = delay
      wakeStartedAt = nil
    }

    /// Starts or stops the display refreshes and the wake for the owner's current state.
    func update() {
      pauseWakeCountdown()
      wakeClock.cancelWake()
      guard let owner else { return stop() }

      let mode = animationMode(of: owner)
      if case .wake(let delay) = mode {
        wakeStartedAt = wakeClock.time
        wakeClock.scheduleWake(after: max(delay, 0)) { [weak self] in self?.wakeDidFire() }
      }
      if mode == .displayLink || refinementWantsDisplayFrames(owner) {
        displayFrames.start { [weak self] targetTime in
          self?.displayDidRefresh(targetTimestamp: targetTime)
        }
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
        reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Whether display refreshes run an owed refinement pass: while the player is shown, and while
    /// its window is ordered out, whose display link pauses on its own until it is ordered in.
    private func refinementWantsDisplayFrames(_ owner: any NativeMacFrameDriverOwner) -> Bool {
      owner.refinementPassIsOwed && (owner.isShown || owner.window?.isVisible == false)
    }

    /// One display refresh: an animation frame, or else the owed refinement pass of a shown player.
    /// A refresh that finds neither stops the refreshes.
    private func displayDidRefresh(targetTimestamp: TimeInterval) {
      guard let owner else { return stop() }

      if animationMode(of: owner) == .displayLink {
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

    private func pauseWakeCountdown() {
      guard let wakeStartedAt, let remainingWake else { return }
      self.remainingWake = max(remainingWake - max(wakeClock.time - wakeStartedAt, 0), 0)
      self.wakeStartedAt = nil
    }
  }
#endif
