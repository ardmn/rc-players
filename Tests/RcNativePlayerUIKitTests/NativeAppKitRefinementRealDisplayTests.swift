#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import QuartzCore
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Refinement paced by the real display: the public player in a real window, with its own display
  /// link, no injected display frames.
  extension NativeAppKitBoundGeometryTests {
    /// Real display refreshes a test watches the player through.
    private static let watchedDisplayRefreshes = 30
    /// The longest a test waits for those refreshes before it fails.
    private static let refreshDeadline: TimeInterval = 10

    /// Whether the machine has an awake display in an unlocked GUI session, which refreshes a
    /// window ordered in on it; a process outside a GUI session (no session dictionary), a headless
    /// runner, a sleeping display or a locked screen skips these tests.
    nonisolated static var realDisplayIsActive: Bool {
      guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }

      var displays: UInt32 = 0
      let screenIsLocked = session["CGSSessionScreenIsLocked"] as? Bool ?? false
      return CGGetActiveDisplayList(0, nil, &displays) == .success && displays > 0
        && CGDisplayIsAsleep(CGMainDisplayID()) == 0 && !screenIsLocked
    }

    /// How far the painted box may differ from its laid-out width: one partly covered pixel at
    /// each edge, at 1x.
    private static let boxEdgeTolerance: CGFloat = 2

    /// A box sized from a text's measured width is painted at that width once the display has
    /// refreshed, and its width and pixels stay over the next refreshes. Which frame settles first
    /// depends on the frame deadline, so the injected-display tests pin that.
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func aBoxSizedFromATextsMeasuredWidthSettlesAndStaysOnTheRealDisplay() throws {
      let host = try RealDisplayHost(data: TextSizedBoxDocument.data())
      defer { host.close() }

      host.window.displayIfNeeded()
      try host.waitForDisplayRefreshes(Self.watchedDisplayRefreshes, deadline: Self.refreshDeadline)
      let textWidth = try host.width(ofComponent: TextSizedBoxDocument.textID)
      let settledWidth = try host.width(ofComponent: TextSizedBoxDocument.boxID)
      let settledPixels = try host.pixels()
      try host.waitForDisplayRefreshes(Self.watchedDisplayRefreshes, deadline: Self.refreshDeadline)

      #expect(textWidth > 0)
      #expect(settledWidth == textWidth)
      #expect(try host.width(ofComponent: TextSizedBoxDocument.boxID) == settledWidth)
      let paintedWidth = try host.paintedBoxWidth(in: settledPixels)
      #expect(abs(paintedWidth - settledWidth) <= Self.boxEdgeTolerance)
      #expect(try host.pixels().tiffRepresentation == settledPixels.tiffRepresentation)
      #expect(host.errors.isEmpty)
      #expect(NSApplication.shared.isActive == host.appWasActive)
    }

    /// Real display refreshes in which the player's display link and the counting one may fire in
    /// either order, so the player's passes may lead or trail the count by one.
    private static let refreshOrderTolerance = 1

    /// A period-3 cycle never settles, so it refines once per real display refresh while shown:
    /// every pass changes the box's frame, so its frame changes count the passes. As AndroidX
    /// repaints once per vsync while values change (CoreDocument.java:2276-2281, 2445-2462;
    /// RemoteComposeView.java:1362-1372 @eea249910d72).
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func geometryThatCyclesEveryThreePassesRefinesOncePerRefreshOnTheRealDisplay() throws {
      let geometry = BoundGeometryDocument.Geometry.threePassCycle
      let host = try RealDisplayHost(data: BoundGeometryDocument.data(geometry))
      defer { host.close() }
      host.window.displayIfNeeded()
      try host.waitForDisplayRefreshes(
        RefinementHost.refreshesWatched, deadline: Self.refreshDeadline)
      let box = try #require(host.player.componentView(withID: BoundGeometryDocument.boxID))
      let boxFrameChanges = FrameChangeCounter(watching: box)

      try host.waitForDisplayRefreshes(Self.watchedDisplayRefreshes, deadline: Self.refreshDeadline)

      #expect(host.player.componentView(withID: BoundGeometryDocument.boxID) === box)
      let onePassPerRefresh = Self.watchedDisplayRefreshes
      let passes = boxFrameChanges.count
      #expect(abs(passes - onePassPerRefresh) <= Self.refreshOrderTolerance, "\(passes) passes")
      #expect(host.errors.isEmpty)
      #expect(NSApplication.shared.isActive == host.appWasActive)
    }

    /// A started display link that has not fired yet still gives a frame deadline after now, at
    /// most one refresh of the screen away (`CADisplayLink.targetTimestamp` is 0 until it fires).
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func aDisplayLinkThatHasNotFiredGivesAFrameDeadlineWithinOneRefresh() throws {
      let host = try RealDisplayHost(data: TextSizedBoxDocument.data())
      defer { host.close() }
      let frames = NativeMacViewDisplayFrames()
      frames.view = host.player
      defer { frames.stop() }
      let screen = try #require(host.window.screen)
      let refreshInterval = 1 / TimeInterval(screen.maximumFramesPerSecond)

      frames.start { _ in }
      let deadline = frames.frameDeadline
      let now = frames.now()

      #expect(deadline > now)
      #expect(deadline <= now + refreshInterval)
    }

    /// Inside a display refresh the frame deadline is that refresh's target time, when the frame
    /// drawn now is due on screen; a refresh delivered after its target (a busy main thread) gives
    /// a deadline within one refresh of now.
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func insideADisplayRefreshTheFrameDeadlineIsItsTargetTime() throws {
      let host = try RealDisplayHost(data: TextSizedBoxDocument.data())
      defer { host.close() }
      let frames = NativeMacViewDisplayFrames()
      frames.view = host.player
      defer { frames.stop() }
      let screen = try #require(host.window.screen)
      let refreshInterval = 1 / TimeInterval(screen.maximumFramesPerSecond)
      /// A refresh's frame deadline, its target time, and the clock read just before and after it.
      struct DeadlineReading {
        let deadline: TimeInterval
        let target: TimeInterval
        let before: TimeInterval
        let after: TimeInterval

        /// Whether the refresh came before its target time, so the deadline is that target.
        var isOnTime: Bool { target > after }
      }
      var refreshes: [DeadlineReading] = []

      frames.start { target in
        let before = frames.now()
        let deadline = frames.frameDeadline
        refreshes.append(
          DeadlineReading(deadline: deadline, target: target, before: before, after: frames.now()))
      }
      try host.waitForDisplayRefreshes(Self.watchedDisplayRefreshes, deadline: Self.refreshDeadline)
      // A busy machine may deliver every watched refresh late; wait for one on time.
      let giveUp = Date(timeIntervalSinceNow: Self.refreshDeadline)
      while !refreshes.contains(where: \.isOnTime), Date() < giveUp {
        try host.waitForDisplayRefreshes(1, deadline: Self.refreshDeadline)
      }

      // A target between the two readings may be read either way by `frameDeadline`'s own reading.
      func isTheFallback(_ reading: DeadlineReading) -> Bool {
        reading.deadline > reading.target && reading.deadline <= reading.after + refreshInterval
      }
      let onTime = refreshes.filter(\.isOnTime)
      let late = refreshes.filter { $0.target <= $0.before }
      let between = refreshes.filter { $0.before < $0.target && $0.target <= $0.after }
      #expect(!onTime.isEmpty)
      #expect(onTime.allSatisfy { $0.deadline == $0.target })
      #expect(late.allSatisfy(isTheFallback))
      #expect(between.allSatisfy { $0.deadline == $0.target || isTheFallback($0) })
    }

    /// Refreshes after which a display link has fired at least once: the counting link and the
    /// watched one fire in the same refresh, in either order.
    private static let refreshesUntilALinkFired = 2

    /// A display link whose view is gone stops at a refresh without a callback, and lets its
    /// display go.
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func aDisplayLinkWhoseViewIsGoneStopsWithoutACallbackAndIsReleased() throws {
      let host = try RealDisplayHost(data: TextSizedBoxDocument.data())
      defer { host.close() }
      weak var releasedFrames: NativeMacViewDisplayFrames?
      var callbacks = 0
      autoreleasepool {
        let frames = NativeMacViewDisplayFrames()
        frames.view = host.player
        frames.start { _ in callbacks += 1 }
        frames.view = nil
        releasedFrames = frames
      }

      try host.waitForDisplayRefreshes(
        Self.refreshesUntilALinkFired, deadline: Self.refreshDeadline)

      #expect(releasedFrames == nil)
      #expect(callbacks == 0)
    }

    /// A resize laid out before the display link's first refresh still runs passes back to back
    /// until the frame is due, not a single pass.
    @available(macOS 14.0, *)
    @Test(.enabled(if: realDisplayIsActive, "needs an active display"))
    func aResizeBeforeTheFirstDisplayRefreshRefinesBackToBack() throws {
      let host = try RealDisplayHost(data: BoundGeometryDocument.data(.growthWithoutLimit))
      defer { host.close() }
      host.player.layoutSubtreeIfNeeded()
      let widthBeforeTheResize = try host.width(ofComponent: BoundGeometryDocument.boxID)

      host.window.setContentSize(
        NSSize(width: BoundGeometryDocument.resizedPlayerWidth, height: host.player.frame.height))
      host.player.layoutSubtreeIfNeeded()

      let widthAfterTheResize = try host.width(ofComponent: BoundGeometryDocument.boxID)
      let growth = widthAfterTheResize - widthBeforeTheResize
      let passes = growth / CGFloat(BoundGeometryDocument.step)
      #expect(passes > 1)
      #expect(host.errors.isEmpty)
    }
  }

  // MARK: - Test utils

  /// Counts the frame changes AppKit posts for one view, from its creation on.
  @MainActor final class FrameChangeCounter: NSObject {
    private(set) var count = 0

    init(watching view: NSView) {
      super.init()
      view.postsFrameChangedNotifications = true
      NotificationCenter.default.addObserver(
        self, selector: #selector(frameDidChange), name: NSView.frameDidChangeNotification,
        object: view)
    }

    @objc private func frameDidChange() { count += 1 }
  }

  /// The public AppKit player in a borderless, transparent window on the main screen that ignores
  /// the mouse, ordered in and never key, and a display link of the player view that counts real
  /// display refreshes. A window off every screen gets no refreshes.
  @available(macOS 14.0, *)
  @MainActor final class RealDisplayHost: NSObject {
    /// The longest one run-loop turn waits, so the deadline is checked between refreshes.
    private static let runLoopTurn: TimeInterval = 0.1

    let window: NSWindow
    let player: NSView
    private let log = ErrorLog()
    private var link: CADisplayLink?
    private var refreshes = 0
    /// The errors the player reported, in order.
    var errors: [String] { log.errors }

    /// Whether the app was active before the window was ordered in.
    let appWasActive = NSApplication.shared.isActive

    init(data: Data) throws {
      let log = log
      player = try NativeAppKitWindowController.makeView(
        data: data, onError: { log.errors.append($0) })
      window = NSWindow(
        contentRect: player.bounds, styleMask: .borderless, backing: .buffered, defer: false)
      super.init()
      window.isReleasedWhenClosed = false
      window.contentView = player
      window.alphaValue = 0
      window.ignoresMouseEvents = true
      window.orderFrontRegardless()
      let link = player.displayLink(target: self, selector: #selector(countRefresh(_:)))
      link.add(to: .main, forMode: .common)
      self.link = link
    }

    /// Stops the counting link and closes the window.
    func close() {
      link?.invalidate()
      link = nil
      window.close()
    }

    @objc private func countRefresh(_ link: CADisplayLink) { refreshes += 1 }

    /// Runs the main run loop until `count` more real display refreshes have happened.
    func waitForDisplayRefreshes(
      _ count: Int, deadline: TimeInterval, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let target = refreshes + count
      let giveUp = Date(timeIntervalSinceNow: deadline)
      while refreshes < target, Date() < giveUp {
        RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: Self.runLoopTurn))
      }
      try #require(
        refreshes >= target, "the display refreshed \(refreshes) times before the deadline",
        sourceLocation: sourceLocation)
    }

    /// The laid-out width of the component `componentID`.
    func width(ofComponent componentID: Int) throws -> CGFloat {
      try #require(player.componentView(withID: componentID)).frame.width
    }

    /// The player's pixels as drawn now.
    func pixels() throws -> NSBitmapImageRep {
      let bitmap = try #require(player.bitmapImageRepForCachingDisplay(in: player.bounds))
      player.cacheDisplay(in: player.bounds, to: bitmap)
      return bitmap
    }

    /// The red a test document paints its box with, at least this much of the channel.
    private static let boxRedThreshold: CGFloat = 0.75
    /// The most of green and blue a pixel of the red box holds.
    private static let boxOtherChannelLimit: CGFloat = 0.37

    /// The widest run of the box's red in any row of `bitmap`, in points of the player.
    func paintedBoxWidth(in bitmap: NSBitmapImageRep) throws -> CGFloat {
      var widestRun = 0
      for y in 0..<bitmap.pixelsHigh {
        var run = 0
        for x in 0..<bitmap.pixelsWide {
          let color = try #require(bitmap.colorAt(x: x, y: y))
          let isBoxRed =
            color.redComponent >= Self.boxRedThreshold
            && max(color.greenComponent, color.blueComponent) <= Self.boxOtherChannelLimit
          run = isBoxRed ? run + 1 : 0
          widestRun = max(widestRun, run)
        }
      }
      let pixelsPerPoint = CGFloat(bitmap.pixelsWide) / player.bounds.width
      return CGFloat(widestRun) / pixelsPerPoint
    }
  }
#endif
