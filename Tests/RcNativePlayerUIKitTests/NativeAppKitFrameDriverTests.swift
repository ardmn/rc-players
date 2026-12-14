#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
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
  }

  /// A frame driver pacing a stand-in player in a window that is never shown, on a display and
  /// wake clock the test refreshes by hand, in an app whose activity the test sets.
  @MainActor final class FrameDriverHost {
    enum DrawnFrame: Equatable { case animation, wake }

    /// A player that records what it is asked to draw; each frame it draws asks for no wake.
    final class Player: NSView, NativeMacFrameDriverOwner {
      let needsContinuousFrames: Bool
      let refinementPassIsOwed = false
      weak var driver: NativeMacFrameDriver?
      private(set) var drawnFrames: [DrawnFrame] = []

      init(animates: Bool) {
        needsContinuousFrames = animates
        super.init(frame: .zero)
      }

      @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

      func drawAnimationFrame(dueAt targetTimestamp: TimeInterval) { draw(.animation) }

      func runOwedRefinementPass() {}

      func drawWakeFrame() { draw(.wake) }

      private func draw(_ frame: DrawnFrame) {
        drawnFrames.append(frame)
        driver?.frameInstalled(wakeAfter: nil, isRefinementPass: false)
        driver?.update()
      }
    }

    private final class AppActivity { var isActive = true }

    let driver: NativeMacFrameDriver
    private let frames = ManualDisplayFrames(passesPerFrame: 1)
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
#endif
