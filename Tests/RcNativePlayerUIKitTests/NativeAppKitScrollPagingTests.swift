#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// A paged scroll dragged and released through the AppKit input replay settles on a page, as the
  /// Kotlin player does at rest and along AndroidX's `VelocityEasing` curve.
  @MainActor @Suite struct NativeAppKitScrollPagingTests {
    /// One page of the paged fixture, in document pixels.
    private static let page =
      CGFloat(ScrollMetricsDocument.pageWidth * ScrollMetricsDocument.pixelsPerPoint)
    /// AndroidX's settles last at most two seconds (`TouchExpression.touchUp`).
    private static let afterTheLongestSettle: TimeInterval = 2.5

    @Test func aReleasePastHalfAPageSettlesOnTheNextPageAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: 0.6 * Self.page, observedAfter: Self.afterTheLongestSettle)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    @Test func aReleaseShortOfHalfAPageSettlesBackAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: 0.4 * Self.page, observedAfter: Self.afterTheLongestSettle)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedShortOfHalfAPage))
    }

    /// Partway through, the position is AndroidX's: `releaseAtRestForward` in the core suite's
    /// `velocity-easing.reference.json` is this release, 0.6 of a 480-pixel page, at rest.
    @Test func partwayThroughTheSettleThePositionIsAndroidXs() throws {
      let reference = try AndroidXRelease.atRestForward()
      let (seconds, androidXPixels) = try #require(reference.samples.first { $0[0] > 0 }).pair

      let midway = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: CGFloat(reference.value), observedAfter: TimeInterval(seconds))

      #expect(abs(midway.offset - points(androidXPixels)) <= AndroidXRelease.tolerance)
    }

    /// A tap outside the scroll during the settle leaves the settle running onto the page.
    @Test func aTapElsewhereLeavesTheSettleRunning() throws {
      let outsideTheScroll: CGFloat = 10
      let tapAt = AppKitScrollProbe.releasedAt + 0.25
      let tapElsewhere = [
        AppKitScrollProbe.touchStep("touch_down", x: outsideTheScroll, at: tapAt),
        AppKitScrollProbe.touchStep("touch_up", x: outsideTheScroll, at: tapAt),
      ].map { $0.merging(["y": 300]) { $1 } }

      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: 0.6 * Self.page, observedAfter: Self.afterTheLongestSettle,
        later: tapElsewhere)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    /// A touch on the scroll partway through catches it: it stays short of the page.
    @Test func aTouchOnTheScrollCatchesTheSettle() throws {
      let touchAt = AppKitScrollProbe.releasedAt + 0.25
      let touchTheScroll = [
        AppKitScrollProbe.touchStep("touch_down", x: AppKitScrollProbe.dragStart.x, at: touchAt)
      ]

      let caught = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: 0.6 * Self.page, observedAfter: Self.afterTheLongestSettle,
        later: touchTheScroll)

      let nextPage = try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage.offset
      #expect(caught.offset > points(0.6 * Self.page) && caught.offset < nextPage)
    }
  }

  /// AndroidX's `releaseAtRestForward` settle, recorded by the core suite's JVM harness.
  private struct AndroidXRelease: Decodable {
    let name: String
    let value: Float
    /// Pairs of seconds after the release and AndroidX's position then, in pixels.
    let samples: [[Float]]

    /// Half a pixel at the fixtures' scale: the JVM's float arithmetic runs in another order.
    static let tolerance: Float = 0.25

    static func atRestForward() throws -> AndroidXRelease {
      struct Reference: Decodable { let cases: [AndroidXRelease] }
      // The core suite owns the fixture; this macOS-only suite reads it from the source tree.
      let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../RcNativePlayerCoreTests/Fixtures/velocity-easing.reference.json")
      let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixture))
      return try #require(reference.cases.first { $0.name == "releaseAtRestForward" })
    }
  }

  extension Array where Element == Float {
    fileprivate var pair: (Float, Float) { (self[0], self[1]) }
  }
#endif
