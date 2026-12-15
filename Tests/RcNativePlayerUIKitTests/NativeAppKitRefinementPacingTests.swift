#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A frame's first layout and a resize run passes back to back, the player's own rule, until
  /// settled, refused, two passes or the frame's deadline; later passes run one per refresh while
  /// geometry changes, as AndroidX repaints per frame (CoreDocument.java:2276-2281, 2445-2462
  /// @eea249910d72).
  extension NativeAppKitBoundGeometryTests {
    /// Geometry that reaches a fixed width after a known number of changing passes.
    enum SettlingGeometry: CaseIterable {
      case inOnePass, inTwoPasses

      var passes: Int { self == .inOnePass ? 1 : 2 }

      /// Whether the pass that finds the width settled is left to a display refresh: a layout's
      /// two passes are both changing ones.
      var confirmsOnARefresh: Bool {
        passes == NativeAppKitBoundGeometryTests.androidXEvaluationsPerPaint
      }
    }

    /// Geometry that settles within a layout's passes is final in its first layout, as the base
    /// player draws it; the pass that confirms it runs in that layout or on the next refresh, and
    /// then nothing waits for a display refresh.
    @Test(arguments: SettlingGeometry.allCases)
    func geometryThatSettlesIsFinalInTheFirstLayoutAndGoesIdle(settling: SettlingGeometry) throws {
      let host = try RefinementHost(.settles(inPasses: settling.passes))

      let firstWidth = try host.boxWidth()
      let refreshesRunAfterTheFirstLayout = host.frames.isRunning
      let laterWidths = try host.displayCycles(RefinementHost.refreshesWatched)

      #expect(firstWidth == CGFloat(BoundGeometryDocument.limit))
      #expect(refreshesRunAfterTheFirstLayout == settling.confirmsOnARefresh)
      #expect(!host.frames.isRunning)
      #expect(laterWidths.allSatisfy { $0 == firstWidth })
      #expect(host.errors.isEmpty)
    }

    /// The first pass of a layout measures the children as laid out for it: AppKit lays a parent's
    /// children out only after its `layout()`, so geometry that settles in one pass is final after
    /// one pass, and later refreshes run none.
    @Test func aTextSizedBoxIsFinalAfterItsFirstLayoutsOnePass() throws {
      let host = try RefinementHost(data: TextSizedBoxDocument.data(), passesPerFrame: 1)

      let textWidth = try host.width(ofComponent: TextSizedBoxDocument.textID)
      let boxWidth = try host.width(ofComponent: TextSizedBoxDocument.boxID)
      _ = try host.displayCycles(RefinementHost.refreshesWatched)

      #expect(textWidth > 0)
      #expect(boxWidth == textWidth)
      #expect(try host.width(ofComponent: TextSizedBoxDocument.boxID) == boxWidth)
      #expect(!host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// Geometry whose passes repeat with a period, never reaching a fixed width.
    enum RepeatingGeometry: CaseIterable {
      case everyTwoPasses, everyThreePasses

      var geometry: BoundGeometryDocument.Geometry {
        self == .everyTwoPasses ? .alternation : .threePassCycle
      }
    }

    /// Repeating geometry never settles, so no repeat stops it: one pass per refresh, as AndroidX
    /// repaints per vsync while values change (CoreDocument.java:2276-2281, 2445-2462;
    /// RemoteComposeView.java:1362-1372 @eea249910d72).
    @Test(arguments: RepeatingGeometry.allCases)
    func geometryThatRepeatsRefinesOncePerDisplayRefresh(repeating: RepeatingGeometry) throws {
      let geometry = repeating.geometry
      let host = try RefinementHost(geometry, passesPerFrame: 1)
      var widths = [try host.boxWidth()]

      widths += try host.displayCycles(RefinementHost.refreshesWatched)

      for (previous, next) in zip(widths, widths.dropFirst()) {
        #expect(next == geometry.nextWidth(measuring: previous))
      }
      #expect(host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// The times AndroidX evaluates a paint's layout computations at most
    /// (`CoreDocument.paint`, maxEvaluations, CoreDocument.java:2421-2432 @eea249910d72).
    nonisolated static let androidXEvaluationsPerPaint = 2
    /// A frame deadline far beyond the passes any layout may run back to back.
    private static let passesBeforeAFarDeadline = 64

    /// An animated document draws a new frame on every display refresh, and each new frame's
    /// layout runs at most AndroidX's evaluations per paint, however far the frame's deadline is:
    /// geometry that never settles costs a bounded number of passes per refresh.
    @Test func anAnimatedFrameRunsAtMostAndroidXsEvaluationsPerPaint() throws {
      let step = CGFloat(BoundGeometryDocument.step)
      let refreshes = RefinementHost.refreshesPerPhase
      let host = try RefinementHost(
        .growthWithoutLimit, passesPerFrame: Self.passesBeforeAFarDeadline, animates: true)
      let start = try host.boxWidth()

      let widths = try host.displayCycles(refreshes)

      let stepsPerRefresh = CGFloat(Self.androidXEvaluationsPerPaint)
      #expect(widths == (1...refreshes).map { start + CGFloat($0) * stepsPerRefresh * step })
      #expect(host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// How the player is or is not shown while its geometry refines.
    enum PlayerShowing: CaseIterable {
      case shown, playerHidden, ancestorHidden, windowOrderedOut, appInactive

      /// Whether the player is still drawn: an inactive app's windows are.
      var isShown: Bool { self == .shown || self == .appInactive }
    }

    /// Geometry that never settles takes a layout's passes in the first layout, then grows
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

      // The first layout ran AndroidX's evaluations per paint, fewer than its deadline allows; a
      // deadline after one pass stops it after that pass.
      let onePassPerFrame = try RefinementHost(geometry, passesPerFrame: 1)
      let passesBeyondTheFirst = (start - (try onePassPerFrame.boxWidth())) / step
      #expect(passesBeyondTheFirst == CGFloat(Self.androidXEvaluationsPerPaint - 1))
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

    /// A shown player checks each pass's work on its own, not the passes together: geometry
    /// that never settles grows past the passes one frame's work pays for.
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
    /// width, is scheduled as the base player schedules each installed frame's wake: it fires at
    /// the refresh it is due, `wakeSeconds` after the first layout, and not before.
    @Test func aWakeThatOnlyARefinedFrameAsksForFires() throws {
      let wake = BoundGeometryDocument.Wake.onceTheBoxIsAt(
        width: BoundGeometryDocument.limit, seconds: Self.wakeSeconds)
      let host = try RefinementHost(.settles(inPasses: 1), wake: wake)
      let dueRefresh = Int(Self.wakeSeconds * Float(ManualDisplayFrames.refreshesPerSecond))

      let firedWakesByRefresh = try (1...dueRefresh).map { _ in
        _ = try host.displayCycle()
        return host.frames.firedWakes
      }

      #expect(firedWakesByRefresh.dropLast().allSatisfy { $0 == 0 })
      #expect(firedWakesByRefresh.last == 1)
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
          player.componentView(withID: BoundGeometryDocument.boxID)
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

    /// A layout at a new size refines at once, a layout's passes before its deadline, as a
    /// frame's first layout does, instead of waiting for the next display refresh; then one pass
    /// per refresh again.
    @Test func aResizeRefinesInItsOwnLayout() throws {
      let step = CGFloat(BoundGeometryDocument.step)
      let refreshes = RefinementHost.refreshesPerPhase
      let host = try RefinementHost(.growthWithoutLimit)
      let widthBeforeTheResize = try #require(try host.displayCycles(refreshes).last)

      host.resizePlayer(width: BoundGeometryDocument.resizedPlayerWidth)
      let widthAfterTheResize = try host.boxWidth()
      let laterWidths = try host.displayCycles(refreshes)

      let passesInTheResizesLayout = CGFloat(Self.androidXEvaluationsPerPaint)
      #expect(widthAfterTheResize == widthBeforeTheResize + passesInTheResizesLayout * step)
      #expect(laterWidths == (1...refreshes).map { widthAfterTheResize + CGFloat($0) * step })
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
    /// Refreshes a test watches after the first layout: more than any settling geometry here needs
    /// to go idle.
    static let refreshesWatched = 8
    /// Passes that fit before the frame's deadline, more than a layout runs, unless a test chooses
    /// another number.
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

    private final class AppActivity { var isActive = true }

    convenience init(
      _ geometry: BoundGeometryDocument.Geometry,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      passesPerFrame: Int = passesPerFrame,
      readsTheWallClock: Bool = false,
      animates: Bool = false,
      wake: BoundGeometryDocument.Wake? = nil
    ) throws {
      try self.init(
        data: BoundGeometryDocument.data(
          geometry, readsTheWallClock: readsTheWallClock, animates: animates, wake: wake),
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
      try #require(player.componentView(withID: componentID)).frame.width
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
  }
#endif
