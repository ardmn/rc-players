#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Each layout, and so each display refresh's paint, runs at most AndroidX's two evaluations per
  /// paint; a pass still needed waits for the next refresh, as AndroidX repaints per frame while
  /// geometry changes (CoreDocument.java:2276-2281, 2421-2432, 2445-2462 @eea249910d72).
  extension NativeAppKitBoundGeometryTests {
    /// Geometry that reaches a fixed width after a known number of changing passes.
    enum SettlingGeometry: CaseIterable {
      case inOnePass, inTwoPasses

      var passes: Int { self == .inOnePass ? 1 : 2 }
    }

    /// Geometry that settles within a layout's passes is final in its first layout, as the base
    /// player draws it; a refresh confirms it, and then nothing waits for a display refresh.
    @Test(arguments: SettlingGeometry.allCases)
    func geometryThatSettlesIsFinalInTheFirstLayoutAndGoesIdle(settling: SettlingGeometry) throws {
      let host = try RefinementHost(.settles(inPasses: settling.passes))

      let firstWidth = try host.boxWidth()
      let laterWidths = try host.displayCycles(RefinementHost.refreshesWatched)

      #expect(firstWidth == CGFloat(BoundGeometryDocument.limit))
      #expect(!host.frames.isRunning)
      #expect(laterWidths.allSatisfy { $0 == firstWidth })
      #expect(host.errors.isEmpty)
    }

    /// The first pass of a layout measures the children as laid out for it: AppKit lays a parent's
    /// children out only after its `layout()`, so geometry that settles in one pass is final after
    /// the first layout, and later refreshes change nothing.
    @Test func aTextSizedBoxIsFinalAfterItsFirstLayout() throws {
      let host = try RefinementHost(data: TextSizedBoxDocument.data())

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

    /// Repeating geometry never settles, so no repeat stops it: two passes per refresh, as AndroidX
    /// evaluates twice per paint and repaints per vsync while values change
    /// (CoreDocument.java:2276-2281, 2421-2432, 2445-2462; RemoteComposeView.java:1362-1372
    /// @eea249910d72).
    @Test(arguments: RepeatingGeometry.allCases)
    func geometryThatRepeatsRefinesTwicePerDisplayRefresh(repeating: RepeatingGeometry) throws {
      let geometry = repeating.geometry
      let host = try RefinementHost(geometry)
      var widths = [try host.boxWidth()]

      widths += try host.displayCycles(RefinementHost.refreshesWatched)

      for (previous, next) in zip(widths, widths.dropFirst()) {
        #expect(next == geometry.nextWidth(measuring: geometry.nextWidth(measuring: previous)))
      }
      #expect(host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// The times AndroidX evaluates a paint's layout computations at most
    /// (`CoreDocument.paint`, maxEvaluations, CoreDocument.java:2421-2432 @eea249910d72).
    nonisolated static let androidXEvaluationsPerPaint = 2

    /// An animated document draws a new frame on every display refresh, then runs at most
    /// AndroidX's evaluations per paint on it in the same refresh: geometry that never settles
    /// costs a bounded number of passes per refresh, and the animation never waits for them.
    @Test func anAnimatedFrameRunsAtMostAndroidXsEvaluationsPerPaint() throws {
      let step = CGFloat(BoundGeometryDocument.step)
      let refreshes = RefinementHost.refreshesPerPhase
      let host = try RefinementHost(.growthWithoutLimit, animates: true)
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
    /// two steps per display refresh while the player is shown, none while it is not, and two per
    /// refresh again once it is shown.
    @Test(arguments: PlayerShowing.allCases)
    func geometryThatNeverSettlesRefinesTwicePerDisplayRefreshOnlyWhileShown(
      showing: PlayerShowing
    ) throws {
      let stepPerRefresh = CGFloat(
        BoundGeometryDocument.step * Float(Self.androidXEvaluationsPerPaint))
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

      #expect(start == CGFloat(geometry.width(afterPasses: Self.androidXEvaluationsPerPaint)))
      #expect(shownWidths == (1...refreshes).map { start + CGFloat($0) * stepPerRefresh })
      let refreshesThatRefineWhileConcealed = showing.isShown ? refreshes : 0
      #expect(
        concealedWidths.last
          == widthWhenConcealed + CGFloat(refreshesThatRefineWhileConcealed) * stepPerRefresh)
      let widthWhenRevealed = try #require(concealedWidths.last)
      #expect(
        revealedWidths == (1...refreshes).map { widthWhenRevealed + CGFloat($0) * stepPerRefresh })
      #expect(host.errors.isEmpty)
    }

    /// A player hidden in a shown window stops its refreshes at the next one and refines nothing
    /// on them; they resume once it is shown again.
    @Test(arguments: [PlayerShowing.playerHidden, .ancestorHidden])
    func aHiddenPlayerStopsItsRefreshes(showing: PlayerShowing) throws {
      let host = try RefinementHost(.growthWithoutLimit)
      try #require(host.frames.isRunning)
      let widthWhenHidden = try host.boxWidth()

      host.conceal(showing)
      let widthAfterARefresh = try host.displayCycle()

      #expect(!host.frames.isRunning)
      #expect(widthAfterARefresh == widthWhenHidden)
      #expect(host.errors.isEmpty)
    }

    /// The paints a capture runs (the reference harness's default `frames`) times AndroidX's
    /// evaluations per paint: the most passes a captured frame refines.
    nonisolated private static let passesPerCapturedFrame = 2 * androidXEvaluationsPerPaint

    /// Passes from the first frame that converging geometry needs: more than the first layout
    /// runs, at most that layout's and one Reduce Motion layout's (a captured frame's) passes.
    nonisolated static let passesToConverge = Array(
      (androidXEvaluationsPerPaint + 1)...(androidXEvaluationsPerPaint + passesPerCapturedFrame))

    /// Geometry still converging when Reduce Motion turns on lands at its final width on the next
    /// refresh, with no motion, then goes idle.
    @Test(arguments: passesToConverge)
    func convergingGeometryLandsAtOnceWhenReduceMotionTurnsOn(passes: Int) throws {
      let host = try RefinementHost(.settles(inPasses: passes))

      host.turnOnReduceMotion()
      let widths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      #expect(widths.allSatisfy { $0 == CGFloat(BoundGeometryDocument.limit) })
      #expect(!host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// Under Reduce Motion a zero wake that a resize's pass asks for first starts the refreshes
    /// that draw it.
    @Test func aZeroWakeAResizeAsksForUnderReduceMotionStartsTheRefreshes() throws {
      let width = BoundGeometryDocument.resizedPlayerWidth
      let host = try RefinementHost(
        .twiceThePlayerWidth, wake: .onceTheBoxIsAt(width: Float(width), seconds: 0))
      host.turnOnReduceMotion()
      _ = try host.displayCycles(RefinementHost.refreshesWatched)
      try #require(!host.frames.isRunning)

      host.resizePlayer(width: width)

      #expect(host.frames.isRunning)
      #expect(host.errors.isEmpty)
    }

    /// Under Reduce Motion a player hidden while it is resized takes the new size's settle in
    /// that layout, then refines on the refreshes after it is shown, a paint's passes each.
    @Test func aPlayerResizedWhileHiddenUnderReduceMotionRefinesOnceShown() throws {
      let host = try RefinementHost(.growthWithoutLimit)
      host.turnOnReduceMotion()
      let widthBeforeTheResize = try host.boxWidth()
      host.conceal(.playerHidden)
      host.resizePlayer(width: BoundGeometryDocument.resizedPlayerWidth)

      host.reveal(.playerHidden)
      let widthWhenShown = try host.boxWidth()
      let widths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      #expect(widthWhenShown == widthBeforeTheResize + Self.stepPerCapturedFrame)
      #expect(
        widths == (1...widths.count).map { widthWhenShown + CGFloat($0) * Self.stepPerPaint })
      #expect(host.errors.isEmpty)
    }

    /// Under Reduce Motion geometry that never settles takes one captured frame's passes, then
    /// changes at AndroidX's rate: a paint's passes per display refresh.
    @Test func geometryThatNeverSettlesChangesAtAndroidXsRateUnderReduceMotion() throws {
      let host = try RefinementHost(.growthWithoutLimit)
      let widthBeforeReduceMotion = try host.boxWidth()
      host.turnOnReduceMotion()

      let widthAfterTheSettle = try host.displayCycle()
      let laterWidths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      #expect(widthAfterTheSettle == widthBeforeReduceMotion + Self.stepPerCapturedFrame)
      #expect(
        laterWidths
          == (1...laterWidths.count).map { widthAfterTheSettle + CGFloat($0) * Self.stepPerPaint })
      #expect(host.errors.isEmpty)
    }

    /// Under Reduce Motion a new player size takes exactly one captured frame's passes, in its
    /// own layout; the refreshes after it take a paint's passes each.
    @Test func aNewSizeTakesOneSettleUnderReduceMotion() throws {
      let refreshes = RefinementHost.refreshesPerPhase
      let host = try RefinementHost(.growthWithoutLimit)
      host.turnOnReduceMotion()
      let widthBeforeTheResize = try #require(try host.displayCycles(refreshes).last)

      host.resizePlayer(width: BoundGeometryDocument.resizedPlayerWidth)
      let widthAfterTheResize = try host.boxWidth()
      let laterWidths = try host.displayCycles(refreshes)

      #expect(widthAfterTheResize == widthBeforeTheResize + Self.stepPerCapturedFrame)
      #expect(
        laterWidths
          == (1...refreshes).map { widthAfterTheResize + CGFloat($0) * Self.stepPerPaint })
      #expect(host.errors.isEmpty)
    }

    /// How far geometry that never settles grows in a paint's passes.
    private static let stepPerPaint = CGFloat(
      BoundGeometryDocument.step * Float(androidXEvaluationsPerPaint))
    /// How far geometry that never settles grows in a captured frame's passes.
    private static let stepPerCapturedFrame = CGFloat(
      BoundGeometryDocument.step * Float(passesPerCapturedFrame))

    /// A capture paints as the reference harness does: geometry that never settles takes the
    /// passes of two paints, however generous the budget, on any machine.
    @Test func aCaptureOfGeometryThatNeverSettlesRunsTwoPaintsOfPasses() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit

      let width = try Self.capturedBoxWidth(geometry)

      #expect(width == geometry.width(afterPasses: Self.passesPerCapturedFrame))
    }

    /// Geometry that settles within a capture's passes is captured settled.
    @Test func aCaptureOfGeometryThatSettlesWithinItsPassesSettles() throws {
      let geometry = BoundGeometryDocument.Geometry.settles(inPasses: Self.passesPerCapturedFrame)

      let width = try Self.capturedBoxWidth(geometry)

      #expect(width == Double(BoundGeometryDocument.limit))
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

    /// Each frame a replay renders paints as a capture does, so a later step refines as the first
    /// did.
    @Test func eachFrameOfAReplayedCaptureRunsTwoPaintsOfPasses() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let steps = try JSONDecoder().decode(
        [NativeMacInputStep].self,
        from: JSONSerialization.data(withJSONObject: Self.replayAtTwoViewports))

      let frame = try NativeAppKitWindowController.renderFrame(
        data: BoundGeometryDocument.data(geometry), timeSeconds: Self.captureTime,
        viewport: Self.resizedViewport, executionLimits: .init(), steps: steps)

      let box = try #require(frame.tree.first { $0["id"] as? Int == BoundGeometryDocument.boxID })
      let width = try #require(box["width"] as? Double)
      let passes = Self.passesPerCapturedFrame * Self.framesOfTheReplayAtTwoViewports
      #expect(width == geometry.width(afterPasses: passes))
    }

    /// The alpha above which a pixel counts as painted: the box is opaque on a clear capture.
    private static let paintedAlpha: CGFloat = 0.5

    /// The capture at an exact pixel size (`rc-swift-render`) paints the same passes.
    @Test func aCaptureAtAPixelSizeRunsTwoPaintsOfPasses() throws {
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let size = BoundGeometryDocument.documentSize

      let png = try NativeAppKitWindowController.renderPNG(
        data: BoundGeometryDocument.data(geometry), pixelWidth: size.width,
        pixelHeight: size.height, density: 1)

      let image = try #require(NSBitmapImageRep(data: png))
      let boxRow = Int(BoundGeometryDocument.boxHeight / 2)
      let paintedPixels = try (0..<image.pixelsWide).filter { x in
        try #require(image.colorAt(x: x, y: boxRow)).alphaComponent > Self.paintedAlpha
      }
      #expect(
        Double(paintedPixels.count) == geometry.width(afterPasses: Self.passesPerCapturedFrame))
    }

    /// The box's width in a capture of `geometry`.
    private static func capturedBoxWidth(_ geometry: BoundGeometryDocument.Geometry) throws
      -> Double
    {
      let frame = try NativeAppKitWindowController.renderFrame(
        data: BoundGeometryDocument.data(geometry), executionLimits: .init())
      let box = try #require(frame.tree.first { $0["id"] as? Int == BoundGeometryDocument.boxID })
      return try #require(box["width"] as? Double)
    }

    /// A coordinate magnitude limit the never-settling box reaches within a few refreshes.
    private static let magnitudeLimit: Double = 300
    /// Refreshes that take the never-settling box past `magnitudeLimit`, and some more.
    private static let refreshesPastTheLimit =
      Int(magnitudeLimit / Double(BoundGeometryDocument.step)) + RefinementHost.refreshesWatched

    /// A pass the budget refuses is not installed: the last good frame stays, the error is
    /// reported once, and the player goes idle rather than trying the pass again.
    @Test func refinementTheBudgetRefusesKeepsTheLastGoodFrameAndGoesIdle() throws {
      let host = try RefinementHost(
        .growthWithoutLimit,
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.magnitudeLimit))

      let widths = try host.displayCycles(Self.refreshesPastTheLimit)

      #expect(host.errors.count == 1)
      #expect(host.errors.first?.contains("the magnitude limit is 300") == true)
      let lastGoodWidth = try #require(widths.last)
      #expect(lastGoodWidth <= CGFloat(Self.magnitudeLimit))
      #expect(!host.frames.isRunning)
      #expect(try host.displayCycle() == lastGoodWidth)
      #expect(host.errors.count == 1)
    }

    /// Later animation frames, resolved with the measurements the refused pass kept, keep the last
    /// good width, and the error is reported once, not once per frame.
    @Test func aRefusedPassKeepsTheLastGoodWidthThroughLaterAnimationFrames() throws {
      let host = try RefinementHost(
        .growthWithoutLimit,
        executionLimits: RemoteComposeNativeExecutionLimits().copy(
          maximumCoordinateMagnitude: Self.magnitudeLimit),
        animates: true)

      let widths = try host.displayCycles(Self.refreshesPastTheLimit)

      #expect(host.errors.count == 1)
      let widthAfterTheRefusal = try #require(widths.last)
      #expect(
        widths.suffix(RefinementHost.refreshesWatched).allSatisfy { $0 == widthAfterTheRefusal })
      #expect(host.frames.isRunning)
    }

    /// A frame driver a failed frame stopped (the player's error path calls `stop()`) stays
    /// stopped through later layouts and a resize, whose passes would otherwise restart it.
    @Test func aStoppedFrameDriverStaysStoppedThroughLayoutsAndAResize() throws {
      let host = try RefinementHost(.growthWithoutLimit, animates: true)
      try #require(host.frames.isRunning)

      host.frameDriver.stop()
      host.player.needsLayout = true
      host.player.layoutSubtreeIfNeeded()
      host.resizePlayer(width: BoundGeometryDocument.resizedPlayerWidth)

      #expect(!host.frames.isRunning)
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
    nonisolated private static let wakeSeconds: Float = 0.5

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

    /// Passes the box needs after the click's frame: one more than a settle runs, so the click's
    /// layout shows whether it ran exactly one settle.
    nonisolated private static let passesAfterTheClick = passesPerCapturedFrame + 1

    /// Under Reduce Motion a new frame after the geometry settled takes exactly one settle: a
    /// click that raises the box's limit at the same player size lands all but one step of it in
    /// the click's layout, and the rest on the next refresh.
    @Test func aNewFrameAfterSettledGeometryTakesOneSettleUnderReduceMotion() throws {
      let step = BoundGeometryDocument.step
      // The first frame's own step, then the first layout's passes.
      let settledWidth = step + step * Float(Self.androidXEvaluationsPerPaint)
      let widthOfTheClicksFrame = settledWidth + step
      let limitAfterTheClick = widthOfTheClicksFrame + step * Float(Self.passesAfterTheClick)
      let host = try RefinementHost(
        data: BoundGeometryDocument.data(
          limitBeforeTheClick: settledWidth, limitAfterTheClick: limitAfterTheClick))
      host.turnOnReduceMotion()
      _ = try host.displayCycles(RefinementHost.refreshesWatched)
      try #require(try host.boxWidth() == CGFloat(settledWidth))
      try #require(!host.frames.isRunning)

      try host.pressTheBox()
      let widthAfterTheClick = try host.boxWidth()
      let laterWidths = try host.displayCycles(RefinementHost.refreshesPerPhase)

      #expect(
        widthAfterTheClick
          == CGFloat(widthOfTheClicksFrame + step * Float(Self.passesPerCapturedFrame)))
      #expect(laterWidths.allSatisfy { $0 == CGFloat(limitAfterTheClick) })
      #expect(host.errors.isEmpty)
    }

    /// Wakes whose frames arrive while geometry that never settles still has a pass owed: one on
    /// every refresh, and one every `wakeSeconds`.
    nonisolated static let wakesDuringRefinement: [BoundGeometryDocument.Wake] = [
      .after(seconds: 0), .after(seconds: wakeSeconds),
    ]

    /// Under Reduce Motion a wake's new frame does not restart the settle while a pass is still
    /// owed: geometry that never settles takes one settle, then a paint's passes per refresh, as
    /// AndroidX.
    @Test(arguments: wakesDuringRefinement)
    func wakeFramesKeepAndroidXsRateUnderReduceMotion(wake: BoundGeometryDocument.Wake) throws {
      let host = try RefinementHost(.growthWithoutLimit, wake: wake)
      let refreshes = Int(Self.wakeSeconds * Float(ManualDisplayFrames.refreshesPerSecond))
      let widthBeforeReduceMotion = try host.boxWidth()
      host.turnOnReduceMotion()

      let widths = try [widthBeforeReduceMotion] + host.displayCycles(refreshes)

      let growthByRefresh = zip(widths, widths.dropFirst()).map { $1 - $0 }
      #expect(
        growthByRefresh
          == [Self.stepPerCapturedFrame]
          + Array(repeating: Self.stepPerPaint, count: refreshes - 1))
      #expect(host.errors.isEmpty)
    }

    /// Where a player sits when no display refresh can reach it.
    enum PlayerWithoutRefreshes: CaseIterable {
      case outsideAnyWindow, inAWindowNeverShown
    }

    /// A layout at the size a pass is owed at leaves it to the next display refresh, which runs a
    /// paint's two passes: AppKit lays a shown window out on its own between refreshes.
    @Test func anOwedPassWaitsThroughALayoutForTheNextRefresh() throws {
      let host = try RefinementHost(.growthWithoutLimit)
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let widthBefore = try host.boxWidth()

      host.player.needsLayout = true
      host.player.layoutSubtreeIfNeeded()
      let widthAfterALayout = try host.boxWidth()
      host.frames.refresh()
      let widthAfterARefresh = try host.boxWidth()

      #expect(widthAfterALayout == widthBefore)
      #expect(
        widthAfterARefresh
          == geometry.nextWidth(measuring: geometry.nextWidth(measuring: widthBefore)))
    }

    /// A stopped frame driver brings no refresh, so a layout runs an owed pass itself.
    @Test func aStoppedDriversOwedPassRunsInTheNextLayout() throws {
      let host = try RefinementHost(.growthWithoutLimit)
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let widthBefore = try host.boxWidth()

      host.frameDriver.stop()
      host.player.needsLayout = true
      host.player.layoutSubtreeIfNeeded()

      #expect(
        try host.boxWidth()
          == geometry.nextWidth(measuring: geometry.nextWidth(measuring: widthBefore)))
    }

    /// A wall-clock document's wake is scheduled once, when the player enters its window: the
    /// passes of its first layout ask for the same wake and do not schedule it again.
    @Test func aLayoutsPassesDoNotScheduleTheWakeAgain() throws {
      let host = try RefinementHost(.growthWithoutLimit, readsTheWallClock: true)

      let scheduledWakes = host.frames.scheduledWakes

      #expect(scheduledWakes == 1)
    }

    /// Layouts a test drives on a player without refreshes.
    private static let layoutsWithoutRefreshes = 3

    /// A player outside any window, or in one never shown, gets no display refreshes, so only the
    /// layouts its host runs refine it, each with a paint's passes.
    @Test(arguments: PlayerWithoutRefreshes.allCases)
    func eachLayoutOfAPlayerWithoutRefreshesRunsAPaintsPasses(
      placement: PlayerWithoutRefreshes
    ) throws {
      let layouts = Self.layoutsWithoutRefreshes
      let geometry = BoundGeometryDocument.Geometry.growthWithoutLimit
      let frames = ManualDisplayFrames()
      let player = try NativeAppKitWindowController.makeView(
        data: BoundGeometryDocument.data(geometry),
        frameDriver: NativeMacFrameDriver(
          displayFrames: frames, wakeClock: frames, applicationIsActive: { true },
          reduceMotionIsOn: { false }))
      let window = NSWindow(
        contentRect: player.bounds, styleMask: .borderless, backing: .buffered, defer: false)
      if placement == .inAWindowNeverShown { window.contentView = player }

      let widths = try (1...layouts).map { _ in
        player.needsLayout = true
        player.layoutSubtreeIfNeeded()
        return try #require(
          player.componentView(withID: BoundGeometryDocument.boxID)
        ).frame.width
      }

      #expect(
        widths
          == (1...layouts).map {
            CGFloat(geometry.width(afterPasses: $0 * Self.androidXEvaluationsPerPaint))
          })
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

    /// A layout at a new size refines at once, with a paint's passes, instead of waiting for the
    /// next display refresh; then two passes per refresh again.
    @Test func aResizeRefinesInItsOwnLayout() throws {
      let step = CGFloat(BoundGeometryDocument.step)
      let refreshes = RefinementHost.refreshesPerPhase
      let host = try RefinementHost(.growthWithoutLimit)
      let widthBeforeTheResize = try #require(try host.displayCycles(refreshes).last)

      host.resizePlayer(width: BoundGeometryDocument.resizedPlayerWidth)
      let widthAfterTheResize = try host.boxWidth()
      let laterWidths = try host.displayCycles(refreshes)

      let stepPerPaint = CGFloat(Self.androidXEvaluationsPerPaint) * step
      #expect(widthAfterTheResize == widthBeforeTheResize + stepPerPaint)
      #expect(
        laterWidths == (1...refreshes).map { widthAfterTheResize + CGFloat($0) * stepPerPaint })
      #expect(host.errors.isEmpty)
    }
  }

  // MARK: - Test utils

  /// A display the test refreshes by hand: one refresh per `refresh()` while the player runs it.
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
    /// The wakes that came due and fired.
    private(set) var firedWakes = 0
    /// How often the player scheduled a wake, replacing the one before.
    private(set) var scheduledWakes = 0

    /// Whether the player started the refreshes and has not stopped them.
    var isRunning: Bool { onRefresh != nil }

    func start(onRefresh: @escaping @MainActor (TimeInterval) -> Void) {
      self.onRefresh = onRefresh
    }

    func stop() { onRefresh = nil }

    var time: TimeInterval { refreshTime }

    func scheduleWake(
      after delay: TimeInterval, _ fire: @escaping @MainActor @Sendable () -> Void
    ) {
      wake = (refreshTime + delay, fire)
      scheduledWakeCallbacks.append(fire)
      scheduledWakes += 1
    }

    func cancelWake() { wake = nil }

    /// Every scheduled wake's callback, in order; each outlives a cancel, as a wake the real clock
    /// already posted to the main queue does.
    private(set) var scheduledWakeCallbacks: [@MainActor () -> Void] = []

    /// Whether a wake that comes due waits in `postedWakes`, as the real clock's posts to the main
    /// queue wait for the run loop.
    var postsDueWakes = false
    private var postedWakes: [@MainActor () -> Void] = []

    /// Runs the wakes that came due while `postsDueWakes`, then fires due wakes at once again.
    func runPostedWakes() {
      postsDueWakes = false
      let posted = postedWakes
      postedWakes = []
      for fire in posted { fire() }
    }

    /// Fires the wake if it is due, then delivers one display refresh if the player is running its
    /// frames.
    func refresh() {
      refreshTime += Self.refreshInterval
      if let wake, wake.dueTime <= refreshTime {
        self.wake = nil
        firedWakes += 1
        if postsDueWakes { postedWakes.append(wake.fire) } else { wake.fire() }
      }
      onRefresh?(refreshTime + Self.refreshInterval)
    }
  }

  /// A player in a container in a borderless window far off screen, ordered in and never key:
  /// no test takes the user's focus. Its display refreshes only when the test says so.
  @MainActor final class RefinementHost {
    /// Refreshes a test watches after the first layout: more than any settling geometry here needs
    /// to go idle.
    static let refreshesWatched = 8
    /// Refreshes the never-settling geometry gets in each shown or concealed phase.
    static let refreshesPerPhase = 3
    /// Run-loop turns after a refresh in which no pass may run: passes are paced by refreshes.
    private static let runLoopTurnsBetweenRefreshes = 3
    private static let offscreenOrigin = NSPoint(x: -10_000, y: -10_000)

    let frames: ManualDisplayFrames
    let frameDriver: NativeMacFrameDriver
    /// The app activity and Reduce Motion setting the player sees; a test sets them.
    private let activity = AppActivity()
    let window: NSWindow
    let container: NSView
    let player: NSView
    private let log = ErrorLog()
    /// The errors the player reported, in order.
    var errors: [String] { log.errors }

    private final class AppActivity {
      var isActive = true
      var reduceMotionIsOn = false
    }

    convenience init(
      _ geometry: BoundGeometryDocument.Geometry,
      executionLimits: RemoteComposeNativeExecutionLimits = .init(),
      readsTheWallClock: Bool = false,
      animates: Bool = false,
      wake: BoundGeometryDocument.Wake? = nil
    ) throws {
      try self.init(
        data: BoundGeometryDocument.data(
          geometry, readsTheWallClock: readsTheWallClock, animates: animates, wake: wake),
        executionLimits: executionLimits)
    }

    init(data: Data, executionLimits: RemoteComposeNativeExecutionLimits = .init()) throws {
      let log = log
      let activity = activity
      let frames = ManualDisplayFrames()
      self.frames = frames
      let frameDriver = NativeMacFrameDriver(
        displayFrames: frames, wakeClock: frames, applicationIsActive: { activity.isActive },
        reduceMotionIsOn: { activity.reduceMotionIsOn })
      self.frameDriver = frameDriver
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

    /// Presses the box through its accessibility element, as VoiceOver's press does, and lays the
    /// player out.
    func pressTheBox() throws {
      let box = try #require(player.componentView(withID: BoundGeometryDocument.boxID))
      try #require(Self.pressFirstPressable(in: [box] + (player.accessibilityChildren() ?? [])))
      player.layoutSubtreeIfNeeded()
    }

    /// Presses the first element in `elements`, or under them, that has a press action.
    private static func pressFirstPressable(in elements: [Any]) -> Bool {
      elements.contains { element in
        guard let element = element as? NSAccessibilityProtocol else { return false }

        return element.accessibilityPerformPress()
          || pressFirstPressable(in: element.accessibilityChildren() ?? [])
      }
    }

    /// Turns Reduce Motion on and posts the notification the system posts for it.
    func turnOnReduceMotion() {
      activity.reduceMotionIsOn = true
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        object: NSWorkspace.shared)
    }

    /// Resizes the player as the app's layout does, and lays it out.
    func resizePlayer(width: CGFloat) {
      player.setFrameSize(NSSize(width: width, height: player.frame.height))
      player.layoutSubtreeIfNeeded()
    }
  }
#endif
