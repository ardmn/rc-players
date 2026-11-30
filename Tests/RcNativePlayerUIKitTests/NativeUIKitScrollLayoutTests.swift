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
    /// already holds, costs its own resolve and nothing else: no refinement, and no session copy,
    /// neither for the view nor when the next frame changes the session.
    @Test func aFrameWithNoExtentChangeCostsOneResolveAndNoCopy() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let before = try player.work

      try await player.renderAFrame(at: 1)
      try await player.renderAFrame(at: 2)

      let after = try player.work
      #expect(after.resolves - before.resolves == 2)
      #expect(after.copies - before.copies == 0)
    }

    /// A layout that changes the extents costs one resolve, the refinement that shows them, and
    /// handing them to the live session costs no other. The refinement runs on the copy the shown
    /// frame's own refinement made, so it costs no copy either.
    @Test func anExtentChangeCostsOneResolve() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutWrappingContent()
      let before = try player.work
      let handedBefore = player.handedLayouts.count
      let maximumBefore = player.handedLayouts.last?.values.first?.maximumOffset
      let widerWidth = try ScrollMetricsDocument.paged.size.width + Self.pagerWidening
      try await player.resize(toWidth: widerWidth)
      let after = try player.work
      #expect(player.handedLayouts.count > handedBefore)
      #expect(player.handedLayouts.last?.values.first?.maximumOffset != maximumBefore)
      #expect(after.resolves - before.resolves == 1)
      #expect(after.copies - before.copies == 0)
    }

    /// A second layout handed over while the first still waits in the queue joins it: the session
    /// applies both as one input.
    @Test func consecutiveScrollLayoutsQueueAsOneInput() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.openAndQueueTheScrollLayout(wrappingContent: true)
      #expect(player.queuedInputCount == 1)
      player.layOutAgain(atWidth: try ScrollMetricsDocument.paged.size.width + Self.pagerWidening)
      #expect(player.queuedInputCount == 1)

      try await player.waitForTheScrollLayout()
      #expect(player.handedLayouts.count == 2)
      #expect(player.appliedScrollLayoutInputs == 1)
    }

    /// The layout the session already holds, offered again after the background, costs nothing.
    @Test func anUnchangedScrollLayoutCostsNoResolve() async throws {
      let player = try UIKitScrollLayoutRecorder(.paged)
      try await player.layOutTwice()
      let before = try player.work
      try await player.offerTheScrollLayoutAgain()
      let after = try player.work
      #expect(after.resolves - before.resolves == 0)
      #expect(after.copies - before.copies == 0)
    }

    /// A frame whose session moved on before the view refined it, with no copy kept, cannot be
    /// refined: the view hands its layout over as not shown, so the session sends a frame with it.
    @Test func aFrameThatCannotBeRefinedHandsItsLayoutOverUnshown() async throws {
      let document = ScrollMetricsDocument.paged
      let (engine, frame) = try await NativePlayerEngine.open(
        data: document.encodedBytes,
        maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .default)
      let resources = try NativeResourceStore(
        resources: model.images, fonts: model.fonts, limits: .default,
        cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
      var handOffs: [NativeScrollLayoutHandOff] = []
      let view = NativeDocumentView(
        document: model, resources: resources, customComponents: .init(),
        onGesture: { _, _, _ in }, onClickArea: { _, _ in }, onCustomReturn: { _, _, _ in },
        onScrollLayout: { handOff in
          handOffs.append(handOff)
          return true
        })
      try #require(frame.sessionCopy).waive()
      _ = try await engine.frame(at: 1, wallClock: nil)
      #expect(engine.workCount.copies == 0)

      view.frame = CGRect(origin: .zero, size: try document.size)
      view.layoutIfNeeded()
      #expect(handOffs.map(\.isShown) == [false])
      let update = try await engine.apply(.scrollLayouts(handOffs))
      #expect(update.accepted)
      #expect(update.frame != nil)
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
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .default)
      let resources = try NativeResourceStore(
        resources: model.images, fonts: model.fonts, limits: .default,
        cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
      var answers = playerAnswers
      var offers = 0
      let view = NativeDocumentView(
        document: model, resources: resources, customComponents: .init(),
        onGesture: { _, _, _ in }, onClickArea: { _, _ in }, onCustomReturn: { _, _, _ in },
        onScrollLayout: { _ in
          offers += 1
          return answers.isEmpty ? true : answers.removeFirst()
        })
      view.frame = CGRect(origin: .zero, size: try document.size)
      return (0..<layoutPasses).map { _ in
        let offersBefore = offers
        view.setNeedsLayout()
        view.layoutIfNeeded()
        return offers - offersBefore
      }
    }
  }
#endif
