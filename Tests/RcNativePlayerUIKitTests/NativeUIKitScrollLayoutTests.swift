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
      let kotlin = try ScrollMetricsDocument.paged.kotlinReadout
      #expect(points(handed.maximumOffset) == kotlin.maximumOffset)
      #expect(points(handed.content) == kotlin.contentLength)
    }

    /// A layout the player refused (a background scene, a full input queue) is offered again on the
    /// next pass, and once taken it is not resent.
    @Test func aRefusedScrollLayoutIsOfferedAgain() async throws {
      let offers = try await scrollLayoutOffers(
        of: .paged, layoutPasses: 3, playerAnswers: [false, true])
      #expect(offers == 2)
    }
  }
#endif
