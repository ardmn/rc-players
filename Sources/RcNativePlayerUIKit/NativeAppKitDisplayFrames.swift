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
    /// The refresh rate of the timer before macOS 14.
    private static let fallbackRefreshesPerSecond = 60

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

  extension NSView {
    /// Whether the view is drawn: its window is ordered in and neither it nor an ancestor is hidden.
    var isShown: Bool { window?.isVisible == true && !isHiddenOrHasHiddenAncestor }
  }
#endif
