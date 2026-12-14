#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import QuartzCore

  /// What paces the AppKit player's frames: one callback per display refresh while started.
  @MainActor protocol NativeMacDisplayFrames: AnyObject {
    /// Starts calling `onRefresh` once per display refresh with the refresh's target time; a call
    /// while started keeps the running refreshes.
    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void)
    /// Stops the callbacks; the player is idle.
    func stop()
    /// When the frame drawn now is due on screen: the display link's target timestamp.
    var frameDeadline: TimeInterval { get }
    /// The current time on the clock of `frameDeadline`.
    func now() -> TimeInterval
  }

  /// The display of `view`: its `NSView.displayLink` on macOS 14 and later, a one-frame timer before.
  /// Both run in every run-loop mode, so a drag or a menu does not stall them.
  @MainActor
  final class NativeMacViewDisplayFrames: NSObject, NativeMacDisplayFrames {
    /// The view whose display paces the refreshes.
    weak var view: NSView?
    /// The `CADisplayLink`, typed loosely because the class exists from macOS 14.
    private var link: AnyObject?
    private var timer: Timer?
    private var onRefresh: (@MainActor (TimeInterval) -> Void)?
    /// The refresh rate of a window off every screen, and of the timer before macOS 14.
    private static let fallbackRefreshesPerSecond = 60
    /// The clock `frameDeadline` is read on.
    private let clock: @MainActor () -> TimeInterval

    /// A display whose deadlines are read on `clock`, the media clock unless a test steps it.
    init(clock: @escaping @MainActor () -> TimeInterval = { CACurrentMediaTime() }) {
      self.clock = clock
    }

    var frameDeadline: TimeInterval {
      // Outside a shown window no display frame is due: a capture refines until the geometry settles.
      guard let window = view?.window, window.isVisible else { return .infinity }
      if #available(macOS 14.0, *), let link = link as? CADisplayLink {
        return link.targetTimestamp
      }
      // No link runs: the next refresh of the view's screen is one refresh interval away.
      let refreshesPerSecond =
        window.screen?.maximumFramesPerSecond ?? Self.fallbackRefreshesPerSecond
      return now() + 1 / TimeInterval(refreshesPerSecond)
    }

    func now() -> TimeInterval { clock() }

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {
      self.onRefresh = onRefresh
      guard link == nil, timer == nil, let view else { return }

      if #available(macOS 14.0, *) {
        let link = view.displayLink(target: self, selector: #selector(fire(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
      } else {
        // The block is a nonisolated `@Sendable` closure, so it hops to the main queue.
        let timer = Timer(
          timeInterval: 1 / TimeInterval(Self.fallbackRefreshesPerSecond), repeats: true
        ) { [weak self] _ in
          DispatchQueue.main.async { [weak self] in
            self?.refresh(at: ProcessInfo.processInfo.systemUptime)
          }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
      }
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
#endif
