#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// The document's clock pauses while the app is inactive: no animation frame and no wake draws
  /// until the app is active again, and the wake's countdown resumes where it paused. A refinement
  /// pass's wake may bring the pending wake forward, never postpone it.
  @MainActor @Suite struct NativeAppKitFrameDriverTests {
    nonisolated private static let refreshesPerSecond = ManualDisplayFrames.refreshesPerSecond

    /// When a refinement pass of the frame installs, in refreshes after the frame.
    nonisolated private static let refreshesBeforeThePass = refreshesPerSecond / 4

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
        wakeAfter: Self.wakeAfter(refreshes: Self.refreshesBeforeThePass), isRefinementPass: false)
      host.driver.update()

      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond - 1)
      let framesBeforeTheWakeIsDue = host.drawnFrames
      host.refresh(times: 1)

      #expect(framesBeforeTheWakeIsDue.isEmpty)
      #expect(host.drawnFrames == [.wake])
    }

    /// Wakes, in refreshes, longer than the time left a quarter second into a one-second wake:
    /// the frame's own wake, and one shorter than it by half the time passed.
    nonisolated static let wakesLaterThanTheTimeLeft = [
      refreshesPerSecond, refreshesPerSecond - refreshesBeforeThePass / 2,
    ]

    /// A refinement pass that asks, a quarter second after the frame, for a wake later than the
    /// time left leaves the wake due one second after the frame.
    @Test(arguments: wakesLaterThanTheTimeLeft)
    func aRefinementPassAskingForALaterWakeDoesNotPostponeIt(wakeRefreshes: Int) {
      let host = FrameDriverHost(animates: false)
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesBeforeThePass)

      host.driver.frameInstalled(
        wakeAfter: Self.wakeAfter(refreshes: wakeRefreshes), isRefinementPass: true)
      host.refresh(times: Self.refreshesPerSecond - Self.refreshesBeforeThePass - 1)
      let framesBeforeTheWakeIsDue = host.drawnFrames
      host.refresh(times: 1)

      #expect(framesBeforeTheWakeIsDue.isEmpty)
      #expect(host.drawnFrames == [.wake])
    }

    /// A refinement pass that asks for an earlier wake than the one pending brings it forward,
    /// with no further update of the driver.
    @Test func aRefinementPassAskingForAnEarlierWakeBringsItForward() {
      let host = FrameDriverHost(animates: false)
      let earlierWakeRefreshes = Self.refreshesBeforeThePass
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesBeforeThePass)

      host.driver.frameInstalled(
        wakeAfter: Self.wakeAfter(refreshes: earlierWakeRefreshes), isRefinementPass: true)
      host.refresh(times: earlierWakeRefreshes - 1)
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
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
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
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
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

    /// A player out of its window draws no frame, and draws again once back and updated: the
    /// base player's frames needed a window (NativeAppKitPlayer.swift:2259 @da02bd517).
    @Test func anAnimatedDocumentDrawsNoFrameOutOfItsWindow() {
      let host = FrameDriverHost(animates: true)
      host.driver.update()

      host.leaveWindow()
      host.refresh(times: Self.refreshesPerSecond)
      let framesOutOfTheWindow = host.drawnFrames
      host.returnToWindow()
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)

      #expect(framesOutOfTheWindow.isEmpty)
      #expect(host.drawnFrames == Array(repeating: .animation, count: Self.refreshesPerSecond))
    }

    /// Each animation frame reads whether the player animates once, as the base player resolved its
    /// frames once per installed frame (updateFrameDriver, NativeAppKitPlayer.swift:2249) and its
    /// display link checked only window and activity before drawing (:2310-2313 @da02bd517).
    @Test func eachAnimationFrameReadsWhetherThePlayerAnimatesOnce() {
      let host = FrameDriverHost(animates: true)
      host.driver.update()
      let readsBeforeTheFrames = host.animationReads

      host.refresh(times: Self.refreshesPerSecond)

      #expect(host.drawnFrames.count == Self.refreshesPerSecond)
      #expect(host.animationReads - readsBeforeTheFrames == Self.refreshesPerSecond)
    }

    /// Reduce Motion turned on while the document animates stops its frames, as the base player
    /// re-resolved its frames on the change (NativeAppKitPlayer.swift:2369-2375 @da02bd517).
    @Test func reduceMotionTurnedOnWhileAnimatingStopsTheFrames() {
      let host = FrameDriverHost(animates: true)
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)

      host.isReduceMotionOn = true
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)

      #expect(host.drawnFrames == Array(repeating: .animation, count: Self.refreshesPerSecond))
      #expect(!host.displayIsRunning)
    }

    /// Wakes already due: the base player drew them on the next display refresh
    /// (NativeAppKitPlayer.swift:103 @da02bd517).
    nonisolated static let wakesAlreadyDue: [TimeInterval] = [0, -1]

    @Test(arguments: wakesAlreadyDue)
    func aWakeAlreadyDueDrawsOnTheNextRefresh(wakeAfter: TimeInterval) {
      let host = FrameDriverHost(animates: false)
      host.driver.frameInstalled(wakeAfter: wakeAfter, isRefinementPass: false)
      host.driver.update()

      host.refresh(times: 1)
      let framesAtTheNextRefresh = host.drawnFrames
      host.refresh(times: Self.refreshesPerSecond)

      #expect(framesAtTheNextRefresh == [.animation])
      #expect(host.drawnFrames == [.animation])
    }

    /// A pass's frame can start an animation with no update; the next refresh draws it and the
    /// passes, as AndroidX paints both (RemoteComposeView.java:1362-1372 @eea249910d72).
    @Test func aRefreshWhileAPassIsOwedDrawsTheAnimationFrameAndThePasses() {
      let host = FrameDriverHost(animates: false)
      host.refinementPassIsOwed = true
      host.driver.update()

      host.animates = true
      host.refresh(times: 1)

      #expect(host.drawnFrames == [.animation, .refinementPasses])
    }

    /// A failed frame stops the frames, as on the base player (NativeAppKitPlayer.swift:2318-2320
    /// @da02bd517), and later updates keep them stopped: each new frame would fail again.
    @Test func aFailedFrameStopsTheFramesForGood() {
      let host = FrameDriverHost(animates: true)
      host.driver.update()
      host.refresh(times: 1)

      host.failEveryFrame()
      host.refresh(times: 1)
      host.driver.update()
      let runsAfterAnUpdate = host.displayIsRunning
      host.refresh(times: Self.refreshesPerSecond)

      #expect(!runsAfterAnUpdate)
      #expect(host.drawnFrames == [.animation])
      #expect(!host.displayIsRunning)
    }

    /// A wake the clock posted before a failed frame stopped the driver draws nothing.
    @Test func aWakePostedBeforeAStopDrawsNothing() {
      let host = FrameDriverHost(animates: false)
      host.isActive = true
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()

      host.driver.stop()
      host.runTheFirstScheduledWakeCallback()

      #expect(host.drawnFrames.isEmpty)
    }

    /// A wake the clock posted before a new frame's wake replaced it draws nothing.
    @Test func aWakePostedBeforeANewFrameDrawsNothing() {
      let host = FrameDriverHost(animates: false)
      host.isActive = true
      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()

      host.driver.frameInstalled(wakeAfter: 1, isRefinementPass: false)
      host.driver.update()
      host.runTheFirstScheduledWakeCallback()

      #expect(host.drawnFrames.isEmpty)
    }

    /// A document asking for a zero wake on every frame draws one wake frame once Reduce Motion
    /// pauses it, then nothing until Reduce Motion goes off.
    @Test func aPerFrameZeroWakeDrawsOneFrameWhenReduceMotionTurnsOn() {
      let host = FrameDriverHost(animates: false)
      host.showWindow()
      host.wakeAfterEachFrame = 0
      host.driver.frameInstalled(wakeAfter: 0, isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)

      host.isReduceMotionOn = true
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)
      let framesWhilePaused = host.drawnFrames.dropFirst(Self.refreshesPerSecond)
      host.isReduceMotionOn = false
      host.driver.update()
      host.refresh(times: 1)

      #expect(Array(framesWhilePaused) == [.wake])
      #expect(host.drawnFrames.last == .animation)
    }

    /// A zero wake a refinement pass asks for after the pause painted draws once at the next
    /// refresh; the same wake its frame asks for again waits for the pause to end.
    @Test func aPausedPassZeroWakeDrawsOnceAtTheNextRefresh() {
      let host = FrameDriverHost(animates: false, reduceMotionIsOn: true)
      host.showWindow()
      host.wakeAfterEachFrame = 0
      host.driver.update()

      host.driver.frameInstalled(wakeAfter: 0, isRefinementPass: true)
      let refreshesRunForTheWake = host.displayIsRunning
      host.refresh(times: Self.refreshesPerSecond)
      host.driver.frameInstalled(wakeAfter: 0, isRefinementPass: true)
      host.refresh(times: Self.refreshesPerSecond)

      #expect(refreshesRunForTheWake)
      #expect(host.drawnFrames == [.wake])
      #expect(!host.displayIsRunning)
    }

    /// A paused zero wake whose player leaves its window before the refresh draws nothing there
    /// and waits, held, until the pause ends.
    @Test func aPausedZeroWakeWaitsWhileItsPlayerIsOutOfItsWindow() {
      let host = FrameDriverHost(animates: false, reduceMotionIsOn: true)
      host.showWindow()
      host.driver.update()
      host.driver.frameInstalled(wakeAfter: 0, isRefinementPass: true)

      host.leaveWindow()
      host.driver.update()
      host.returnToWindow()
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)
      let framesWhilePaused = host.drawnFrames
      host.isReduceMotionOn = false
      host.driver.update()
      host.refresh(times: 1)

      #expect(framesWhilePaused.isEmpty)
      #expect(host.drawnFrames == [.animation])
    }

    /// A timed wake still fires while the pause holds, when it is due.
    @Test func aTimedWakeFiresWhileThePauseHolds() {
      let host = FrameDriverHost(animates: false, reduceMotionIsOn: true)
      host.showWindow()
      host.driver.update()

      host.driver.frameInstalled(
        wakeAfter: Self.wakeAfter(refreshes: Self.refreshesBeforeThePass), isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesBeforeThePass - 1)
      let framesBeforeTheWakeIsDue = host.drawnFrames
      host.refresh(times: 1)

      #expect(framesBeforeTheWakeIsDue.isEmpty)
      #expect(host.drawnFrames == [.wake])
    }

    /// A timed wake that came due but whose posted callback has not run when an update comes still
    /// draws one frame, paused or not.
    @Test(arguments: [false, true])
    func aDueTimedWakeAnUpdateOvertakesStillDraws(reduceMotionIsOn: Bool) {
      let host = FrameDriverHost(animates: false, reduceMotionIsOn: reduceMotionIsOn)
      host.showWindow()
      host.driver.update()
      host.driver.frameInstalled(
        wakeAfter: Self.wakeAfter(refreshes: Self.refreshesBeforeThePass), isRefinementPass: false)
      host.driver.update()
      host.postDueWakes()
      host.refresh(times: Self.refreshesBeforeThePass)

      host.driver.update()
      host.runPostedWakes()
      host.refresh(times: Self.refreshesPerSecond)

      #expect(host.drawnFrames.count == 1)
    }

    /// A zero wake pending while an inactive app pauses a shown player draws nothing until the
    /// app is active again, then draws on the next refresh.
    @Test func aZeroWakeWaitsForAnInactiveAppToBecomeActive() {
      let host = FrameDriverHost(animates: false)
      host.showWindow()
      host.isActive = false
      host.driver.frameInstalled(wakeAfter: 0, isRefinementPass: false)
      host.driver.update()
      host.refresh(times: Self.refreshesPerSecond)
      let framesWhileInactive = host.drawnFrames

      host.isActive = true
      host.driver.update()
      host.refresh(times: 1)

      #expect(framesWhileInactive.isEmpty)
      #expect(host.drawnFrames == [.animation])
    }

    /// A released player stops its display at the next refresh, as the base player's link target
    /// invalidated its link once its owner was gone (NativeAppKitPlayer.swift:2405-2408
    /// @da02bd517).
    @Test func aReleasedPlayerStopsTheDisplay() throws {
      let host = FrameDriverHost(animates: true)
      host.driver.update()

      try #require(host.releasePlayer())
      host.refresh(times: 1)

      #expect(host.drawnFrames.isEmpty)
      #expect(!host.displayIsRunning)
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

  /// A frame driver pacing a stand-in player in a window shown only when a test asks, on a display
  /// and wake clock the test refreshes by hand, in an app whose activity and Reduce Motion setting the
  /// test sets.
  @MainActor final class FrameDriverHost {
    enum DrawnFrame: Equatable { case animation, wake, refinementPasses }

    /// The frames a player drew, kept when the player is released, and how often the driver read
    /// whether the player animates (a walk of the component tree in the AppKit player).
    final class DrawnFrameLog {
      var frames: [DrawnFrame] = []
      var animationReads = 0
    }

    /// A player that records what it is asked to draw; each frame it draws asks for
    /// `wakeAfterEachFrame`. A frame it fails to draw stops the driver and installs nothing, as the
    /// AppKit player does.
    final class Player: NSView, NativeMacFrameDriverOwner {
      var animates: Bool
      var refinementPassIsOwed = false
      var wakeAfterEachFrame: TimeInterval?
      weak var driver: NativeMacFrameDriver?
      private let log: DrawnFrameLog
      var failsFrames = false

      var needsContinuousFrames: Bool {
        log.animationReads += 1
        return animates
      }

      init(animates: Bool, log: DrawnFrameLog) {
        self.animates = animates
        self.log = log
        super.init(frame: .zero)
      }

      @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

      func paint(animationFrameDueAt targetTimestamp: TimeInterval?) {
        if targetTimestamp != nil { draw(.animation) }
        if refinementPassIsOwed { log.frames.append(.refinementPasses) }
      }

      func drawWakeFrame() { draw(.wake) }

      private func draw(_ frame: DrawnFrame) {
        guard !failsFrames else { return driver?.stop() ?? () }

        log.frames.append(frame)
        driver?.frameInstalled(wakeAfter: wakeAfterEachFrame, isRefinementPass: false)
        driver?.update()
      }
    }

    /// The machine state the driver reads: app activity and the Reduce Motion setting.
    private final class Machine {
      var isActive = true
      var isReduceMotionOn = false
    }

    /// Where a shown window sits: off screen, so no test takes the user's focus.
    private static let offscreenOrigin = NSPoint(x: -10_000, y: -10_000)

    let driver: NativeMacFrameDriver
    private let frames = ManualDisplayFrames()
    private let machine = Machine()
    private let log = DrawnFrameLog()
    private var player: Player?
    private let window = NSWindow(
      contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)

    /// Whether the driver sees its app as active; a test process never is.
    var isActive: Bool {
      get { machine.isActive }
      set { machine.isActive = newValue }
    }

    /// Whether the driver sees Reduce Motion on, never the test machine's setting.
    var isReduceMotionOn: Bool {
      get { machine.isReduceMotionOn }
      set { machine.isReduceMotionOn = newValue }
    }

    var drawnFrames: [DrawnFrame] { log.frames }

    /// How often the driver has read whether the player animates.
    var animationReads: Int { log.animationReads }

    /// Whether the driver has the display refreshing.
    var displayIsRunning: Bool { frames.isRunning }

    /// A driver for a player that `animates` or not, on a machine whose Reduce Motion setting is
    /// `reduceMotionIsOn`.
    init(animates: Bool, reduceMotionIsOn: Bool = false) {
      let machine = machine
      machine.isReduceMotionOn = reduceMotionIsOn
      driver = NativeMacFrameDriver(
        displayFrames: frames, wakeClock: frames, applicationIsActive: { machine.isActive },
        reduceMotionIsOn: { machine.isReduceMotionOn })
      let player = Player(animates: animates, log: log)
      self.player = player
      window.isReleasedWhenClosed = false
      window.contentView = NSView()
      // AppKit autoreleases a view it moves into a window; drained here, so a release frees it.
      autoreleasepool { window.contentView?.addSubview(player) }
      player.driver = driver
      driver.owner = player
    }

    func refresh(times count: Int) {
      for _ in 0..<count { frames.refresh() }
    }

    func leaveWindow() { player?.removeFromSuperview() }

    func returnToWindow() {
      if let player { window.contentView?.addSubview(player) }
    }

    /// Whether the player's document animates; a change reaches the driver only through its reads.
    var animates: Bool {
      get { player?.animates ?? false }
      set { player?.animates = newValue }
    }

    /// Whether the player owes a refinement pass, as its latest pass left it.
    var refinementPassIsOwed: Bool {
      get { player?.refinementPassIsOwed ?? false }
      set { player?.refinementPassIsOwed = newValue }
    }

    /// The wake each frame the player draws asks for.
    var wakeAfterEachFrame: TimeInterval? {
      get { player?.wakeAfterEachFrame }
      set { player?.wakeAfterEachFrame = newValue }
    }

    /// Orders the window in, off screen and never key, so the player is shown.
    func showWindow() {
      window.setFrameOrigin(Self.offscreenOrigin)
      window.orderFrontRegardless()
    }

    /// Holds each wake that comes due until `runPostedWakes()`, as the main queue holds a post.
    func postDueWakes() { frames.postsDueWakes = true }

    func runPostedWakes() { frames.runPostedWakes() }

    /// The player fails every frame it is asked to draw from now on.
    func failEveryFrame() { player?.failsFrames = true }

    /// Runs the first wake callback the driver scheduled, cancelled or not.
    func runTheFirstScheduledWakeCallback() { frames.scheduledWakeCallbacks.first?() }

    /// Takes the player out of its window and drops the last reference to it; returns whether it
    /// was deallocated.
    func releasePlayer() -> Bool {
      weak var released: Player?
      autoreleasepool {
        released = player
        player?.removeFromSuperview()
        player = nil
      }
      return released == nil
    }
  }
#endif
