#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The AppKit host animates bounds on its views frame for frame as AndroidX does, asking for frames
  /// until a change lands; a resize and a capture show the layout at once (read via the tree probe).
  @MainActor @Suite(.serialized) struct NativeAppKitSizeAnimationTests {
    @Test func aWidthChangeAnimatesOnTheAppKitViews() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      #expect(
        sizeAnimationMismatches(
          expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: run.bounds) == [])
    }

    @Test func theAppKitHostAsksForFramesUntilTheChangeHasLanded() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle)

      // `requestsFrames` is indexed from 0, frames from 1: the write's own frame is at `write - 1`.
      let write = try #require(oracle.hostValueWrites.keys.min())
      try #require(write >= 2, "the oracle has a frame before the write")
      #expect(!run.requestsFrames[write - 2], "nothing changed before the write")
      #expect(run.requestsFrames[write - 1], "the write's own frame starts the animation")
      #expect(run.requestsFrames.last == false, "the last write has landed")
    }

    @Test func layingEveryFrameOutAgainDoesNotChangeTheAnimation() throws {
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)

      let run = try playOnAppKit(oracle, layoutPassesPerFrame: 2)

      #expect(
        sizeAnimationMismatches(
          expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: run.bounds) == [])
    }

    @Test func aCaptureAfterAClickAtAnotherSizeShowsTheCaptureSize() throws {
      let click = try NativeMacInputStep.click(at: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeTestDocuments.fillingBox(), viewport: sizeAnimationResizedViewport,
        steps: [click], hostConditions: Self.activeHost)

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(
        try tree.bounds(of: NativeTestDocuments.boxID)
          == CGRect(origin: .zero, size: sizeAnimationResizedViewport))
    }

    @Test func aCaptureShowsTheSizeAClickSetWithoutAnimating() throws {
      let click = try NativeMacInputStep.click(at: Self.clickX, viewport: sizeAnimationDocumentSize)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: NativeSizeAnimationTestDocuments.boxAsWideAsTheTouch(), steps: [click],
        hostConditions: Self.activeHost)

      let tree = NativeSizeAnimationTree(frame.tree)
      #expect(try tree.bounds(of: NativeTestDocuments.boxID).width == Self.clickX)
    }

    /// A capture attaches no size animations, so the edge button's label row is laid out at its
    /// measured label's width, centred in the button (AndroidX RowLayout wraps its children and
    /// BoxLayout centres them), not at a size an animation shows.
    @Test func aCaptureLaysABoundSizeOutAtItsMeasuredWidth() throws {
      let edgeButton = try Data(contentsOf: Self.catalogCorpusDocument(Self.edgeButtonDocumentName))

      let frame = try NativeAppKitWindowController.renderFrame(
        data: edgeButton, timeSeconds: 0, hostConditions: Self.activeHost)

      let tree = NativeSizeAnimationTree(frame.tree)
      let label = try tree.bounds(of: Self.edgeButtonLabelID)
      let labelRow = try tree.bounds(of: Self.edgeButtonLabelRowID)
      let button = try tree.bounds(of: Self.edgeButtonID)
      #expect(label.width > 0, "the label is measured")
      #expect(labelRow.width == label.width)
      #expect(labelRow.minX == (button.width - labelRow.width) / 2)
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

    /// A visibility change shows on the frame it happens on this player: a box shown again at
    /// another width shows that width at once, and a hidden box keeps the frame it had.
    @Test func aBoxShownAgainAtAnotherWidthShowsItAtOnce() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let shown = try boxFrame(in: view)

      let hidden = try showBox(
        NativeSwiftVisibility.gone, session: session, view: view, atFrame: 1)
      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      let shownAgain = try showBox(
        NativeSwiftVisibility.visible, session: session, view: view, atFrame: 2)

      #expect(hidden == shown)
      #expect(shownAgain.width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// With no window the frame driver is idle, so a write shows at once instead of waiting for
    /// frames that never come (the UIKit player does the same).
    @Test func aWriteToAViewWithoutAWindowShowsAtOnce() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let view = try Self.liveView(session)
      view.frame = NSRect(origin: .zero, size: sizeAnimationDocumentSize)
      view.layoutSubtreeIfNeeded()

      let shown = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)

      #expect(shown.width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// An inactive app's frame driver is idle too, so a write shows at once there as well.
    @Test func aWriteWhileTheAppIsInactiveShowsAtOnce() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let inactiveApp = NativeMacHostConditions(
        reducesMotion: { false }, isAppActive: { false }, systemSeconds: Self.stillSystemClock)
      let view = try Self.liveView(session, hostConditions: inactiveApp)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      let shown = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)

      #expect(shown.width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// Under Reduce Motion a write shows on its own frame without animating, as AndroidX with
    /// animations off (Component.java:777).
    @Test func underReduceMotionAWriteShowsOnItsOwnFrame() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let reduceMotion = NativeMacHostConditions(
        reducesMotion: { true }, isAppActive: { true }, systemSeconds: Self.stillSystemClock)
      let view = try Self.liveView(session, hostConditions: reduceMotion)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      let shown = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)

      #expect(shown.width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// The AppKit document clock pauses under Reduce Motion, which could never finish a running
    /// animation, so turning Reduce Motion on lands it on the next frame.
    @Test func turningReduceMotionOnMidAnimationLandsIt() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let reduceMotion = NativeTestSwitch()
      let conditions = NativeMacHostConditions(
        reducesMotion: { reduceMotion.isOn }, isAppActive: { true },
        systemSeconds: Self.stillSystemClock)
      let view = try Self.liveView(session, hostConditions: conditions)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      _ = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)
      try view.refresh(timeSeconds: Self.frameSeconds(2), wallClock: .capture)
      let midAnimation = try boxFrame(in: view).width

      reduceMotion.isOn = true
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)

      #expect(midAnimation != CGFloat(Self.writtenWidth), "the animation was running")
      #expect(try boxFrame(in: view).width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// An inactive app stops the frames a running animation needs; AndroidX's system clock would
    /// have ended it meanwhile (RemoteComposeView.java:1351, RemoteComposePlayer.kt:232), so it
    /// lands at once.
    @Test func theAppGoingInactiveMidAnimationLandsIt() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let appIsInactive = NativeTestSwitch()
      let conditions = NativeMacHostConditions(
        reducesMotion: { false }, isAppActive: { !appIsInactive.isOn },
        systemSeconds: Self.stillSystemClock)
      let view = try Self.liveView(session, hostConditions: conditions)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      _ = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)
      try view.refresh(timeSeconds: Self.frameSeconds(2), wallClock: .capture)
      let midAnimation = try boxFrame(in: view).width

      appIsInactive.isOn = true
      NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)

      #expect(midAnimation != CGFloat(Self.writtenWidth), "the animation was running")
      #expect(try boxFrame(in: view).width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// Leaving the window stops its frames as well, so a running animation lands at once.
    @Test func leavingTheWindowMidAnimationLandsIt() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let view = try Self.liveView(session, hostConditions: Self.activeHost)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      _ = try write(Self.writtenWidth, to: session, view: view, atFrame: 1)
      try view.refresh(timeSeconds: Self.frameSeconds(2), wallClock: .capture)
      let midAnimation = try boxFrame(in: view).width

      view.removeFromSuperview()

      #expect(midAnimation != CGFloat(Self.writtenWidth), "the animation was running")
      #expect(try boxFrame(in: view).width == CGFloat(Self.writtenWidth))
    }

    /// A write's frame drives the display link until the animation lands; the frame it lands on
    /// idles the driver, so no display-link frame resolves after it.
    @Test func theFrameDriverRunsTheDisplayLinkUntilTheChangeLands() async throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let view = try Self.liveView(session, hostConditions: Self.activeHost)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let writeSeconds = Self.secondsTheViewsOwnClockDoesNotReach

      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: writeSeconds, wallClock: .capture)
      await Self.drainMainQueue()
      let modeWhileAnimating = view.frameDriverMode
      try view.refresh(
        timeSeconds: writeSeconds + Self.frameSeconds(Self.settledFrame), wallClock: .capture)

      #expect(modeWhileAnimating == .displayLink)
      #expect(view.frameDriverMode == .idle, "the frame the change lands on asks for no other")
    }

    /// A host that resolves every frame at one document time does not hold a motion: it ends on
    /// the system clock, as AndroidX times motions (RemoteComposeView.java:1351,
    /// RemoteComposePlayer.kt:232).
    @Test func aHostRenderingAtOneTimeStillEndsAMotion() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxWithAHostWidthAndVisibility())
      let systemClock = NativeTestSystemClock()
      let conditions = NativeMacHostConditions(
        reducesMotion: { false }, isAppActive: { true }, systemSeconds: { systemClock.seconds })
      let view = try Self.liveView(session, hostConditions: conditions)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let writeFrame = 1
      _ = try write(Self.writtenWidth, to: session, view: view, atFrame: writeFrame)

      systemClock.seconds += Self.defaultMotionSeconds
      try view.refresh(timeSeconds: Self.frameSeconds(writeFrame), wallClock: .capture)

      #expect(try boxFrame(in: view).width == CGFloat(Self.writtenWidth))
      #expect(!view.requestsLayoutAnimationFrames)
    }

    /// AndroidX reads a measured size from layout's target, not the animated bounds it paints
    /// (Component.layout then `updateComponentValues`), so a box bound to another box's width
    /// animates with it frame for frame instead of chasing it.
    @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxFollowingAMeasuredWidth())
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
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxFollowingAMeasuredWidth())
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
      let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
      let initialWidth = try #require(oracle.expectedBounds.first?[NativeTestDocuments.boxID]).width
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.boxBesideAStateLayout(initialWidth: Float(initialWidth)))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      let switchFrame =
        try #require(oracle.hostValueWrites.keys.min()) + Self.framesIntoTheAnimation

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
          try NativeSizeAnimationTree(view.layoutTree()).bounds(of: NativeTestDocuments.boxID).width
        )
      }

      let expected = oracle.expectedBoundsWithWritesOnTheirOwnFrame.compactMap {
        $0[NativeTestDocuments.boxID]?.width
      }
      #expect(
        zip(expected, widths).allSatisfy { abs($0 - $1) <= sizeAnimationBoundsTolerance },
        "expected \(expected), shown \(widths)")
    }

    /// AndroidX lays a text's lines out in its target size (TextLayout.java:520-540) and animates
    /// only the box painted around them, so its lines do not reflow mid-animation.
    @Test func aSizeAnimatingTextBreaksItsLinesAtTheTargetWidth() throws {
      let session = try NativeSwiftDocumentSession.open(data: Documents.textWithAHostWidth())
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)
      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width > settled.text.width, "the text's box still animates")
      #expect(midAnimation.label.size == settled.label.size)
    }

    /// Once its animation ends, a clipped label gives up the layer its mask needed and draws into
    /// its parent's layer again, as a label that never animated does.
    @Test func aLabelWhoseClipEndedDrawsIntoItsParentsLayerAgain() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWithAHostWidth(alignment: .center))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()
      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)

      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      #expect(midAnimation.labelOwnsLayer)
      #expect(!settled.labelOwnsLayer)
    }

    /// AndroidX aligns a size-animating text's lines in the box it is animating through and clips
    /// them to it (TextLayout.java:339-367, CoreText.java:533-567).
    @Test func aSizeAnimatingTextIsAlignedAndClippedInItsAnimatedBox() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWithAHostWidth(alignment: .center))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)
      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      // TextLayout centres the block by half the content width it does not fill.
      let centringShift = (midAnimation.text.width - settled.text.width) / 2
      let shift = midAnimation.label.minX - settled.label.minX
      #expect(abs(shift - centringShift) <= sizeAnimationBoundsTolerance, "shift \(shift)")
      let clip = try #require(midAnimation.clip, "the text clips to its animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
      #expect(settled.clip == nil, "settled text clips to its label only")
    }

    /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
    /// and clips it to that box (TextLayout.java:339-361).
    @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWithAHostWidth(alignment: .right))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      #expect(session.setFloat(Self.grownWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)
      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width < settled.text.width, "the text's box still grows")
      let shift = midAnimation.label.maxX - settled.label.maxX
      let shownWidthShortfall = midAnimation.text.width - settled.text.width
      #expect(abs(shift - shownWidthShortfall) <= sizeAnimationBoundsTolerance, "shift \(shift)")
      let clip = try #require(midAnimation.clip, "the text clips to its animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
    }

    /// AndroidX clips a text it paints as one run wider than its animated box even when its
    /// overflow is visible (TextLayout.java:368-378, CoreText.java:562-572).
    @Test func aSizeAnimatingVisibleOverflowTextClipsItsOneRunToItsAnimatedBox() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWithAHostWidth(
          overflow: NativeSwiftTextOverflow.visible, maximumLines: 1))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)
      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      let clip = try #require(midAnimation.clip, "the run clips to the animated box")
      #expect(clip == CGRect(origin: .zero, size: midAnimation.text.size))
      #expect(settled.clip == nil, "a settled visible overflow stays unclipped")
    }

    /// AndroidX leaves a visible-overflow text it lays out as wrapping lines unclipped while its
    /// box animates (TextLayout.java:355-366, CoreText.java:549-560).
    @Test func aSizeAnimatingVisibleOverflowTextKeepsItsWrappedLinesUnclipped() throws {
      let session = try NativeSwiftDocumentSession.open(
        data: Documents.textWithAHostWidth(overflow: NativeSwiftTextOverflow.visible))
      let view = try Self.liveView(session)
      let window = Self.window(showing: view)
      defer { Self.close(window) }
      view.layoutSubtreeIfNeeded()

      #expect(session.setFloat(Self.writtenWidth, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(1), wallClock: .capture)
      let midAnimation = try textAndLabelFrames(
        in: view, atFrame: 1 + Self.framesIntoTheAnimation)
      let settled = try textAndLabelFrames(in: view, atFrame: Self.settledFrame)

      #expect(midAnimation.text.width > settled.text.width, "the text's box still animates")
      #expect(midAnimation.clip == nil)
    }

    /// How many frames after the first write the StateLayout switches: mid-animation.
    private static let framesIntoTheAnimation = 2

    typealias Documents = NativeSizeAnimationTestDocuments

    /// A 60 Hz display's frame rate, which the oracles were recorded at.
    private static let framesPerSecond: TimeInterval = 60

    /// The width the tests write: any other than `Documents.initialMeasuredBoxWidth`.
    private static let writtenWidth: Float = 40
    /// A width wider than `Documents.initialMeasuredBoxWidth` that the document still holds.
    private static let grownWidth = Float(sizeAnimationDocumentSize.width)

    /// An app that is active and does not reduce motion, whatever the test runner's state.
    private static let activeHost = NativeMacHostConditions(
      reducesMotion: { false }, isAppActive: { true }, systemSeconds: stillSystemClock)
    /// A 60 Hz frame one second in, after any default-spec animation has ended.
    private static let settledFrame = Int(framesPerSecond)
    /// The default spec's motion duration (`AnimationSpec.java`), in seconds.
    private static let defaultMotionSeconds =
      TimeInterval(NativeSwiftAnimationSpec.default.motionDuration) / millisecondsPerSecond
    private static let millisecondsPerSecond: TimeInterval = 1_000
    /// A system clock that never moves, so motions run on the document time the test sets alone.
    private static let stillSystemClock: @MainActor () -> TimeInterval = { 0 }
    /// A document time an hour in, which the view's own clock, read by its display-link frames,
    /// does not reach during a test: such a frame goes back in time and cannot land a motion.
    private static let secondsTheViewsOwnClockDoesNotReach: TimeInterval = 3_600

    /// Returns once the main queue has run everything queued before this call.
    private static func drainMainQueue() async {
      await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
      }
    }

    /// The document time of 60 Hz frame `frame`, inside the default spec's 300 ms for frame < 18.
    private static func frameSeconds(_ frame: Int) -> TimeInterval {
      TimeInterval(frame) / framesPerSecond
    }

    /// Writes `visibility` to the integer named `NativeTestDocuments.shownName`, resolves frame
    /// `frame` and returns the box's frame in the view.
    private func showBox(
      _ visibility: Int, session: NativeSwiftDocumentSession, view: any NativeMacDocumentFrames,
      atFrame frame: Int
    ) throws -> CGRect {
      #expect(session.setInteger(visibility, for: NativeTestDocuments.shownName))
      try view.refresh(timeSeconds: Self.frameSeconds(frame), wallClock: .capture)
      return try boxFrame(in: view)
    }

    /// Writes `width` to the float named `Documents.measuredBoxWidthName`, resolves frame `frame`
    /// and returns the box's frame in the view.
    private func write(
      _ width: Float, to session: NativeSwiftDocumentSession, view: any NativeMacDocumentFrames,
      atFrame frame: Int
    ) throws -> CGRect {
      #expect(session.setFloat(width, for: Documents.measuredBoxWidthName))
      try view.refresh(timeSeconds: Self.frameSeconds(frame), wallClock: .capture)
      return try boxFrame(in: view)
    }

    /// Resolves frame `frame` and returns `Documents.textID`'s frame in the tree probe, the frame
    /// of the label showing `Documents.wrappingText`, that label's clip beyond its own bounds in
    /// the text's coordinates, and whether the label asked for a layer of its own.
    private func textAndLabelFrames(
      in view: any NativeMacDocumentFrames, atFrame frame: Int
    ) throws -> (text: CGRect, label: CGRect, clip: CGRect?, labelOwnsLayer: Bool) {
      try view.refresh(timeSeconds: Self.frameSeconds(frame), wallClock: .capture)
      var pending: [NSView] = [view]
      var label: NSTextField?
      while label == nil, let next = pending.popLast() {
        label = (next as? NSTextField).flatMap {
          $0.stringValue == Documents.wrappingText ? $0 : nil
        }
        pending.append(contentsOf: next.subviews)
      }
      let text = try NativeSizeAnimationTree(view.layoutTree()).bounds(of: Documents.textID)
      let shownLabel = try #require(label)
      let clip = shownLabel.layer?.mask.map {
        shownLabel.convert($0.frame, to: shownLabel.superview)
      }
      return (text, shownLabel.frame, clip, shownLabel.wantsLayer)
    }

    /// `NativeTestDocuments.boxID`'s frame in the view's tree probe.
    private func boxFrame(in view: any NativeMacDocumentFrames) throws -> CGRect {
      try NativeSizeAnimationTree(view.layoutTree()).bounds(of: NativeTestDocuments.boxID)
    }

    /// A catalog-corpus edge button whose label row's width is measured (a bound size).
    private static let edgeButtonDocumentName = "edgebutton__ideal__default__compact.rc"
    /// The edge button's ids as that document's generator numbers them: its label text, the row
    /// wrapping it, and the button box the row is centred in.
    private static let edgeButtonLabelID = -9
    private static let edgeButtonLabelRowID = -7
    private static let edgeButtonID = -5

    /// `name` in the repository's catalog corpus (`scripts/rc-catalog-corpus/corpus`).
    private static func catalogCorpusDocument(_ name: String) -> URL {
      URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/rc-catalog-corpus/corpus")
        .appendingPathComponent(name)
    }

    /// Where the tests click, inside the oracle documents' 100 x 100.
    private static let clickX: CGFloat = 60

    /// A live view over `session` in an active app with Reduce Motion off, whatever this
    /// machine's state (a test runner is never the active app).
    private static func liveView(
      _ session: NativeSwiftDocumentSession,
      hostConditions: NativeMacHostConditions = Self.activeAppWithMotion,
      animatesLayout: Bool = true
    ) throws -> any NativeMacDocumentFrames {
      try NativeAppKitWindowController.makeView(
        session: session, wallClock: .capture, hostConditions: hostConditions,
        animatesLayout: animatesLayout)
    }

    private static let activeAppWithMotion = NativeMacHostConditions(
      reducesMotion: { false }, isAppActive: { true }, systemSeconds: stillSystemClock)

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

  /// A host setting a test turns on mid-test, read on the main actor.
  @MainActor private final class NativeTestSwitch {
    var isOn = false
  }

  /// A system clock that moves only when a test moves it.
  @MainActor private final class NativeTestSystemClock {
    var seconds: TimeInterval = 0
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
