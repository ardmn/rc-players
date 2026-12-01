#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// A paged scroll dragged and released through the AppKit input replay settles on a page, as the
  /// Kotlin player does at rest and along AndroidX's `VelocityEasing` curve.
  @MainActor @Suite struct NativeAppKitScrollPagingTests {
    /// One page of the paged fixture, in document pixels.
    private static var page: CGFloat {
      get throws {
        CGFloat(try ScrollMetricsDocument.pageWidth * ScrollMetricsDocument.pixelsPerPoint)
      }
    }
    /// AndroidX's settles last at most two seconds (`touchUp`'s `Math.min(2, …)`).
    private static let longestSettle: TimeInterval = 2
    /// A quarter of the longest settle, and one of the fixture's sample times.
    private static let partwayThroughTheSettle = longestSettle / 4
    /// Past every settle, by a quarter of the longest one.
    private static let afterTheLongestSettle = longestSettle + partwayThroughTheSettle
    /// Release points either side of half a page, as shares of it: the Kotlin test's.
    private static let pastHalfAPageShare: CGFloat = 0.6
    private static let shortOfHalfAPageShare: CGFloat = 0.4
    private static var pastHalfAPage: CGFloat { get throws { pastHalfAPageShare * (try page) } }
    private static var shortOfHalfAPage: CGFloat {
      get throws { shortOfHalfAPageShare * (try page) }
    }

    /// The replayed drag is the one the Kotlin reference test recorded its readouts with.
    @Test func theReplayedDragIsKotlins() throws {
      let recordedDrag = try ScrollMetricsDocument.kotlinPagedDrag

      #expect(AppKitScrollProbe.dragStart == CGPoint(x: recordedDrag.startX, y: recordedDrag.y))
      #expect(Self.pastHalfAPageShare == recordedDrag.pastHalfAPage)
      #expect(Self.shortOfHalfAPageShare == recordedDrag.shortOfHalfAPage)
    }

    @Test func aReleasePastHalfAPageSettlesOnTheNextPageAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: try Self.pastHalfAPage, observedAfter: Self.afterTheLongestSettle)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    @Test func aReleaseShortOfHalfAPageSettlesBackAsKotlinDoes() throws {
      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: try Self.shortOfHalfAPage, observedAfter: Self.afterTheLongestSettle)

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
      #expect(midway.offset == points(expected))
      #expect(midway.offset > points(androidX.releasePosition))
    }

    /// A tap outside the scroll during the settle leaves the settle running onto the page.
    @Test func aTapElsewhereLeavesTheSettleRunning() throws {
      // The pager is the paged document's top 200 pixels; this is halfway down the next 200.
      let pagerViewportHeight: CGFloat = 200
      let belowTheScroll = pagerViewportHeight + pagerViewportHeight / 2
      let tapAt = AppKitScrollProbe.releasedAt + Self.partwayThroughTheSettle
      let tapX = AppKitScrollProbe.dragStart.x
      let tapElsewhere = [
        AppKitScrollProbe.touchStep(.touchDown, x: tapX, y: belowTheScroll, at: tapAt),
        AppKitScrollProbe.touchStep(.touchUp, x: tapX, y: belowTheScroll, at: tapAt),
      ]

      let settled = try AppKitScrollProbe.readout(
        ofPagedAfterDragging: try Self.pastHalfAPage, observedAfter: Self.afterTheLongestSettle,
        later: tapElsewhere)

      #expect(settled == (try ScrollMetricsDocument.kotlinPagedReleases.releasedPastHalfAPage))
    }

    /// A touch on the scroll partway through catches it where its `VelocityEasing` curve is then
    /// (AndroidX holds the last painted frame), and a drag that does not move holds it there.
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
      #expect(caught.offset == points(atTheTouch))
    }
  }

  /// AndroidX's `releaseAtRestForward` settle, recorded by the core suite's JVM harness.
  private struct AndroidXRelease: Decodable {
    let name: String
    /// Where the release let go, in pixels.
    let releasePosition: Float
    let samples: [Sample]

    /// AndroidX's position `seconds` after the release.
    struct Sample: Decodable {
      let seconds: Float
      let position: Float
    }

    /// The fixture's case for this release.
    private static let caseName = "releaseAtRestForward"

    func pixels(atSeconds seconds: TimeInterval) throws -> Float {
      try #require(samples.first { TimeInterval($0.seconds) == seconds }).position
    }

    static func atRestForward() throws -> AndroidXRelease {
      struct Reference: Decodable { let cases: [AndroidXRelease] }
      // The core suite owns the fixture; this macOS-only suite reads it from the source tree.
      let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent(
          "../RcNativePlayerCoreTests/Fixtures/velocity-easing.reference.json")
      let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixture))
      return try #require(reference.cases.first { $0.name == caseName })
    }
  }
#endif
