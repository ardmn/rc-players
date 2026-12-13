import Testing

@testable import RcCreation

/// SwiftUI's automatic distance between two stack-member edges, as `SwiftUIMetricsProbeTests`
/// measures it on iOS at display scale 1.
@Suite struct RemoteEdgeSpacingTests {
  private static let swiftUIStandardSpacing = 8.0
  private static let swiftUISquareToBodyText = 7.1006
  private static let swiftUIBodyTextToSquare = 11.3091
  private static let swiftUIBodyTextToBodyText = 2.0
  /// The body style's size and line leading, `UIFont.preferredFont(forTextStyle: .body)`.
  private static let bodyText = RemoteEdgeSpacing(kinds: [.text(points: 17, lineLeading: 1.7129)])
  private static let measurementPrecision = 0.0001

  private func distance(
    _ trailing: RemoteEdgeSpacing, _ leading: RemoteEdgeSpacing, along axis: RemoteAxis = .vertical
  ) -> Double {
    trailing.distance(to: leading, along: axis, displayScale: 1)
  }

  @Test func aViewAboveTextIsTheTextsDescentAndMarginAway() {
    let gap = distance(.standard, Self.bodyText)

    #expect(abs(gap - Self.swiftUISquareToBodyText) <= Self.measurementPrecision)
  }

  @Test func textAboveAViewIsItsLineBelowTheCapsAndMarginAway() {
    let gap = distance(Self.bodyText, .standard)

    #expect(abs(gap - Self.swiftUIBodyTextToSquare) <= Self.measurementPrecision)
  }

  @Test func textAboveTextIsTheLowerLinesLeadingAway() {
    #expect(distance(Self.bodyText, Self.bodyText) == Self.swiftUIBodyTextToBodyText)
  }

  @Test func sideBySideEveryKindIsTheStandardSpacing() {
    #expect(distance(Self.bodyText, .standard, along: .horizontal) == Self.swiftUIStandardSpacing)
  }

  @Test func aSpacerOnEitherSideLeavesNoGap() {
    #expect(distance(.spacer, Self.bodyText) == 0)
    #expect(distance(.standard, .spacer) == 0)
  }

  @Test func anEdgeSharedBySeveralViewsTakesTheLargestDistance() {
    let shared = RemoteEdgeSpacing.union([.standard, Self.bodyText])

    #expect(
      abs(distance(shared, .standard) - Self.swiftUIBodyTextToSquare) <= Self.measurementPrecision)
  }
}
