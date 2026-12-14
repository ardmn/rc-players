#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import QuartzCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// Refinement paced by the real display: the public player in a real window, with its own display
  /// link, no injected display frames.
  extension NativeAppKitBoundGeometryTests {
    /// Real display refreshes the cycle check watches for passes that should no longer run.
    private static let watchedDisplayRefreshes = 30
    /// The longest a test waits for those refreshes before it fails.
    private static let refreshDeadline: TimeInterval = 10

    /// The first displayed frame of geometry that settles in two passes already has its settled
    /// width, as on main, and its pixels equal those of the frame after more refreshes.
    @available(macOS 14.0, *)
    @Test func geometryThatSettlesInTwoPassesIsSettledInTheFirstDisplayedFrame() throws {
      let host = try RealDisplayHost(.settles(inPasses: 2))
      defer { host.close() }

      host.window.displayIfNeeded()
      let firstWidth = try host.boxWidth()
      let firstPixels = try host.pixels()
      try host.waitForDisplayRefreshes(Self.watchedDisplayRefreshes, deadline: Self.refreshDeadline)

      #expect(firstWidth == CGFloat(BoundGeometryDocument.limit))
      #expect(try host.boxWidth() == firstWidth)
      #expect(try host.pixels() == firstPixels)
      #expect(host.errors.isEmpty)
    }

    /// A period-3 cycle stops refining: over the next real display refreshes the box keeps one
    /// width (every pass of this cycle changes it, so a constant width means no pass ran).
    @available(macOS 14.0, *)
    @Test func geometryThatCyclesEveryThreePassesStopsRefiningOnTheRealDisplay() throws {
      let geometry = BoundGeometryDocument.Geometry.threePassCycle
      let host = try RealDisplayHost(geometry)
      defer { host.close() }
      host.window.displayIfNeeded()
      // Brent's check may leave passes to the first refreshes; let them run before watching.
      try host.waitForDisplayRefreshes(geometry.period * 3, deadline: Self.refreshDeadline)
      let stoppedWidth = try host.boxWidth()

      let widths = try (0..<Self.watchedDisplayRefreshes).map { _ in
        try host.waitForDisplayRefreshes(1, deadline: Self.refreshDeadline)
        return try host.boxWidth()
      }

      #expect(widths.allSatisfy { $0 == stoppedWidth })
      #expect(host.errors.isEmpty)
    }
  }

  // MARK: - Test utils

  /// The public AppKit player in a borderless, transparent window on the main screen that ignores
  /// the mouse, ordered in and never key, and a display link of the same window that counts real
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

    private final class ErrorLog { var errors: [String] = [] }

    init(_ geometry: BoundGeometryDocument.Geometry) throws {
      let log = log
      player = try NativeAppKitWindowController.makeView(
        data: BoundGeometryDocument.data(geometry), onError: { log.errors.append($0) })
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

    func boxWidth() throws -> CGFloat {
      try #require(RefinementHost.view(withComponentID: BoundGeometryDocument.boxID, in: player))
        .frame.width
    }

    /// The player's pixels as drawn now.
    func pixels() throws -> Data? {
      let bitmap = try #require(player.bitmapImageRepForCachingDisplay(in: player.bounds))
      player.cacheDisplay(in: player.bounds, to: bitmap)
      return bitmap.tiffRepresentation
    }
  }
#endif
