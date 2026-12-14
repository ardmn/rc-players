#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import QuartzCore

  /// What paces the AppKit player's frames: one callback per display refresh while started.
  @MainActor protocol NativeMacDisplayFrames: AnyObject {
    /// Starts calling `onRefresh` once per display refresh with the time its frame is due: the
    /// link's target time, or the timer's fire time before macOS 14. A call while started keeps
    /// the running refreshes.
    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void)
    /// Stops the callbacks; the player is idle.
    func stop()
    /// When the frame drawn now is due on screen: the display link's target timestamp, never before
    /// now.
    var frameDeadline: TimeInterval { get }
    /// The current time on the clock of `frameDeadline`.
    func now() -> TimeInterval
    /// Whether a frame's refinement passes together spend at most `maximumFrameWork`: true for a
    /// capture; a live player checks each pass on its own, as the base player did.
    var refinementSharesFrameWork: Bool { get }
  }

  /// The display of `view`: its `NSView.displayLink` on macOS 14 and later, a repeating timer at
  /// the fallback rate before.
  /// Both run in every run-loop mode, so a drag or a menu does not stall them.
  @MainActor
  final class NativeMacViewDisplayFrames: NSObject, NativeMacDisplayFrames {
    /// The view whose display paces the refreshes.
    weak var view: NSView?
    /// The `CADisplayLink`, typed loosely because the class exists from macOS 14.
    private var link: AnyObject?
    private var timer: Timer?
    private var onRefresh: (@MainActor (TimeInterval) -> Void)?
    /// The refresh rate of a window off every screen or not shown, and of the timer before macOS 14.
    private static let fallbackRefreshesPerSecond = 60
    let refinementSharesFrameWork = false

    var frameDeadline: TimeInterval {
      let now = now()
      let shownWindow = view.flatMap { $0.isShown ? $0.window : nil }
      if shownWindow != nil, #available(macOS 14.0, *), let link = link as? CADisplayLink,
        link.targetTimestamp > now
      {
        return link.targetTimestamp
      }
      // No link runs, or it has not fired since it started or resumed (its target is 0 or past):
      // the frame is due one refresh interval from now.
      return now
        + Self.refreshInterval(refreshesPerSecond: shownWindow?.screen?.maximumFramesPerSecond)
    }

    /// The time between two refreshes of a screen that refreshes `refreshesPerSecond` times a
    /// second, or of the fallback rate when there is no screen or its rate is not positive.
    static func refreshInterval(refreshesPerSecond: Int?) -> TimeInterval {
      let screenRate = refreshesPerSecond.flatMap { $0 > 0 ? $0 : nil }
      return 1 / TimeInterval(screenRate ?? fallbackRefreshesPerSecond)
    }

    func now() -> TimeInterval { CACurrentMediaTime() }

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {
      self.onRefresh = onRefresh
      guard link == nil, timer == nil, let view else { return }

      if #available(macOS 14.0, *) {
        let link = view.displayLink(target: self, selector: #selector(fire(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
      } else {
        timer = Self.fallbackRefreshTimer(refreshing: self)
      }
    }

    /// A timer on the main run loop that refreshes `frames` at the fallback rate, and invalidates
    /// itself once they are gone.
    static func fallbackRefreshTimer(refreshing frames: NativeMacViewDisplayFrames) -> Timer {
      let timer = Timer(
        timeInterval: 1 / TimeInterval(fallbackRefreshesPerSecond), repeats: true
      ) { [weak frames] timer in
        guard frames != nil else { return timer.invalidate() }
        // The block is a nonisolated `@Sendable` closure, so it hops to the main queue.
        DispatchQueue.main.async { [weak frames] in
          frames?.refresh(at: ProcessInfo.processInfo.systemUptime)
        }
      }
      RunLoop.main.add(timer, forMode: .common)
      return timer
    }

    func stop() {
      if #available(macOS 14.0, *) { (link as? CADisplayLink)?.invalidate() }
      link = nil
      timer?.invalidate()
      timer = nil
      onRefresh = nil
    }

    @available(macOS 14.0, *)
    @objc private func fire(_ link: CADisplayLink) { refresh(at: link.targetTimestamp) }

    private func refresh(at targetTime: TimeInterval) {
      // The link retains this target, not the view. A view released without stopping it (off the
      // main thread, where its `deinit` cannot) is noticed here, and the refreshes stop.
      guard view != nil, let onRefresh else {
        stop()
        return
      }
      onRefresh(targetTime)
    }
  }

  /// Where a view sits for display refreshes, which decides who takes a refinement pass a frame
  /// leaves owed.
  enum NativeMacRefreshPlacement {
    /// Outside any window: no refresh ever comes.
    case outsideAnyWindow
    /// In a window ordered out: its display refreshes pause until the window is ordered in.
    case orderedOut
    /// Hidden, or under a hidden ancestor, in an ordered-in window.
    case hidden
    /// Drawn: its window is ordered in and neither it nor an ancestor is hidden.
    case shown

    /// Whether the view's layouts take an owed pass, because no refresh can reach it now.
    var layoutTakesOwedPass: Bool { self == .outsideAnyWindow || self == .orderedOut }

    /// Whether display refreshes keep running for an owed pass: they take it while the view is
    /// shown, and resume by themselves once an ordered-out window is ordered in.
    var refreshesWaitForOwedPass: Bool { self == .shown || self == .orderedOut }
  }

  extension NSView {
    /// Where the view sits for display refreshes.
    var refreshPlacement: NativeMacRefreshPlacement {
      guard let window else { return .outsideAnyWindow }
      guard window.isVisible else { return .orderedOut }

      return isHiddenOrHasHiddenAncestor ? .hidden : .shown
    }

    /// Whether the view is drawn: its window is ordered in and neither it nor an ancestor is hidden.
    var isShown: Bool { refreshPlacement == .shown }
  }

  /// The display of a capture: it never refreshes and its frame is never due, so a layout refines
  /// until the geometry settles or repeats or the budget refuses a pass, its passes together within
  /// the frame-work limit, whatever the machine's speed.
  @MainActor
  final class NativeMacCaptureFrames: NativeMacDisplayFrames {
    let frameDeadline = TimeInterval.infinity
    let refinementSharesFrameWork = true

    func now() -> TimeInterval { 0 }

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {}

    func stop() {}
  }
#endif
