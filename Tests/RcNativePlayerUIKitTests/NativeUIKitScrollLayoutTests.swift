#if canImport(UIKit)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// The UIKit player refines a frame on a copy of its session, so the scroll extents its layout
  /// measures reach the live session as an input of their own.
  @MainActor @Suite(.serialized) struct NativeUIKitScrollLayoutTests {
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
