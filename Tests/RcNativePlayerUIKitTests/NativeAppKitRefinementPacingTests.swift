#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A frame's first layout refines until a repeat, a refusal or its deadline; the rest of the
  /// passes run one per display refresh (AndroidX CoreDocument.java:2445-2462 @eea249910d72).
  extension NativeAppKitBoundGeometryTests {
    /// Geometry that reaches a fixed width after a known number of changing passes.
    enum SettlingGeometry: CaseIterable {
      case inOnePass, inTwoPasses

      var passes: Int { self == .inOnePass ? 1 : 2 }
    }

    /// Geometry that settles within a frame's deadline is final in its first layout, as the base
    /// player draws it, and nothing waits for a display refresh.
    @Test(arguments: SettlingGeometry.allCases)
    func geometryThatSettlesIsFinalInTheFirstLayoutAndGoesIdle(settling: SettlingGeometry) throws {
      let host = try RefinementHost(.settles(inPasses: settling.passes))

      let firstWidth = try host.boxWidth()
      let refreshesRunAfterTheFirstLayout = host.frames.isRunning
      let laterWidths = try host.displayCycles(RefinementHost.refreshesToSettle)

      #expect(firstWidth == CGFloat(BoundGeometryDocument.limit))
      #expect(!refreshesRunAfterTheFirstLayout)
      #expect(laterWidths.allSatisfy { $0 == firstWidth })
      #expect(host.errors.isEmpty)
    }

    /// The first pass of a layout measures the children as laid out for it: AppKit lays a parent's
    /// children out only after its `layout()`, so geometry that settles in one pass is final after
    /// one pass.
    @Test func aTextSizedBoxIsFinalAfterItsFirstLayoutsOnePass() throws {
      let host = try RefinementHost(data: TextSizedBoxDocument.data(), passesPerFrame: 1)

      let textWidth = try host.width(ofComponent: TextSizedBoxDocument.textID)
      let boxWidth = try host.width(ofComponent: TextSizedBoxDocument.boxID)

      #expect(textWidth > 0)
      #expect(boxWidth == textWidth)
      #expect(host.errors.isEmpty)
    }

    /// Geometry whose passes repeat with a period, never reaching a fixed width.
    enum RepeatingGeometry: CaseIterable {
      case everyTwoPasses, everyThreePasses

      var geometry: BoundGeometryDocument.Geometry {
        self == .everyTwoPasses ? .alternation : .threePassCycle
      }
    }

    /// The passes stop once the measurements repeat, one pass per refresh after the first layout's
    /// deadline, and the width stays on one of the cycle's widths.
    @Test(arguments: RepeatingGeometry.allCases)
    func geometryThatRepeatsStopsAtTheRepeat(repeating: RepeatingGeometry) throws {
      let geometry = repeating.geometry
      let host = try RefinementHost(geometry, passesPerFrame: 1)
      var widths = [try host.boxWidth()]

      widths += try host.displayCycles(RefinementHost.refreshesToSettle)

      for (previous, next) in zip(widths, widths.dropFirst()) {
        #expect([previous, geometry.nextWidth(measuring: previous)].contains(next))
      }
      let settledWidth = try #require(widths.last)
      #expect(Set(widths).count == geometry.period)
      #expect(widths.suffix(RefinementHost.refreshesToSettle / 2).allSatisfy { $0 == settledWidth })
      #expect(!host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// How the player is or is not shown while its geometry refines.
    enum PlayerShowing: CaseIterable {
      case shown, playerHidden, ancestorHidden, windowOrderedOut, appInactive

      /// Whether the player is still drawn: an inactive app's windows are.
      var isShown: Bool { self == .shown || self == .appInactive }
    }

    /// Geometry that never settles takes a frame's worth of passes in the first layout, then grows
    /// one step per display refresh while the player is shown, none while it is not, and one per
    /// refresh again once it is shown.
    @Test(arguments: PlayerShowing.allCases)
    func geometryThatNeverSettlesRefinesOncePerDisplayRefreshOnlyWhileShown(
      showing: PlayerShowing
    ) throws {
      let step = CGFloat(BoundGeometryDocument.step)
      let refreshes = RefinementHost.refreshesPerPhase
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let host = try RefinementHost(geometry)
      let start = try host.boxWidth()
      let shownWidths = try host.displayCycles(refreshes)
      let widthWhenConcealed = try #require(shownWidths.last)

      host.conceal(showing)
      let concealedWidths = try host.displayCycles(refreshes)
      host.reveal(showing)
      let revealedWidths = try host.displayCycles(refreshes)

      // The first layout ran a frame's passes, as many as one pass per frame would take refreshes.
      let onePassPerFrame = try RefinementHost(geometry, passesPerFrame: 1)
      let passesBeyondTheFirst = (start - (try onePassPerFrame.boxWidth())) / step
      #expect(passesBeyondTheFirst == CGFloat(RefinementHost.passesPerFrame - 1))
      #expect(shownWidths == (1...refreshes).map { start + CGFloat($0) * step })
      let refreshesThatRefineWhileConcealed = showing.isShown ? refreshes : 0
      #expect(
        concealedWidths.last
          == widthWhenConcealed + CGFloat(refreshesThatRefineWhileConcealed) * step)
      let widthWhenRevealed = try #require(concealedWidths.last)
      #expect(revealedWidths == (1...refreshes).map { widthWhenRevealed + CGFloat($0) * step })
      #expect(host.errors.isEmpty)
    }

    /// A player hidden in a shown window stops its refreshes at the next one, and its layouts take
    /// no owed pass: the pass waits until the player is shown again.
    @Test(arguments: [PlayerShowing.playerHidden, .ancestorHidden])
    func aHiddenPlayerStopsItsRefreshesAndItsLayoutsTakeNoPass(showing: PlayerShowing) throws {
      let host = try RefinementHost(.growthWithoutLimit)
      try #require(host.frames.isRunning)

      host.conceal(showing)
      let widthWhenHidden = try host.displayCycle()
      let refreshesRunWhileHidden = host.frames.isRunning
      host.player.needsLayout = true
      host.player.layoutSubtreeIfNeeded()

      #expect(!refreshesRunWhileHidden)
      #expect(try host.boxWidth() == widthWhenHidden)
      #expect(host.errors.isEmpty)
    }

    /// A coordinate magnitude limit the never-settling box reaches only after far more passes than
    /// fit in one display frame, so only the budget can end a capture's refinement.
    private static let captureMagnitudeLimit: Double = 5_000

    /// A capture refines to the end: geometry that never settles grows until the budget refuses a
    /// pass, and the capture shows the last good frame, on any machine.
    @Test func aCaptureOfGeometryThatNeverSettlesRefinesUntilTheBudgetRefuses() throws {
      let limits = try RemoteComposeNativeExecutionLimits().copy(
        maximumCoordinateMagnitude: Self.captureMagnitudeLimit)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: BoundGeometryDocument.data(.growthWithoutLimit), executionLimits: limits)

      let box = try #require(frame.tree.first { $0["id"] as? Int == BoundGeometryDocument.boxID })
      let width = try #require(box["width"] as? Double)
      #expect(width <= Self.captureMagnitudeLimit)
      #expect(width > Self.captureMagnitudeLimit - Double(BoundGeometryDocument.step))
    }

    /// Refinement passes a capture's frame-work limit pays for in the frame-work tests.
    private static let passesTheFrameWorkPays = 3

    /// A capture is one frame: its refinement passes together spend at most the frame-work limit,
    /// so geometry that never settles stops after the passes the limit pays for and shows the last
    /// good geometry.
    @Test func aCaptureOfGeometryThatNeverSettlesStopsAtTheFrameWorkLimit() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let limits = try BoundGeometryDocument.limits(
        payingFor: Self.passesTheFrameWorkPays, passesOf: geometry)

      let width = try Self.capturedBoxWidth(geometry, executionLimits: limits)

      #expect(width == geometry.width(afterPasses: Self.passesTheFrameWorkPays))
    }

    /// A shown player draws each pass as a frame of its own, so its passes are not charged
    /// together: geometry that never settles grows past the passes one frame's work pays for.
    @Test func aShownPlayerChargesEachPassAsItsOwnFrame() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let host = try RefinementHost(
        geometry,
        executionLimits: try BoundGeometryDocument.limits(
          payingFor: Self.passesTheFrameWorkPays, passesOf: geometry))

      let widths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      let widthAfterThePaidPasses = geometry.width(afterPasses: Self.passesTheFrameWorkPays)
      #expect(try #require(widths.last) > CGFloat(widthAfterThePaidPasses))
      #expect(host.errors.isEmpty)
    }

    /// How much wider than the document a replay resizes its capture: any other width resizes.
    private static let widthAddedByTheResize: CGFloat = 40
    /// The viewport a replay resizes its capture to.
    private static let resizedViewport = CGSize(
      width: CGFloat(BoundGeometryDocument.documentSize.width) + widthAddedByTheResize,
      height: CGFloat(BoundGeometryDocument.documentSize.height))
    /// The replay's two click times, in order, both before the capture's instant.
    private static let firstClickTime: TimeInterval = 0.25
    private static let secondClickTime: TimeInterval = 0.5
    private static let captureTime: TimeInterval = 1

    /// Two clicks below the box, which nothing handles, at two viewports: the first lays the
    /// capture out at the document's size, the second resizes it.
    private static var replayAtTwoViewports: [[String: Any]] {
      let size = BoundGeometryDocument.documentSize
      let belowTheBox = BoundGeometryDocument.boxHeight * 2
      return [
        [
          "kind": "click", "y": belowTheBox, "at": firstClickTime, "width": size.width,
          "height": size.height,
        ],
        [
          "kind": "click", "y": belowTheBox, "at": secondClickTime,
          "width": resizedViewport.width,
          "height": resizedViewport.height,
        ],
      ]
    }

    /// The frames that capture renders: its first layout, each step's frame, the second step's
    /// resize, and the final frame.
    private static let framesOfTheReplayAtTwoViewports = 5

    /// Each frame a replay renders is a frame of its own: a new frame or a resize charges its
    /// passes against the frame-work limit afresh, so a later step refines as the first did.
    @Test func eachFrameOfAReplayedCaptureSpendsItsOwnFrameWork() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let limits = try BoundGeometryDocument.limits(
        payingFor: Self.passesTheFrameWorkPays, passesOf: geometry)
      let steps = try JSONDecoder().decode(
        [NativeMacInputStep].self,
        from: JSONSerialization.data(withJSONObject: Self.replayAtTwoViewports))

      let frame = try NativeAppKitWindowController.renderFrame(
        data: BoundGeometryDocument.data(geometry), timeSeconds: Self.captureTime,
        viewport: Self.resizedViewport,
        executionLimits: limits, steps: steps)

      let box = try #require(frame.tree.first { $0["id"] as? Int == BoundGeometryDocument.boxID })
      let width = try #require(box["width"] as? Double)
      let paidPasses = Self.passesTheFrameWorkPays * Self.framesOfTheReplayAtTwoViewports
      #expect(width == geometry.width(afterPasses: paidPasses))
    }

    /// Geometry that settles within the passes the frame-work limit pays for still settles.
    @Test func aCaptureOfGeometryThatSettlesWithinTheFrameWorkLimitSettles() throws {
      let settlingPasses = 5
      let geometry = BoundGeometryDocument.Geometry.settles(inPasses: settlingPasses)
      let limits = try BoundGeometryDocument.limits(payingFor: settlingPasses, passesOf: geometry)

      let width = try Self.capturedBoxWidth(geometry, executionLimits: limits)

      #expect(width == Double(BoundGeometryDocument.limit))
    }

    /// The alpha above which a pixel counts as painted: the box is opaque on a clear capture.
    private static let paintedAlpha: CGFloat = 0.5

    /// The capture at an exact pixel size (`rc-swift-render`) follows the same frame-work rule.
    @Test func aCaptureAtAPixelSizeStopsAtTheFrameWorkLimit() throws {
      let geometry = BoundGeometryDocument.Geometry.settles(inPasses: 5)
      let limits = try BoundGeometryDocument.limits(
        payingFor: Self.passesTheFrameWorkPays, passesOf: geometry)
      let size = BoundGeometryDocument.documentSize

      let png = try NativeAppKitWindowController.renderPNG(
        data: BoundGeometryDocument.data(geometry), pixelWidth: size.width,
        pixelHeight: size.height, density: 1, executionLimits: limits)

      let image = try #require(NSBitmapImageRep(data: png))
      let boxRow = Int(BoundGeometryDocument.boxHeight / 2)
      let paintedPixels = try (0..<image.pixelsWide).filter { x in
        try #require(image.colorAt(x: x, y: boxRow)).alphaComponent > Self.paintedAlpha
      }
      #expect(
        Double(paintedPixels.count) == geometry.width(afterPasses: Self.passesTheFrameWorkPays))
    }

    /// The box's width in a capture of `geometry`.
    private static func capturedBoxWidth(
      _ geometry: BoundGeometryDocument.Geometry,
      executionLimits: RemoteComposeNativeExecutionLimits
    ) throws -> Double {
      let frame = try NativeAppKitWindowController.renderFrame(
        data: BoundGeometryDocument.data(geometry), executionLimits: executionLimits)
      let box = try #require(frame.tree.first { $0["id"] as? Int == BoundGeometryDocument.boxID })
      return try #require(box["width"] as? Double)
    }

    /// A coordinate magnitude limit the never-settling box reaches within a few refreshes.
    private static let magnitudeLimit: Double = 300

    /// A pass the budget refuses is not installed: the last good frame stays, the error is
    /// reported once, and the player goes idle rather than trying the pass again.
    @Test func refinementTheBudgetRefusesKeepsTheLastGoodFrameAndGoesIdle() throws {
      let host = try RefinementHost(
        .growthWithoutLimit,
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.magnitudeLimit))
      let refreshesPastTheLimit =
        Int(Self.magnitudeLimit / Double(BoundGeometryDocument.step)) + 2

      let widths = try host.displayCycles(refreshesPastTheLimit)

      #expect(host.errors.count == 1)
      #expect(host.errors.first?.contains("the magnitude limit is 300") == true)
      let lastGoodWidth = try #require(widths.last)
      #expect(lastGoodWidth <= CGFloat(Self.magnitudeLimit))
      #expect(!host.frames.isRunning)
      #expect(try host.displayCycle() == lastGoodWidth)
      #expect(host.errors.count == 1)
    }

    /// Geometry that never settles refines on every display refresh; a pass re-resolves the same
    /// instant, so the wake a wall-clock field asks for once a second still comes due each second.
    @Test func aWakeComesDueEachSecondWhileGeometryRefinesOnEveryRefresh() throws {
      let host = try RefinementHost(.growthWithoutLimit, readsTheWallClock: true)

      let firedWakesAfterEachSecond = try (1...2).map { _ in
        _ = try host.displayCycles(ManualDisplayFrames.refreshesPerSecond)
        return host.frames.firedWakes
      }

      #expect(firedWakesAfterEachSecond == [1, 2])
      #expect(host.errors.isEmpty)
    }

    /// A wake that only the refined frame asks for, once the box is measured at its settled
    /// width, is scheduled as the base player schedules each installed frame's wake.
    @Test func aWakeThatOnlyARefinedFrameAsksForFires() throws {
      let wake = BoundGeometryDocument.Wake.onceTheBoxIsAt(
        width: BoundGeometryDocument.limit, seconds: Self.wakeSeconds)
      let host = try RefinementHost(.settles(inPasses: 2), wake: wake)

      _ = try host.displayCycles(ManualDisplayFrames.refreshesPerSecond)

      #expect(host.frames.firedWakes >= 1)
      #expect(host.errors.isEmpty)
    }

    /// The seconds a test document's `WAKE_IN` asks for.
    private static let wakeSeconds: Float = 0.5

    /// Geometry that never settles refines on every display refresh, and each refined frame asks
    /// for the same wake; the passes never postpone it, so it fires at the refresh it is due.
    @Test func aWakeFiresOnTimeWhileGeometryRefinesOnEveryRefresh() throws {
      let host = try RefinementHost(.growthWithoutLimit, wake: .after(seconds: Self.wakeSeconds))
      let dueRefresh = Int(Self.wakeSeconds * Float(ManualDisplayFrames.refreshesPerSecond))

      let firedWakesByRefresh = try (1...dueRefresh).map { _ in
        _ = try host.displayCycle()
        return host.frames.firedWakes
      }

      #expect(firedWakesByRefresh.dropLast().allSatisfy { $0 == 0 })
      #expect(firedWakesByRefresh.last == 1)
      #expect(host.errors.isEmpty)
    }

    /// Where a player sits when no display refresh can reach it.
    enum PlayerWithoutRefreshes: CaseIterable {
      case outsideAnyWindow, inAWindowNeverShown
    }

    /// A layout's back-to-back passes schedule the wake as often as a layout of one pass does:
    /// the frame driver is updated once after them, not after each pass.
    @Test func aLayoutsPassesScheduleTheWakeOnce() throws {
      let onePass = try RefinementHost(
        .growthWithoutLimit, passesPerFrame: 1, readsTheWallClock: true)
      let severalPasses = try RefinementHost(.growthWithoutLimit, readsTheWallClock: true)

      let wakesOfOnePass = onePass.frames.scheduledWakes
      let wakesOfSeveralPasses = severalPasses.frames.scheduledWakes

      #expect(wakesOfOnePass > 0)
      #expect(wakesOfSeveralPasses == wakesOfOnePass)
    }

    /// A player outside any window, or in one never shown, gets no display refreshes, so each
    /// layout its host runs takes the owed pass, as the base player refines once per layout.
    @Test(arguments: PlayerWithoutRefreshes.allCases)
    func eachLayoutOfAPlayerWithoutRefreshesTakesTheOwedPass(
      placement: PlayerWithoutRefreshes
    ) throws {
      let settlingPasses = 5
      let geometry = BoundGeometryDocument.Geometry.settles(inPasses: settlingPasses)
      let frames = ManualDisplayFrames(passesPerFrame: 1)
      let player = try NativeAppKitWindowController.makeView(
        data: BoundGeometryDocument.data(geometry),
        frameDriver: NativeMacFrameDriver(
          displayFrames: frames, wakeClock: frames, applicationIsActive: { true },
          reduceMotionIsOn: { false }))
      let window = NSWindow(
        contentRect: player.bounds, styleMask: .borderless, backing: .buffered, defer: false)
      if placement == .inAWindowNeverShown { window.contentView = player }

      let widths = try (1...settlingPasses).map { _ in
        player.needsLayout = true
        player.layoutSubtreeIfNeeded()
        return try #require(
          RefinementHost.view(withComponentID: BoundGeometryDocument.boxID, in: player)
        ).frame.width
      }

      #expect(widths == (1...settlingPasses).map { CGFloat(geometry.width(afterPasses: $0)) })
    }

    /// How a player leaves its window for good.
    enum PlayerTeardown: CaseIterable {
      case removedFromItsWindow, swappedForAnotherView
    }

    /// A player taken out of its window stops its display at once, and later refreshes and layouts
    /// run no pass.
    @Test(arguments: PlayerTeardown.allCases)
    func aPlayerTakenOutOfItsWindowStopsItsDisplayAndRunsNoPass(teardown: PlayerTeardown) throws {
      let host = try RefinementHost(.growthWithoutLimit)
      _ = try host.displayCycles(RefinementHost.refreshesPerPhase)
      try #require(host.frames.isRunning)
      let widthBeforeTheTeardown = try host.boxWidth()

      host.tearDown(teardown)
      let displayRunsAfterTheTeardown = host.frames.isRunning
      let widths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      #expect(!displayRunsAfterTheTeardown)
      #expect(widths.allSatisfy { $0 == widthBeforeTheTeardown })
      #expect(host.errors.isEmpty)
    }

    /// A player whose window closed runs no pass on later refreshes, and its display stops once the
    /// window and the player are released.
    @Test func aPlayerInAClosedWindowRunsNoPassAndStopsItsDisplayWhenReleased() throws {
      let frames = try autoreleasepool {
        let host = try RefinementHost(.growthWithoutLimit)
        _ = try host.displayCycles(RefinementHost.refreshesPerPhase)
        let widthWhenClosed = try host.boxWidth()

        host.window.close()
        let widths = try host.displayCycles(RefinementHost.refreshesPerPhase)

        #expect(widths.allSatisfy { $0 == widthWhenClosed })
        #expect(host.errors.isEmpty)
        return host.frames
      }

      #expect(!frames.isRunning)
    }

    /// The longest a test waits for a run-loop timer to fire.
    private static let timerDeadline: TimeInterval = 5

    /// The repeating refresh timer of a display without a display link (before macOS 14) stops
    /// once that display is gone, as when its player is released off the main thread.
    @Test func theFallbackRefreshTimerStopsOnceItsDisplayIsGone() throws {
      var frames: NativeMacViewDisplayFrames? = NativeMacViewDisplayFrames()
      let timer = NativeMacViewDisplayFrames.fallbackRefreshTimer(refreshing: try #require(frames))
      defer { timer.invalidate() }

      frames = nil
      let giveUp = Date(timeIntervalSinceNow: Self.timerDeadline)
      while timer.isValid, Date() < giveUp {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: timer.timeInterval))
      }

      #expect(!timer.isValid)
    }

    /// Refresh rates a screen may report that give no refresh interval.
    nonisolated static let refreshRatesWithoutAnInterval = [0, -1]

    /// A screen that reports no positive refresh rate paces the frame deadline at the fallback
    /// rate, as a window off every screen does, so a layout's passes stop within one frame.
    @Test(arguments: refreshRatesWithoutAnInterval)
    func aScreenWithoutAPositiveRefreshRateGetsTheFallbackRefreshInterval(rate: Int) {
      let interval = NativeMacViewDisplayFrames.refreshInterval(refreshesPerSecond: rate)

      #expect(interval == NativeMacViewDisplayFrames.refreshInterval(refreshesPerSecond: nil))
    }

    /// A player width other than the document's: resizing to it resolves a new frame.
    private static let resizedPlayerWidth: CGFloat = 260

    /// Measurements seen before a resize are not repeats after it: geometry that went idle at a
    /// repeat refines again in the resize's layout, then goes idle at the next repeat.
    @Test func aNewFrameStartsTheRepeatCheckOver() throws {
      let geometry = BoundGeometryDocument.Geometry.alternation
      let host = try RefinementHost(geometry, passesPerFrame: 1)
      _ = try host.displayCycles(RefinementHost.refreshesToSettle)
      try #require(!host.frames.isRunning)
      let idleWidth = try host.boxWidth()

      host.resizePlayer(width: Self.resizedPlayerWidth)
      let widthAfterTheResize = try host.boxWidth()
      let widths = try host.displayCycles(RefinementHost.refreshesToSettle)

      #expect(([widthAfterTheResize] + widths).contains { $0 != idleWidth })
      let settledWidth = try #require(widths.last)
      let refreshesAfterTheRepeat = RefinementHost.refreshesToSettle - geometry.period - 1
      #expect(widths.suffix(refreshesAfterTheRepeat).allSatisfy { $0 == settledWidth })
      #expect(!host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }
  }

  // MARK: - Test utils

  /// A display the test refreshes by hand: one refresh per `refresh()` while the player runs it.
  /// Its clock moves only by refreshes and by the player's readings, never by the wall clock. It is
  /// also the wake clock, which moves only by refreshes, and fires a wake that is due at a refresh.
  @MainActor final class ManualDisplayFrames: NativeMacDisplayFrames, NativeMacWakeClock {
    /// A refresh rate near the common 60 Hz that is a power of two, so the clock's sums are exact.
    nonisolated static let refreshesPerSecond = 64
    /// The step of each refresh's target time.
    private static let refreshInterval = 1 / TimeInterval(refreshesPerSecond)
    /// How far each reading of `now()` moves the clock: one refinement pass's work, so a layout
    /// reaches the frame's deadline after a chosen number of passes.
    private let readingInterval: TimeInterval
    private var onRefresh: (@MainActor (TimeInterval) -> Void)?
    /// When the latest refresh started; the frame drawn now is due one interval later.
    private var refreshTime: TimeInterval = 0
    private var currentTime: TimeInterval = 0
    private var wake: (dueTime: TimeInterval, fire: @MainActor () -> Void)?
    /// The wakes that came due and fired.
    private(set) var firedWakes = 0
    /// How often the player scheduled a wake, replacing the one before.
    private(set) var scheduledWakes = 0

    /// A display whose frame deadline arrives after `passesPerFrame` readings of `now()`, a power
    /// of two.
    init(passesPerFrame: Int) {
      readingInterval = Self.refreshInterval / TimeInterval(passesPerFrame)
    }

    /// Whether the player started the refreshes and has not stopped them.
    var isRunning: Bool { onRefresh != nil }

    var frameDeadline: TimeInterval { refreshTime + Self.refreshInterval }

    let refinementSharesFrameWork = false

    func now() -> TimeInterval {
      currentTime += readingInterval
      return currentTime
    }

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {
      self.onRefresh = onRefresh
    }

    func stop() { onRefresh = nil }

    var time: TimeInterval { refreshTime }

    func scheduleWake(
      after delay: TimeInterval, _ fire: @escaping @MainActor @Sendable () -> Void
    ) {
      wake = (refreshTime + delay, fire)
      scheduledWakes += 1
    }

    func cancelWake() { wake = nil }

    /// Fires the wake if it is due, then delivers one display refresh if the player is running its
    /// frames.
    func refresh() {
      refreshTime += Self.refreshInterval
      currentTime = refreshTime
      if let wake, wake.dueTime <= refreshTime {
        self.wake = nil
        firedWakes += 1
        wake.fire()
      }
      onRefresh?(frameDeadline)
    }
  }

  /// A player in a container in a borderless window far off screen, ordered in and never key:
  /// no test takes the user's focus. Its display refreshes only when the test says so.
  @MainActor final class RefinementHost {
    /// Refreshes after which every settling or repeating geometry here has gone idle.
    static let refreshesToSettle = 8
    /// Passes a layout runs before the frame's deadline, unless a test chooses another number.
    static let passesPerFrame = 4
    /// Refreshes the never-settling geometry gets in each shown or concealed phase.
    static let refreshesPerPhase = 3
    /// Run-loop turns after a refresh in which no pass may run: passes are paced by refreshes.
    private static let runLoopTurnsBetweenRefreshes = 3
    private static let offscreenOrigin = NSPoint(x: -10_000, y: -10_000)

    let frames: ManualDisplayFrames
    /// Whether the player sees its app as active; a test process never is.
    private let activity = AppActivity()
    let window: NSWindow
    let container: NSView
    let player: NSView
    private let log = ErrorLog()
    /// The errors the player reported, in order.
    var errors: [String] { log.errors }

    private final class ErrorLog { var errors: [String] = [] }
    private final class AppActivity { var isActive = true }

    convenience init(
      _ geometry: BoundGeometryDocument.Geometry,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      passesPerFrame: Int = passesPerFrame,
      readsTheWallClock: Bool = false,
      wake: BoundGeometryDocument.Wake? = nil
    ) throws {
      try self.init(
        data: BoundGeometryDocument.data(
          geometry, readsTheWallClock: readsTheWallClock, wake: wake),
        executionLimits: executionLimits, passesPerFrame: passesPerFrame)
    }

    init(
      data: Data,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      passesPerFrame: Int = passesPerFrame
    ) throws {
      let log = log
      let activity = activity
      let frames = ManualDisplayFrames(passesPerFrame: passesPerFrame)
      self.frames = frames
      let frameDriver = NativeMacFrameDriver(
        displayFrames: frames, wakeClock: frames, applicationIsActive: { activity.isActive },
        reduceMotionIsOn: { false })
      player = try NativeAppKitWindowController.makeView(
        data: data, executionLimits: executionLimits, frameDriver: frameDriver,
        onError: { log.errors.append($0) })
      container = NSView(frame: player.bounds)
      container.addSubview(player)
      window = NSWindow(
        contentRect: player.bounds, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = container
      window.setFrameOrigin(Self.offscreenOrigin)
      window.orderFrontRegardless()
      player.layoutSubtreeIfNeeded()
    }

    func boxWidth() throws -> CGFloat { try width(ofComponent: BoundGeometryDocument.boxID) }

    /// The laid-out width of the component `componentID`.
    func width(ofComponent componentID: Int) throws -> CGFloat {
      try #require(Self.view(withComponentID: componentID, in: player)).frame.width
    }

    /// One display refresh and its layout, then run-loop turns and a layout with no refresh,
    /// which must change nothing; returns the box's width after the refresh.
    func displayCycle(sourceLocation: SourceLocation = #_sourceLocation) throws -> CGFloat {
      frames.refresh()
      player.layoutSubtreeIfNeeded()
      let widthAfterRefresh = try boxWidth()
      for _ in 0..<Self.runLoopTurnsBetweenRefreshes {
        RunLoop.main.run(mode: .default, before: Date())
      }
      player.layoutSubtreeIfNeeded()
      #expect(
        try boxWidth() == widthAfterRefresh, "a pass ran without a display refresh",
        sourceLocation: sourceLocation)
      return widthAfterRefresh
    }

    /// The box's width after each of `count` display cycles.
    func displayCycles(
      _ count: Int, sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> [CGFloat] {
      try (0..<count).map { _ in try displayCycle(sourceLocation: sourceLocation) }
    }

    func conceal(_ showing: NativeAppKitBoundGeometryTests.PlayerShowing) {
      switch showing {
      case .shown: break
      case .playerHidden: player.isHidden = true
      case .ancestorHidden: container.isHidden = true
      case .windowOrderedOut: window.orderOut(nil)
      case .appInactive:
        activity.isActive = false
        NotificationCenter.default.post(
          name: NSApplication.didResignActiveNotification, object: NSApplication.shared)
      }
    }

    func reveal(_ showing: NativeAppKitBoundGeometryTests.PlayerShowing) {
      switch showing {
      case .shown: break
      case .playerHidden: player.isHidden = false
      case .ancestorHidden: container.isHidden = false
      case .windowOrderedOut: window.orderFrontRegardless()
      case .appInactive:
        activity.isActive = true
        NotificationCenter.default.post(
          name: NSApplication.didBecomeActiveNotification, object: NSApplication.shared)
      }
    }

    func tearDown(_ teardown: NativeAppKitBoundGeometryTests.PlayerTeardown) {
      switch teardown {
      case .removedFromItsWindow: player.removeFromSuperview()
      case .swappedForAnotherView:
        container.replaceSubview(player, with: NSView(frame: player.frame))
      }
    }

    /// Resizes the player as the app's layout does, and lays it out.
    func resizePlayer(width: CGFloat) {
      player.setFrameSize(NSSize(width: width, height: player.frame.height))
      player.layoutSubtreeIfNeeded()
    }

    /// The view of the component `componentID` inside `view`.
    static func view(withComponentID componentID: Int, in view: NSView) -> NSView? {
      if view.accessibilityIdentifier() == "rc-native-component-\(componentID)" { return view }
      return view.subviews.lazy.compactMap { self.view(withComponentID: componentID, in: $0) }.first
    }
  }

  /// A box in a horizontally scrolling row, so its parent never clamps it, whose width the
  /// document computes from the box's own measured width.
  enum BoundGeometryDocument {
    static let boxID = 10
    /// The step a growing box adds per pass.
    static let step: Float = 20
    /// The width the settling boxes stop at.
    static let limit: Float = 100
    /// The two widths of the alternating box add up to this.
    static let alternationTotal: Float = 150
    /// Passes in a `threePassCycle` before its width repeats.
    static let threePassPeriod = 3

    static let documentSize = (width: 200, height: 60)
    static let boxHeight: Float = 20
    /// Opaque red, in RGBA.
    private static let boxColor: [Float] = [1, 0, 0, 1]
    private static let rowID = 30
    private static let rowContentID = 31
    private static let widthID = 40
    private static let measuredWidthID = 41
    private static let scrollFloatIDs = [50, 51, 52]
    private static let wallClockTextID = 60
    private static let wakeSecondsID = 70
    /// AndroidX `AnimatedFloatExpression.OFFSET`: operator words are NaNs with this payload base.
    private static let floatOperatorBase = 0x0031_0000

    enum Geometry: Equatable {
      /// width = min(m + settlingStep(passes), limit): from the document's first frame, `passes`
      /// changing passes reach `limit`.
      case settles(inPasses: Int)
      /// width = alternationTotal − m.
      case alternation
      /// width = (m mod threePassPeriod × step) + step.
      case threePassCycle
      /// width = m + step.
      case growthWithoutLimit

      /// The width the document resolves after measuring the box at `measured`.
      func nextWidth(measuring measured: CGFloat) -> CGFloat {
        let measured = Float(measured)
        let cycleLength = Float(threePassPeriod) * step
        return switch self {
        case .settles(let passes): CGFloat(min(measured + settlingStep(passes), limit))
        case .alternation: CGFloat(alternationTotal - measured)
        case .threePassCycle: CGFloat(measured.truncatingRemainder(dividingBy: cycleLength) + step)
        case .growthWithoutLimit: CGFloat(measured + step)
        }
      }

      /// The width after `passes` passes from the document's first frame.
      func width(afterPasses passes: Int) -> Double {
        Double((0..<passes).reduce(firstFrameWidth) { width, _ in nextWidth(measuring: width) })
      }

      /// The box's width before the host measures it: the measured width reads 0 until published,
      /// and the first frame's settle pass (Kotlin `RcSettledLayout`) publishes the box's own
      /// resolved width once.
      private var firstFrameWidth: CGFloat { nextWidth(measuring: nextWidth(measuring: 0)) }

      /// Passes after which the width repeats.
      var period: Int {
        switch self {
        case .alternation: 2
        case .threePassCycle: threePassPeriod
        case .settles, .growthWithoutLimit: 1
        }
      }
    }

    /// The step of a box that settles in `passes` passes: the first frame takes two steps from 0
    /// and the passes the rest, rounded up so the last pass reaches `limit`.
    private static func settlingStep(_ passes: Int) -> Float {
      (limit / Float(passes + 2)).rounded(.up)
    }

    /// Limits whose frame work pays for the document's `passes` refinement passes and no more.
    static func limits(payingFor passes: Int, passesOf geometry: Geometry) throws
      -> RemoteComposeNativeExecutionLimits
    {
      let session = try NativeSwiftDocumentSession.open(data: data(geometry))
      let snapshot = try session.snapshot(timeSeconds: 0, wallClock: .capture)
      let report = try NativeMacPolicy.evaluate(snapshot, compatibility: .compatible)
      return try RemoteComposeNativeExecutionLimits().copy(
        maximumFrameWork: passes * report.budget.work)
    }

    /// The `WAKE_IN` a document asks its host for.
    enum Wake {
      /// A fixed number of seconds, in every frame.
      case after(seconds: Float)
      /// `seconds` only in a frame that measured the box at `width`; before that a negative
      /// number, which asks for no wake.
      case onceTheBoxIsAt(width: Float, seconds: Float)
    }

    /// The document for `geometry`; one that `readsTheWallClock` also formats the wall clock's
    /// seconds, so it asks its host for a wake once a second.
    static func data(
      _ geometry: Geometry, readsTheWallClock: Bool = false, wake: Wake? = nil
    ) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      wire.header(width: documentSize.width, height: documentSize.height)
      if readsTheWallClock {
        wire.u8(Op.textFromFloat).int(wallClockTextID)
          .int(NativeTestWire.reference(NativeSwiftSystemVariables.timeInSeconds)).int(0).int(0)
      }
      for floatID in scrollFloatIDs { wire.u8(Op.dataFloat).int(floatID).float(0) }
      wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width).int(boxID)
        .int(measuredWidthID)
      let words = expression(geometry)
      wire.u8(Op.animatedFloat).int(widthID).int(words.count)
      for expressionWord in words { wire.int(expressionWord) }
      switch wake {
      case .after(let seconds): wire.u8(Op.wakeIn).float(seconds)
      case .onceTheBoxIsAt(let width, let seconds):
        let wakeWords = [
          NativeTestWire.reference(measuredWidthID), literal(width - seconds),
          math(NativeSwiftFloatOperator.sub),
        ]
        wire.u8(Op.animatedFloat).int(wakeSecondsID).int(wakeWords.count)
        for wakeWord in wakeWords { wire.int(wakeWord) }
        wire.u8(Op.wakeIn).int(NativeTestWire.reference(wakeSecondsID))
      case nil: break
      }
      wire.beginRoot()
      wire.u8(Op.layoutRow).int(rowID).int(0)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
      for floatID in scrollFloatIDs { wire.int(NativeTestWire.reference(floatID)) }
      wire.end()
      wire.u8(Op.layoutContent).int(rowContentID)
      wire.u8(Op.layoutBox).int(boxID).int(NativeTestWire.noAnimationID).int(1).int(1)
        .u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(NativeTestWire.reference(widthID))
        .u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
      // An opaque background, so a capture's pixels show the box's width.
      wire.u8(Op.modifierBackground).int(0).int(0).int(0).int(0)
      for channel in boxColor { wire.float(channel) }
      wire.int(0)
      // Closes the box, the row's content, the row and the root.
      wire.end(4)
      return wire.data
    }

    /// The RPN word of the float operator `operation`.
    private static func math(_ operation: Int) -> Int {
      NativeTestWire.reference(floatOperatorBase + operation)
    }

    /// The RPN word of the number `number`.
    private static func literal(_ number: Float) -> Int {
      Int(Int32(bitPattern: number.bitPattern))
    }

    /// The width expression in AndroidX's RPN words.
    private static func expression(_ geometry: Geometry) -> [Int] {
      typealias Math = NativeSwiftFloatOperator
      let measured = NativeTestWire.reference(measuredWidthID)
      return switch geometry {
      case .settles(let passes):
        [
          measured, literal(settlingStep(passes)), math(Math.add), literal(limit), math(Math.min),
        ]
      case .alternation: [literal(alternationTotal), measured, math(Math.sub)]
      case .threePassCycle:
        [
          measured, literal(Float(threePassPeriod) * step), math(Math.mod), literal(step),
          math(Math.add),
        ]
      case .growthWithoutLimit: [measured, literal(step), math(Math.add)]
      }
    }
  }
#endif
