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
    /// A quarter of a settle that lasts the full two seconds.
    private static let partwayThroughTheSettle: TimeInterval = 0.5
    /// Drags past and short of half a page, which settle on the next page and back.
    private static let pastHalfAPage = 0.6 * page
    private static let shortOfHalfAPage = 0.4 * page

    @Test func aReleasePastHalfAPageSettlesOnTheNextPageAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: Self.pastHalfAPage, observedAfter: Self.afterTheLongestSettle)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    @Test func aReleaseShortOfHalfAPageSettlesBackAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: Self.shortOfHalfAPage, observedAfter: Self.afterTheLongestSettle)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedShortOfHalfAPage))
    }

    /// Partway through, the position is AndroidX's: `releaseAtRestForward` in the core suite's
    /// `velocity-easing.reference.json` is this release, 0.6 of a 480-pixel page, at rest.
    @Test func partwayThroughTheSettleThePositionIsAndroidXs() throws {
      let androidX = try AndroidXRelease.atRestForward()

      let midway = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: CGFloat(androidX.releasePosition),
        observedAfter: Self.partwayThroughTheSettle)

      let expected = try androidX.pixels(atSeconds: Self.partwayThroughTheSettle)
      #expect(abs(midway.offset - points(expected)) <= AndroidXRelease.tolerance)
      #expect(midway.offset > points(androidX.releasePosition))
    }

    /// A tap outside the scroll during the settle leaves the settle running onto the page.
    @Test func aTapElsewhereLeavesTheSettleRunning() throws {
      // The pager's viewport is the document's top 200 pixels.
      let belowTheScroll: CGFloat = 300
      let tapAt = AppKitScrollProbe.releasedAt + Self.partwayThroughTheSettle
      let tapElsewhere = [
        AppKitScrollProbe.touchStep(.touchDown, x: AppKitScrollProbe.dragStart.x, at: tapAt),
        AppKitScrollProbe.touchStep(.touchUp, x: AppKitScrollProbe.dragStart.x, at: tapAt),
      ].map { $0.merging(["y": belowTheScroll]) { $1 } }

      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: Self.pastHalfAPage, observedAfter: Self.afterTheLongestSettle,
        later: tapElsewhere)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    /// A touch on the scroll partway through catches it where AndroidX's curve has it then, and a
    /// drag that does not move holds it there.
    @Test func aTouchOnTheScrollCatchesTheSettle() throws {
      let androidX = try AndroidXRelease.atRestForward()
      let touchAt = AppKitScrollProbe.releasedAt + Self.partwayThroughTheSettle
      let touchTheScroll = [
        AppKitScrollProbe.touchStep(.touchDown, x: AppKitScrollProbe.dragStart.x, at: touchAt),
        AppKitScrollProbe.touchStep(.touchDrag, x: AppKitScrollProbe.dragStart.x, at: touchAt),
      ]

      let caught = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: CGFloat(androidX.releasePosition),
        observedAfter: Self.afterTheLongestSettle, later: touchTheScroll)

      let atTheTouch = try androidX.pixels(atSeconds: Self.partwayThroughTheSettle)
      #expect(abs(caught.offset - points(atTheTouch)) <= AndroidXRelease.tolerance)
    }
  }

  /// AndroidX's `releaseAtRestForward` settle, recorded by the core suite's JVM harness.
  private struct AndroidXRelease: Decodable {
    let name: String
    /// Where the release let go, in pixels.
    let releasePosition: Float
    /// Pairs of seconds after the release and AndroidX's position then, in pixels.
    let samples: [[Float]]

    private enum CodingKeys: String, CodingKey {
      case name, samples
      case releasePosition = "value"
    }

    /// Half a pixel at the fixtures' scale: the JVM's float arithmetic runs in another order.
    static let tolerance: Float = 0.25

    func pixels(atSeconds seconds: TimeInterval) throws -> Float {
      try #require(samples.first { TimeInterval($0[0]) == seconds })[1]
    }

    static func atRestForward() throws -> AndroidXRelease {
      struct Reference: Decodable { let cases: [AndroidXRelease] }
      // The core suite owns the fixture; this macOS-only suite reads it from the source tree.
      let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent(
          "../RcNativePlayerCoreTests/Fixtures/velocity-easing.reference.json")
      let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixture))
      return try #require(reference.cases.first { $0.name == "releaseAtRestForward" })
    }
  }
#endif
