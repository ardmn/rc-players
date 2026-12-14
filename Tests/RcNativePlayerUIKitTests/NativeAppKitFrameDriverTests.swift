#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// The document's clock pauses while the app is inactive: no animation frame and no wake draws
  /// until the app is active again, and the wake's countdown resumes where it paused.
  @MainActor @Suite struct NativeAppKitFrameDriverTests {
    nonisolated private static let refreshesPerSecond = ManualDisplayFrames.refreshesPerSecond

    /// A wake shorter than one second, in refreshes.
    nonisolated private static let refreshesBeforeTheEarlierWake = refreshesPerSecond / 4

    /// The wake, in seconds, that is due `refreshes` refreshes from now.
    private static func wakeAfter(refreshes: Int) -> TimeInterval {
      TimeInterval(refreshes) / TimeInterval(refreshesPerSecond)
    }

    /// An animated document draws on every refresh while Reduce Motion is off, and not at all
    /// while it is on, whatever the test machine's own setting.
    @Test(arguments: [false, true])
    func anAnimatedDocumentDrawsOnRefreshesOnlyWithReduceMotionOff(reduceMotionIsOn: Bool) {
      let host = FrameDriverHost(animates: true, reduceMotionIsOn: reduceMotionIsOn)
      host.driver.update()

      host.refresh(times: Self.refreshesPerSecond)

      let expectedFrames = reduceMotionIsOn ? 0 : Self.refreshesPerSecond
      #expect(host.drawnFrames == Array(repeating: .animation, count: expectedFrames))
    }

    /// A new frame resolves a later instant, so its wake replaces the pending one, even a later
    /// wake, as the base player re-arms the wake on each new frame.
    @Test func aNewFramesWakeReplacesThePendingOne() {
      let host = FrameDriverHost(animates: false)
      host.driver.frameInstalled(
        wakeAfter: Self.wakeAfter(refreshes: Self.refreshesBeforeTheEarlierWake))
      host.driver.update()

      host.driver.frameInstalled(wakeAfter: 1)
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond - 1)
      let framesBeforeTheWakeIsDue = host.drawnFrames
      host.refresh(times: 1)

      #expect(framesBeforeTheWakeIsDue.isEmpty)
      #expect(host.drawnFrames == [.wake])
    }

    @Test func anAnimatedDocumentDrawsNoFrameWhileTheAppIsInactive() {
      let host = FrameDriverHost(animates: true)
      host.isActive = false
      host.driver.update()

      host.refresh(times: Self.refreshesPerSecond)
      let framesWhileInactive = host.drawnFrames
      host.isActive = true
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)

      #expect(framesWhileInactive.isEmpty)
      #expect(host.drawnFrames == Array(repeating: .animation, count: Self.refreshesPerSecond))
    }

    @Test func aWakeThatComesDueAfterTheAppResignedDrawsOnlyOnceItIsActive() {
      let host = FrameDriverHost(animates: false)
      host.driver.frameInstalled(wakeAfter: 1)
      host.driver.update()
      // The app resigns before its notification reaches the player.
      host.isActive = false

      host.refresh(times: Self.refreshesPerSecond)
      let framesWhileInactive = host.drawnFrames
      host.isActive = true
      host.driver.update()
      host.refresh(times: 1)

      #expect(framesWhileInactive.isEmpty)
      #expect(host.drawnFrames.count == 1)
    }

    @Test func aWakeCountdownPausesWhileTheAppIsInactive() {
      let host = FrameDriverHost(animates: false)
      let refreshesBeforeResigning = Self.refreshesPerSecond / 2
      host.driver.frameInstalled(wakeAfter: 1)
      host.driver.update()
      host.refresh(times: refreshesBeforeResigning)

      host.isActive = false
      host.driver.update()
      host.refresh(times: 2 * Self.refreshesPerSecond)
      host.isActive = true
      host.driver.update()
      let refreshesLeft = Self.refreshesPerSecond - refreshesBeforeResigning
      host.refresh(times: refreshesLeft - 1)
      let framesBeforeTheRemainder = host.drawnFrames
      host.refresh(times: 1)

      #expect(framesBeforeTheRemainder.isEmpty)
      #expect(host.drawnFrames == [.wake])
    }
  }

  /// The display of a view: its refreshes stop once the view is gone.
  @MainActor @Suite struct NativeAppKitDisplayFramesTests {
    /// Fallback-timer refreshes of the display whose view stays, before the test looks.
    private static let refreshesOfTheKeptView = 3
    /// The longest the test waits for those refreshes.
    private static let refreshDeadline: TimeInterval = 5

    /// A display whose view is gone stops at a refresh, without a callback even once a view
    /// returns, as the base player's link target did (NativeAppKitPlayer.swift:2405-2408 @da02bd517).
    @Test func aDisplayWhoseViewIsGoneStopsWithoutACallback() async throws {
      let keptView = NSView()
      let keptFrames = NativeMacViewDisplayFrames()
      let goneFrames = NativeMacViewDisplayFrames()
      var keptCallbacks = 0
      var goneCallbacks = 0
      // Started before a view is set, so no display link runs: only the timers refresh them.
      keptFrames.start { _ in keptCallbacks += 1 }
      goneFrames.start { _ in goneCallbacks += 1 }
      keptFrames.view = keptView
      let timers = [keptFrames, goneFrames].map {
        NativeMacViewDisplayFrames.fallbackRefreshTimer(refreshing: $0)
      }
      defer {
        for timer in timers { timer.invalidate() }
      }

      try await waitForKeptRefreshes(
        Self.refreshesOfTheKeptView, timer: timers[0], callbacks: { keptCallbacks })
      let returningView = NSView()
      goneFrames.view = returningView
      try await waitForKeptRefreshes(
        2 * Self.refreshesOfTheKeptView, timer: timers[0], callbacks: { keptCallbacks })

      #expect(goneCallbacks == 0)
    }

    /// Runs the main run loop until the kept display has had `count` callbacks. The timers fire on
    /// the run loop and hop to the main queue, which runs between turns; both fire at one rate.
    private func waitForKeptRefreshes(
      _ count: Int, timer: Timer, callbacks: @escaping () -> Int
    ) async throws {
      try await waitUntil("the kept view's display refreshes", within: Self.refreshDeadline) {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: timer.timeInterval))
        return callbacks() >= count
      }
    }
  }

  /// A frame driver pacing a stand-in player in a window that is never shown, on a display and
  /// wake clock the test refreshes by hand, in an app whose activity the test sets.
  @MainActor final class FrameDriverHost {
    enum DrawnFrame: Equatable { case animation, wake }

    /// A player that records what it is asked to draw; each frame it draws asks for no wake.
    final class Player: NSView, NativeMacFrameDriverOwner {
      let needsContinuousFrames: Bool
      weak var driver: NativeMacFrameDriver?
      private(set) var drawnFrames: [DrawnFrame] = []

      init(animates: Bool) {
        needsContinuousFrames = animates
        super.init(frame: .zero)
      }

      @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

      func drawAnimationFrame(dueAt targetTimestamp: TimeInterval) { draw(.animation) }

      func drawWakeFrame() { draw(.wake) }

      private func draw(_ frame: DrawnFrame) {
        drawnFrames.append(frame)
        driver?.frameInstalled(wakeAfter: nil)
        driver?.update()
      }
    }

    private final class AppActivity { var isActive = true }

    let driver: NativeMacFrameDriver
    private let frames = ManualDisplayFrames()
    private let activity = AppActivity()
    private let player: Player
    private let window = NSWindow(
      contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)

    /// Whether the driver sees its app as active; a test process never is.
    var isActive: Bool {
      get { activity.isActive }
      set { activity.isActive = newValue }
    }

    var drawnFrames: [DrawnFrame] { player.drawnFrames }

    /// A driver for a player that `animates` or not, on a machine whose Reduce Motion setting is
    /// `reduceMotionIsOn`, never the test machine's.
    init(animates: Bool, reduceMotionIsOn: Bool = false) {
      let activity = activity
      driver = NativeMacFrameDriver(
        displayFrames: frames, wakeClock: frames, applicationIsActive: { activity.isActive },
        reduceMotionIsOn: { reduceMotionIsOn })
      player = Player(animates: animates)
      window.isReleasedWhenClosed = false
      window.contentView = player
      player.driver = driver
      driver.owner = player
    }

    func refresh(times count: Int) {
      for _ in 0..<count { frames.refresh() }
    }
  }

  /// A display the test refreshes by hand: one refresh per `refresh()` while the driver runs it.
  /// It is also the wake clock, which moves only by refreshes, and fires a wake that is due at a
  /// refresh.
  @MainActor final class ManualDisplayFrames: NativeMacDisplayFrames, NativeMacWakeClock {
    /// A refresh rate near the common 60 Hz that is a power of two, so the clock's sums are exact.
    nonisolated static let refreshesPerSecond = 64
    /// The step of each refresh's target time.
    private static let refreshInterval = 1 / TimeInterval(refreshesPerSecond)
    private var onRefresh: (@MainActor (TimeInterval) -> Void)?
    /// When the latest refresh started; the frame drawn now is due one interval later.
    private var refreshTime: TimeInterval = 0
    private var wake: (dueTime: TimeInterval, fire: @MainActor () -> Void)?

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {
      self.onRefresh = onRefresh
    }

    func stop() { onRefresh = nil }

    var time: TimeInterval { refreshTime }

    func scheduleWake(
      after delay: TimeInterval, _ fire: @escaping @MainActor @Sendable () -> Void
    ) {
      wake = (refreshTime + delay, fire)
    }

    func cancelWake() { wake = nil }

    /// Fires the wake if it is due, then delivers one display refresh if the driver is running its
    /// frames.
    func refresh() {
      refreshTime += Self.refreshInterval
      if let wake, wake.dueTime <= refreshTime {
        self.wake = nil
        wake.fire()
      }
      onRefresh?(refreshTime + Self.refreshInterval)
    }
  }
#endif
