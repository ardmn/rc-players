#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit host animates bounds on its views frame for frame as AndroidX does, asking for frames
  /// until a change lands; a resize and a capture show the layout at once (read via the tree probe).
  @MainActor @Suite struct NativeAppKitSizeAnimationTests {
    @Test func aWidthChangeAnimatesOnTheAppKitViews() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    @Test func theAppKitHostAsksForFramesUntilTheChangeHasLanded() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      // `requestsFrames` is indexed from 0, frames from 1: the write's own frame is at `write - 1`.
      let write = try #require(oracle.hostValueWrites.keys.min())
      try #require(write >= 2, "the oracle has a frame before the write")
      #expect(!run.requestsFrames[write - 2], "nothing changed before the write")
      #expect(run.requestsFrames[write - 1], "the write waits out its one-frame lag")
      #expect(run.requestsFrames[write], "the animation runs")
      #expect(run.requestsFrames.last == false, "the last write has landed")
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: run.bounds) == [])
    }

    @Test func aCaptureAfterAClickAtAnotherSizeShowsTheCaptureSize() throws {
      let click = try NativeMacInputStep.click(at: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeTestDocuments.fillingBox(), viewport: sizeAnimationResizedViewport, steps: [click])

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(
        try tree.bounds(of: NativeTestDocuments.boxID)
          == CGRect(origin: .zero, size: sizeAnimationResizedViewport))
    }

    @Test func aCaptureShowsTheSizeAClickSetWithoutAnimating() throws {
      let click = try NativeMacInputStep.click(at: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeSizeAnimationTestDocuments.boxAsWideAsTheTouch(), steps: [click])

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(try tree.bounds(of: NativeTestDocuments.boxID).width == Self.clickX)
    }

    /// A capture attaches no size animations, so it measures a bound size as it did before them:
    /// the edge button's label row at the width the capture lane measured at b7227bfe.
    @Test func aCaptureMeasuresABoundSizeAsBeforeSizeAnimations() throws {
      let edgeButton = try Data(contentsOf: Self.catalogCorpusDocument(Self.edgeButtonDocumentName))

      let frame = try NativeAppKitWindowController.renderFrame(data: edgeButton, timeSeconds: 0)

      let labelRow = try NativeSizeAnimationTree(frame.tree).bounds(of: Self.edgeButtonLabelRowID)
      #expect(labelRow.width == Self.edgeButtonLabelRowCapturedWidth)
    }

    @Test func aWindowResizeLandsAtOnceOnTheAppKitViews() throws {
      let resized = sizeAnimationResizedViewport
      let session = try NativeSwiftDocumentSession.open(data: NativeTestDocuments.fillingBox())
      let view = try Self.liveView(session)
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
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }

      // The `shownBox` document's box (`NativeTestDocuments.shownBox`), 50 x 50.
      let shownBoxSize = CGSize(width: 50, height: 50)
      // A frame after the first, inside the default spec's 300 ms.
      let secondFrameSeconds: TimeInterval = 0.1

      let shown = try showBox(NativeSwiftVisibility.visible, session: session, view: view, at: 0)
      let shownAsksForFrames = view.requestsLayoutAnimationFrames
      let hidden = try showBox(
        NativeSwiftVisibility.gone, session: session, view: view, at: secondFrameSeconds)

      #expect(shown == CGRect(origin: .zero, size: shownBoxSize))
      #expect(!shownAsksForFrames)
      #expect(hidden == shown)
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// AndroidX reads a measured size from layout's target, not the animated bounds it paints
    /// (Component.layout then `updateComponentValues`), so a box bound to another box's width
    /// animates with it frame for frame instead of chasing it.
    @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let session = try NativeSwiftDocumentSession.open(data: Documents.boxFollowingAMeasuredWidth())
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let writeFrame = try #require(oracle.hostValueWrites.keys.min())

      var widths: [(box: CGFloat, following: CGFloat)] = []
      for (index, clockSeconds) in oracle.documentClockSeconds.enumerated() {
        if index + 1 == writeFrame {
          let written = try #require(oracle.hostValueWrites[writeFrame])
          #expect(session.setFloat(written, for: Documents.measuredBoxWidthName))
        }
        try view.refresh(timeSeconds: clockSeconds, wallClock: .capture)
        let tree = NativeSizeAnimationTree(view.layoutTree())
        widths.append(
          (
            try tree.bounds(of: NativeTestDocuments.boxID).width,
            try tree.bounds(of: Documents.followingBoxID).width
          ))
      }

      #expect(widths.allSatisfy { $0.box == $0.following }, "\(widths)")
      #expect(widths.contains { $0.box != widths[0].box && $0.box != widths.last?.box })
    }

    /// A measured binding is refined inside the frame that measured it, so a document opens at its
    /// measured geometry with no animation from the estimate.
    @Test func aBoxBoundToAMeasuredWidthOpensAtThatWidth() throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let session = try NativeSwiftDocumentSession.open(data: Documents.boxFollowingAMeasuredWidth())
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }

      view.layoutSubtreeIfNeeded()

      let tree = NativeSizeAnimationTree(view.layoutTree())
      #expect(
        try tree.bounds(of: Documents.followingBoxID).width
          == CGFloat(Documents.initialMeasuredBoxWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// A StateLayout branch switch rebuilds the AppKit view tree; an unrelated box animating
    /// meanwhile keeps animating, as it does on AndroidX, whose components are not rebuilt.
    @Test func aStateLayoutSwitchMidAnimationLeavesAnotherBoxAnimating() throws {
      typealias Documents = NativeSizeAnimationTestDocuments
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxBesideAStateLayout(initialWidth: Float(initialWidth)))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let switchFrame = try #require(oracle.hostValueWrites.keys.min()) + Self.framesIntoTheAnimation

      var widths: [CGFloat] = []
      for (index, clockSeconds) in oracle.documentClockSeconds.enumerated() {
        if let written = oracle.hostValueWrites[index + 1] {
          #expect(session.setFloat(written, for: sizeAnimationHostValueName))
        }
        if index + 1 == switchFrame {
          #expect(session.setInteger(1, for: Documents.stateIndexName))
        }
        try view.refresh(timeSeconds: clockSeconds, wallClock: .capture)
        widths.append(
          try NativeSizeAnimationTree(view.layoutTree()).bounds(of: NativeTestDocuments.boxID).width)
      }

      let expected = oracle.expectedBounds.compactMap { $0[NativeTestDocuments.boxID]?.width }
      #expect(
        zip(expected, widths).allSatisfy { abs($0 - $1) <= sizeAnimationBoundsTolerance },
        "expected \(expected), shown \(widths)")
    }

    /// How many frames after the first write the StateLayout switches: mid-animation.
    private static let framesIntoTheAnimation = 2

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

    /// A catalog-corpus edge button whose label row's width is measured (a bound size).
    private static let edgeButtonDocumentName = "edgebutton__ideal__default__compact.rc"
    /// The label row the edge button sizes from its measured label, by its generated id.
    private static let edgeButtonLabelRowID = -9
    /// The label row's width in that document's capture before size animations (b7227bfe).
    private static let edgeButtonLabelRowCapturedWidth: CGFloat = 77

    /// `name` in the repository's catalog corpus (`scripts/rc-catalog-corpus/corpus`).
    private static func catalogCorpusDocument(_ name: String) -> URL {
      URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/rc-catalog-corpus/corpus")
        .appendingPathComponent(name)
    }

    /// Where the tests click, inside the oracle documents' 100 x 100.
    private static let clickX: CGFloat = 60

    /// A live view over `session` with Reduce Motion off, whatever this machine's setting.
    private static func liveView(_ session: NativeSwiftDocumentSession) throws
      -> any NativeMacDocumentFrames
    {
      try NativeAppKitWindowController.makeView(
        session: session, wallClock: .capture, reducesMotion: { false })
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
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      var run = AppKitRun()
      for (index, clockSeconds) in oracle.documentClockSeconds.enumerated() {
        if let written = oracle.hostValueWrites[index + 1] {
          #expect(session.setFloat(written, for: sizeAnimationHostValueName))
        }
        try view.refresh(timeSeconds: clockSeconds, wallClock: .capture)
        for _ in 1..<layoutPassesPerFrame { Self.layOutEveryViewAgain(view) }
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

    /// Lays out every view under `view` again, as a pass that relayouts the whole tree does.
    private static func layOutEveryViewAgain(_ view: NSView) {
      var pending = [view]
      while let next = pending.popLast() {
        next.needsLayout = true
        pending.append(contentsOf: next.subviews)
      }
      view.layoutSubtreeIfNeeded()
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

  extension NativeMacInputStep {
    /// A conformance click step at (`coordinate`, `coordinate`) with the host at `viewport`, in
    /// the corpus's JSON form, which is the only way the lane builds a step.
    static func click(at coordinate: CGFloat, viewport: CGSize) throws -> NativeMacInputStep {
      let step: [String: Any] = [
        "kind": "click", "x": coordinate, "y": coordinate, "width": viewport.width,
        "height": viewport.height,
      ]
      return try JSONDecoder().decode(
        NativeMacInputStep.self, from: JSONSerialization.data(withJSONObject: step))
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
