#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import Testing

  @testable import RcNativePlayerUIKit

  /// A scroll's layout publishes its maximum offset and content length, as the Kotlin player and
  /// AndroidX do. At rest the expected values are the Kotlin player's readouts; after a relayout
  /// they follow AndroidX, which caps the travel where Kotlin does not.
  @MainActor @Suite struct NativeAppKitScrollMetricsTests {
    @Test func aPagedScrollPublishesItsTravelAndContentLengthAfterLayout() throws {
      let published = try AppKitScrollProbe.readout(of: .paged)
      #expect(published == (try ScrollMetricsDocument.paged.kotlinReadout))
    }

    @Test func aListPublishesItsTravelAndContentLengthAfterLayout() throws {
      let published = try AppKitScrollProbe.readout(of: .list)
      let kotlinReadout = try ScrollMetricsDocument.list.kotlinReadout
      #expect(published.offset == kotlinReadout.offset)
      #expect(published.contentLength == kotlinReadout.contentLength)
      withKnownIssue(
        "The native column gives a scroll below a sibling the column's whole height, not what the sibling leaves, so its viewport is longer than the Kotlin player's"
      ) {
        #expect(published.maximumOffset == kotlinReadout.maximumOffset)
      }
    }

    /// A wider viewport is a new layout: the travel shrinks by what the viewport gained (AndroidX
    /// `setHorizontalScrollDimension`: content less host), and the content is unchanged.
    @Test func aWiderScrollRepublishesAShorterTravel() throws {
      let atRest = try ScrollMetricsDocument.paged.kotlinReadout
      let widening: CGFloat = 80
      let wider = try AppKitScrollProbe.readout(of: .paged, relaidOutWiderBy: widening)
      #expect(wider.contentLength == atRest.contentLength)
      #expect(wider.maximumOffset == atRest.maximumOffset - points(widening))
    }

    /// AndroidX `ScrollModifierOperation.layout` caps the travel where the last child starts, so a
    /// narrower viewport scrolls no further than the last page's start.
    @Test func aNarrowerScrollStopsWhereTheLastPageStarts() throws {
      let atRest = try ScrollMetricsDocument.paged.kotlinReadout
      let narrowing: CGFloat = 80
      let lastPageStart =
        try Float(ScrollMetricsDocument.pageCount - 1) * ScrollMetricsDocument.pageWidth

      let narrower = try AppKitScrollProbe.readout(of: .paged, relaidOutWiderBy: -narrowing)

      #expect(narrower.contentLength == atRest.contentLength)
      #expect(narrower.maximumOffset == lastPageStart)
    }
  }
#endif
