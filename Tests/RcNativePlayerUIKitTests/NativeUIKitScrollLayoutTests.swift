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
    /// nothing; the second is refused, the third taken, the fourth sends nothing.
    @Test func aRefusedScrollLayoutIsOfferedAgain() async throws {
      let offers = try await scrollLayoutOffers(
        of: .paged, layoutPasses: 4, playerAnswers: [false, true])

      #expect(offers == 2)
    }
  }
#endif
