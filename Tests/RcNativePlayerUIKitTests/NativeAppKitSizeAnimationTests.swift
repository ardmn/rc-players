#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit host plays the session's bounds animations on its own views: each frame it
  /// resolves is laid out through them, frame for frame as AndroidX remote-core does, and it keeps
  /// asking for frames until the change has landed. A host resize and a capture show the layout at
  /// once, as before size animations. Read through the conformance `tree` probe.
  @MainActor @Suite struct NativeAppKitSizeAnimationTests {
    @Test func aWidthChangeAnimatesOnTheAppKitViews() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    @Test func theAppKitHostAsksForFramesUntilTheChangeHasLanded() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      let firstWrite = try #require(oracle.hostValueWrites.keys.min())
      #expect(!run.requestsFrames[firstWrite - 2], "nothing changed before the write")
      #expect(run.requestsFrames[firstWrite - 1], "the write waits out its one-frame lag")
      #expect(run.requestsFrames[firstWrite], "the animation runs")
      #expect(run.requestsFrames.last == false, "the last write has landed")
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    @Test func aCaptureAfterAClickAtAnotherSizeShowsTheCaptureSize() throws {
      let captureSize = CGSize(width: 200, height: 150)
      let click = try Self.click(atX: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeTestDocuments.fillingBox(), viewport: captureSize, steps: [click])

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(
        try tree.bounds(of: NativeTestDocuments.boxID) == CGRect(origin: .zero, size: captureSize))
    }

    @Test func aCaptureShowsTheSizeAClickSetWithoutAnimating() throws {
      let click = try Self.click(atX: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: Self.boxAsWideAsTheTouch(), steps: [click])

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(try tree.bounds(of: NativeTestDocuments.boxID).width == Self.clickX)
    }

    @Test func aWindowResizeLandsAtOnceOnTheAppKitViews() throws {
      let resized = CGSize(width: 200, height: 150)
      let session = try NativeSwiftDocumentSession.open(data: NativeTestDocuments.fillingBox())
      let view = try NativeAppKitWindowController.makeView(session: session, wallClock: .capture)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      // Laid out on a frame before the resize's: a first layout shows at once anyway.
      view.layoutSubtreeIfNeeded()
      try view.refresh(timeSeconds: 0, wallClock: .capture)

      view.frame = NSRect(origin: .zero, size: resized)
      view.layoutSubtreeIfNeeded()

      let tree = NativeSizeAnimationTree(view.layoutTree())
      #expect(
        try tree.bounds(of: NativeTestDocuments.boxID) == CGRect(origin: .zero, size: resized))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// A visibility change shows on the frame it happens on this player, so a shown box lands at
    /// its bounds at once, and a hidden one keeps the frame it had.
    @Test func aBoxShownAndHiddenAgainKeepsItsFrameWithoutAnimating() throws {
      let session = try NativeSwiftDocumentSession.open(data: NativeTestDocuments.shownBox())
      let view = try NativeAppKitWindowController.makeView(session: session, wallClock: .capture)
      let window = Self.window(showing: view)
      defer { Self.close(window) }

      let shown = try showBox(NativeSwiftVisibility.visible, session: session, view: view, at: 0)
      let shownAsksForFrames = view.requestsLayoutAnimationFrames
      let hidden = try showBox(
        NativeSwiftVisibility.gone, session: session, view: view, at: Self.secondFrameSeconds)

      #expect(shown == CGRect(origin: .zero, size: Self.shownBoxSize))
      #expect(!shownAsksForFrames)
      #expect(hidden == shown)
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// The `shownBox` document's box, 50 x 50 (`NativeTestDocuments.box`).
    private static let shownBoxSize = CGSize(width: 50, height: 50)
    /// A frame after the first, inside the default spec's 300 ms.
    private static let secondFrameSeconds: TimeInterval = 0.1

    /// Writes `visibility` to the `shownBox` document, resolves the frame at `timeSeconds` and
    /// returns the box's frame in the view.
    private func showBox(
      _ visibility: Int, session: NativeSwiftDocumentSession, view: any NativeMacDocumentFrames,
      at timeSeconds: TimeInterval
    ) throws -> CGRect {
      #expect(session.setInteger(visibility, for: NativeTestDocuments.shownName))
      try view.refresh(timeSeconds: timeSeconds, wallClock: .capture)
      return try NativeSizeAnimationTree(view.layoutTree()).bounds(of: NativeTestDocuments.boxID)
    }

    /// Where the tests click, inside the oracle documents' 100 x 100.
    private static let clickX: CGFloat = 60

    /// A conformance click step at (`x`, `x`) with the host at `viewport`.
    private static func click(atX x: CGFloat, viewport: CGSize) throws -> NativeMacInputStep {
      let step: [String: Any] = [
        "kind": "click", "x": x, "y": x, "width": viewport.width, "height": viewport.height,
      ]
      return try JSONDecoder().decode(
        NativeMacInputStep.self, from: JSONSerialization.data(withJSONObject: step))
    }

    /// A 100 x 100 document whose box (`NativeTestDocuments.boxID`) is as wide as the last
    /// touch's x and 10 tall.
    private static func boxAsWideAsTheTouch() -> Data {
      typealias Op = NativeSwiftWireOpcode
      let touchX = Float(
        bitPattern: NativeSwiftFloatExpression.referenceWord(
          UInt32(NativeSwiftSystemVariables.touchX)))
      let wire = NativeTestWire()
      wire.header(
        width: Int(sizeAnimationDocumentSize.width), height: Int(sizeAnimationDocumentSize.height))
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutBox).int(NativeTestDocuments.boxID).int(-1).int(1).int(1)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(touchX)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(10)
      wire.u8(Op.layoutContent).int(NativeTestDocuments.boxID + 100)
      for _ in 0..<3 { wire.u8(Op.containerEnd) }
      return wire.data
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
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      var run = AppKitRun()
      for (index, clockSeconds) in oracle.documentClockSeconds.enumerated() {
        if let written = oracle.hostValueWrites[index + 1] {
          #expect(session.setFloat(written, for: sizeAnimationHostValueName))
        }
        try view.refresh(timeSeconds: clockSeconds, wallClock: .capture)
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
      let tree = NativeSizeAnimationTree(view.layoutTree())
      return try componentIDs.reduce(into: [:]) { bounds, componentID in
        bounds[componentID] = try tree.bounds(of: componentID)
      }
    }

    /// A borderless window showing `view` at the oracle documents' size.
    private static func window(showing view: NSView) -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: sizeAnimationDocumentSize),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = view
      view.frame = NSRect(origin: .zero, size: sizeAnimationDocumentSize)
      return window
    }

    private static func close(_ window: NSWindow) {
      window.contentView = nil
      window.close()
    }
  }

  /// The conformance `tree` probe's nodes, by component id.
  private struct NativeSizeAnimationTree {
    let nodes: [[String: Any]]

    init(_ nodes: [[String: Any]]) { self.nodes = nodes }

    /// The bounds the probe reports for `componentID`.
    func bounds(of componentID: Int) throws -> CGRect {
      let node = try #require(nodes.first { $0["id"] as? Int == componentID })
      return CGRect(
        x: try #require(node["x"] as? Double), y: try #require(node["y"] as? Double),
        width: try #require(node["width"] as? Double),
        height: try #require(node["height"] as? Double))
    }
  }
#endif
