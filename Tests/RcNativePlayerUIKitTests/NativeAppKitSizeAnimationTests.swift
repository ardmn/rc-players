#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// The AppKit host plays the session's bounds animations on its own views: each frame it
  /// resolves is laid out through them, frame for frame as AndroidX remote-core does, and it keeps
  /// asking for frames until the change has landed. Read through the conformance `tree` probe.
  @MainActor @Suite struct NativeAppKitSizeAnimationTests {
    @Test func aWidthChangeAnimatesOnTheAppKitViews() throws {
      let oracle = try NativeSizeAnimationOracle.load("width-step100")

      let run = try playOnAppKit(oracle)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    @Test func theAppKitHostAsksForFramesUntilTheChangeHasLanded() throws {
      let oracle = try NativeSizeAnimationOracle.load("width-step100")

      let run = try playOnAppKit(oracle)

      let firstWrite = try #require(oracle.hostValueWrites.keys.min())
      #expect(!run.requestsFrames[firstWrite - 2], "nothing changed before the write")
      #expect(run.requestsFrames[firstWrite - 1], "the write waits out its one-frame lag")
      #expect(run.requestsFrames[firstWrite], "the animation runs")
      #expect(run.requestsFrames.last == false, "the last write has landed")
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load("width-step100")

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    /// What one AppKit run showed: each oracle component's bounds on each frame, and whether the
    /// view asked for another frame after it.
    private struct AppKitRun {
      var bounds: [[Int: CGRect]] = []
      var requestsFrames: [Bool] = []
    }

    /// Plays `oracle` on an AppKit document view over a session the test owns, as a host that
    /// writes named values does: each write goes to the session, then the view resolves and lays
    /// out the frame at the oracle's clock, `layoutPassesPerFrame` times.
    private func playOnAppKit(
      _ oracle: NativeSizeAnimationOracle, layoutPassesPerFrame: Int = 1
    ) throws -> AppKitRun {
      let session = try NativeSwiftDocumentSession.open(data: oracle.documentData())
      let view = try NativeAppKitWindowController.makeView(session: session, wallClock: .capture)
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: sizeAnimationDocumentSize),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer {
        window.contentView = nil
        window.close()
      }
      window.contentView = view
      view.frame = NSRect(origin: .zero, size: sizeAnimationDocumentSize)
      var run = AppKitRun()
      for (index, clockMillis) in oracle.documentClockMillis.enumerated() {
        if let written = oracle.hostValueWrites[index + 1] {
          #expect(session.setFloat(written, for: sizeAnimationHostValueName))
        }
        try view.refresh(
          timeSeconds: TimeInterval(clockMillis) / millisecondsPerSecond, wallClock: .capture)
        for _ in 1..<layoutPassesPerFrame {
          view.needsLayout = true
          view.layoutSubtreeIfNeeded()
        }
        run.bounds.append(try shownBounds(of: oracle.expectedBounds[index].keys, in: view))
        run.requestsFrames.append(view.requestsLayoutAnimationFrames)
      }
      return run
    }

    /// `componentIDs`' bounds in the view's tree probe.
    private func shownBounds(
      of componentIDs: some Collection<Int>, in view: any NativeMacDocumentFrames
    ) throws -> [Int: CGRect] {
      let tree = view.layoutTree()
      return try componentIDs.reduce(into: [:]) { bounds, componentID in
        let node = try #require(tree.first { $0["id"] as? Int == componentID })
        bounds[componentID] = CGRect(
          x: try #require(node["x"] as? Double), y: try #require(node["y"] as? Double),
          width: try #require(node["width"] as? Double),
          height: try #require(node["height"] as? Double))
      }
    }
  }
#endif
