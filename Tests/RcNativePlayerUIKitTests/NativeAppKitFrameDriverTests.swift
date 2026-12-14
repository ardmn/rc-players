#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// The document's clock pauses while the app is inactive: no animation frame and no wake draws
  /// until the app is active again, and the wake's countdown resumes where it paused.
  @MainActor @Suite struct NativeAppKitFrameDriverTests {
    private static let refreshesPerSecond = ManualDisplayFrames.refreshesPerSecond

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
      host.driver.armWake(after: 1)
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
      host.driver.armWake(after: 1)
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
        driver?.armWake(after: nil)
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

    init(animates: Bool) {
      let activity = activity
      driver = NativeMacFrameDriver(
        displayFrames: frames, wakeClock: frames, applicationIsActive: { activity.isActive })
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
