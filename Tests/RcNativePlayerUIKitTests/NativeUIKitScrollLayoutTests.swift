#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// The UIKit player refines a frame on a copy of its session, so the scroll extents its layout
  /// measures reach the live session as an input of their own.
  @MainActor @Suite(.serialized) struct NativeUIKitScrollLayoutTests {
    /// How much wider a wrap-content pager is laid out again: enough that its overflow drops below
    /// the last page's start, which capped it, so its maximum offset changes.
    private static let pagerWidening: CGFloat = 300
    /// Where the tests click: any click is an input that moves the live session on.
    private static let origin: Float = 0

    /// The frame the handed layout produces lays out to the same extents, which are not sent again.
    @Test func theLiveSessionIsHandedTheScrollLayoutOnce() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      #expect(player.handedLayouts.count == 1)
      let handed = try #require(player.handedLayouts.first?.values.first)
      let kotlinReadout = try ScrollMetricsDocument.paged.kotlinReadout
      #expect(points(handed.maximumOffset) == kotlinReadout.maximumOffset)
      #expect(points(handed.contentDimension) == kotlinReadout.contentLength)
    }

    /// Wrap-content sizing lays the root out at its content height instead of scaling the declared
    /// size, and the pager's horizontal extents it hands over are still the Kotlin player's.
    @Test func wrapContentSizingHandsOverTheSameScrollLayout() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutWrappingContent()
      let handed = try #require(player.handedLayouts.last?.values.first)
      let kotlinReadout = try ScrollMetricsDocument.paged.kotlinReadout
      #expect(points(handed.maximumOffset) == kotlinReadout.maximumOffset)
      #expect(points(handed.contentDimension) == kotlinReadout.contentLength)
    }

    /// A scroll layout still queued when the scene goes to the background does not make the player
    /// reopen the document from its bytes; the layout is offered again once it is active.
    @Test func aQueuedScrollLayoutDoesNotReopenTheDocumentOnBackground() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.openAndQueueTheScrollLayout()
      player.moveToBackgroundAndBack()
      #expect(!player.isReopening)
      try await player.waitForTheScrollLayout()
    }

    /// A layout the player refused (a background scene, a full input queue) is offered again on the
    /// next pass, and once taken it is not resent. The first pass refines the estimate and offers
    /// only the refined, settled layout, which is refused; the second is taken; then nothing.
    @Test func aRefusedScrollLayoutIsOfferedAgain() async throws {
      let offersPerPass = try await scrollLayoutOffersPerPass(
        of: .paged, layoutPasses: 4, playerAnswers: [false, true])

      #expect(offersPerPass == [1, 1, 0, 0])
    }

    /// A frame of a document that reads a scroll extent, laid out to the extents the session
    /// already holds, costs its own resolve and no refinement. The frame shown before it is copied
    /// once, as the frame changes the session, so a resize can still refine it.
    @Test func eachFrameWithNoExtentChangeCostsOneResolveAndOneCopy() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let frameTimes: [TimeInterval] = [1, 2]
      let before = try player.work

      for frameTime in frameTimes { try await player.renderAFrame(at: frameTime) }

      let after = try player.work
      #expect(after.resolves - before.resolves == frameTimes.count)
      #expect(after.copies - before.copies == frameTimes.count)
    }

    /// Frames that arrive faster than layout are each copied once, when the next one is resolved,
    /// as is the frame shown before them: a refinement of a frame not laid out yet has its session.
    @Test func framesFasterThanLayoutAreCopiedOnceEach() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let frameCount = 3
      let before = try player.work

      try await player.renderFramesWithoutLayout(frameCount, from: 1)

      let after = try player.work
      #expect(after.copies - before.copies == frameCount)
    }

    /// A layout that changes the extents costs two resolves: the refinement that shows them at
    /// once, on the one copy it makes, and the frame the session installs with them, which is not
    /// refined again.
    @Test func anExtentChangeCostsTwoResolves() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutWrappingContent()
      let before = try player.work
      let maximumBefore = player.handedLayouts.last?.values.first?.maximumOffset

      try await player.resize(toWidth: try widerPagerWidth())

      let after = try player.work
      #expect(player.handedLayouts.last?.values.first?.maximumOffset != maximumBefore)
      #expect(after.resolves - before.resolves == 2)
      #expect(after.copies - before.copies == 1)
    }

    /// The frame an extent change brings is installed like any input's: validated, reporting its
    /// diagnostics, with its frame schedule (an animation the extents start keeps running).
    @Test func anExtentChangeInstallsAFrame() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutWrappingContent()
      let installedBefore = player.installedFrames
      let reportedBefore = player.reportedDiagnostics

      try await player.resize(toWidth: try widerPagerWidth())

      #expect(player.installedFrames - installedBefore == 1)
      #expect(player.reportedDiagnostics - reportedBefore == 1)
    }

    /// A second layout handed over while the first still waits in the queue joins it: the session
    /// applies one input holding the latest.
    @Test func consecutiveScrollLayoutsQueueAsOneInput() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.openAndQueueTheScrollLayout(wrappingContent: true)
      #expect(player.queuedInputCount == 1)

      player.layOutAgain(atWidth: try widerPagerWidth())

      #expect(player.queuedInputCount == 1)
      try await player.waitForTheScrollLayout()
      #expect(player.appliedScrollLayoutInputs == 1)
    }

    /// The layout the session already holds, handed over again as shown, costs nothing.
    @Test func anUnchangedScrollLayoutCostsNoResolve() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let held = try #require(player.handedLayouts.last)
      let before = try player.work

      try await player.queueAndSettle([
        .scrollLayout(NativeScrollLayoutHandOff(measurements: held, isShown: true))
      ])

      let after = try player.work
      #expect(after.resolves - before.resolves == 0)
      #expect(after.copies - before.copies == 0)
    }

    /// A frame queued behind nothing but a scroll layout is installed: the layout may bring no
    /// frame of its own, so skipping it would leave the input it showed off the screen.
    @Test func aFrameQueuedBehindOnlyAScrollLayoutIsInstalled() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let held = try #require(player.handedLayouts.last)
      let installedBefore = player.installedFrames

      try await player.queueAndSettle([
        .clickAreas(x: 0, y: 0), .clickAreas(x: 0, y: 0),
        .scrollLayout(NativeScrollLayoutHandOff(measurements: held, isShown: true)),
      ])

      #expect(player.installedFrames - installedBefore == 1)
    }

    /// Back from the background, the view hands its layout over asking for a frame, since one the
    /// background dropped may have been the only one that showed it.
    @Test func returningFromTheBackgroundInstallsAFrame() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let installedBefore = player.installedFrames

      try await player.returnFromTheBackground()

      #expect(player.installedFrames - installedBefore == 1)
    }

    /// A frame whose session moved on before the view laid it out is refined on the copy taken
    /// for it, so the view shows its layout at once and hands it over as shown.
    @Test func aFrameWhoseSessionMovedOnIsStillRefined() async throws {
      let document = ScrollMetricsDocument.paged
      let (engine, frame) = try await NativePlayerEngine.open(
        data: document.encodedBytes,
        maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
      var handOffs: [NativeScrollLayoutHandOff] = []
      let view = try documentView(of: frame, sizedAs: document) { handOff in
        handOffs.append(handOff)
        return true
      }
      _ = try await engine.frame(at: 1, wallClock: nil)

      view.layoutIfNeeded()

      #expect(engine.workCount.copies == 1)
      #expect(handOffs.map(\.isShown) == [true])
    }

    /// What moves the live session on while the view still shows the frame before it.
    enum SessionChange: CaseIterable, Sendable {
      /// An input is applied; its frame is not installed yet.
      case input
      /// The next frame is resolved; it is not installed yet.
      case nextFrame
    }

    /// A rotation after the live session moved on, before the frame that moved it is shown, still
    /// refines the shown frame: the new extents show at once, as in the frame the new layout brings.
    @Test(arguments: SessionChange.allCases)
    func aResizeAfterTheSessionMovesOnShowsTheNewExtentsAtOnce(_ change: SessionChange)
      async throws
    {
      let player = try await EngineDrivenDocumentView(settling: .paged)
      switch change {
      case .input: _ = try await player.engine.apply(.clickAreas(x: Self.origin, y: Self.origin))
      case .nextFrame: _ = try await player.engine.frame(at: 1, wallClock: nil)
      }
      let readoutBeforeResize = player.shownTexts

      player.widen(by: Self.pagerWidening)
      let readoutAtOnce = player.shownTexts
      try await player.showTheFrameOfTheLatestLayout()

      #expect(readoutAtOnce != readoutBeforeResize)
      #expect(readoutAtOnce == player.shownTexts)
    }

    /// The paged fixture's width widened by ``pagerWidening``.
    private func widerPagerWidth() throws -> CGFloat {
      try ScrollMetricsDocument.paged.size.width + Self.pagerWidening
    }

    /// How many times a document view of `document` offers its scroll layout on each of
    /// `layoutPasses` passes when the player answers the first offers with `playerAnswers` and
    /// accepts the rest.
    private func scrollLayoutOffersPerPass(
      of document: ScrollMetricsDocument, layoutPasses: Int, playerAnswers: [Bool]
    ) async throws -> [Int] {
      let (_, frame) = try await NativePlayerEngine.open(
        data: document.encodedBytes,
        maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
      var answers = playerAnswers
      var offers = 0
      let view = try documentView(of: frame, sizedAs: document) { _ in
        offers += 1
        return answers.isEmpty ? true : answers.removeFirst()
      }
      return (0..<layoutPasses).map { _ in
        let offersBefore = offers
        view.setNeedsLayout()
        view.layoutIfNeeded()
        return offers - offersBefore
      }
    }
  }
#endif
