#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import SwiftUI
  import Testing

  @testable import RcCreation

  /// Holds each of `RemoteLayoutMetrics`'s lengths to the SwiftUI this test runs against, on the
  /// macOS host and on the iOS simulator.
  @MainActor
  @Suite struct SwiftUIMetricsProbeTests {
    private static let side: CGFloat = 10

    private var square: some View { Color.red.frame(width: Self.side, height: Self.side) }

    @available(iOS 16, macOS 13, *)
    @Test func automaticSpacingBetweenTwoViewsIsTheStandardSpacing() {
      let distances = SpacingProbe.distances(axis: .vertical) {
        square
        square
      }

      #expect(distances.map(Double.init) == [RemoteLayoutMetrics.standardSpacing])
    }

    @available(iOS 16, macOS 13, *)
    @Test func automaticSpacingBesideASpacerIsZero() {
      let distances = SpacingProbe.distances(axis: .horizontal) {
        square
        Spacer()
        square
      }

      #expect(distances == [0, 0])
    }

    @available(iOS 16, macOS 13, *)
    @Test func automaticSpacingBesideAFixedSizeSpacerIsZero() {
      let distances = SpacingProbe.distances(axis: .horizontal) {
        square
        Spacer().frame(width: Self.side)
        square
      }

      #expect(distances == [0, 0])
    }

    @available(iOS 16, macOS 13, *)
    @Test func aRowSpacesAsItsTextWhateverSpacersItHolds() {
      let rowOverText = SpacingProbe.distances(axis: .vertical) {
        HStack {
          Text("Name")
          Spacer()
        }
        Text("Caption")
      }
      let textOverText = SpacingProbe.distances(axis: .vertical) {
        Text("Name")
        Text("Caption")
      }

      #expect(rowOverText == textOverText)
    }

    @available(iOS 16, macOS 13, *)
    @Test func aZStackSpacesAsTheViewsItOverlaps() {
      let zStackOverText = SpacingProbe.distances(axis: .vertical) {
        ZStack { Text("Name") }
        Text("Caption")
      }
      let textOverText = SpacingProbe.distances(axis: .vertical) {
        Text("Name")
        Text("Caption")
      }

      #expect(zStackOverText == textOverText)
    }

    @available(iOS 16, macOS 13, *)
    @Test func aZStackSpacesAsTheMostAnyOfItsViewsAsksFor() {
      let zStacksAroundText = SpacingProbe.distances(axis: .vertical) {
        ZStack {
          Text("Name")
          square
        }
        Text("Caption")
        ZStack {
          Text("Name")
          square
        }
      }
      let squaresAroundText = SpacingProbe.distances(axis: .vertical) {
        square
        Text("Caption")
        square
      }

      #expect(zStacksAroundText == squaresAroundText)
    }

    @available(iOS 16, macOS 13, *)
    @Test func aSpacerKeepsItsDefaultMinimumLength() throws {
      let stack = HStack(spacing: 0) {
        square
        Spacer()
        square
      }

      let width = try renderedSize(stack.fixedSize()).width

      #expect(Double(width - 2 * Self.side) == RemoteLayoutMetrics.spacerMinLength)
    }

    /// SwiftUI's column gap between every pair of square and text edges, at every display scale,
    /// is RcCreation's; macOS's fonts differ from iOS's, so its text cells are known issues.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: ProbeEdge.all, ProbeEdge.all)
    func automaticSpacingInAColumnIsRcCreationsTextRule(_ upper: ProbeEdge, _ lower: ProbeEdge) {
      for displayScale in Self.displayScales {
        let measured = SpacingProbe.distances(axis: .vertical, displayScale: displayScale) {
          upper.swiftUI
          lower.swiftUI
        }

        let written = Self.writtenDistance(upper, over: lower, displayScale: displayScale)
        let isText = upper != .square || lower != .square
        expectText(isText) {
          #expect(measured.count == 1)
          #expect(
            abs(Double(measured.first ?? .nan) - written) <= Self.textGapTolerance,
            "\(upper) over \(lower) at \(displayScale)x: SwiftUI \(measured), RcCreation \(written)"
          )
        }
      }
    }

    /// The gap RcCreation writes between the two edges in a column, in points.
    private static func writtenDistance(
      _ upper: ProbeEdge, over lower: ProbeEdge, displayScale: Double
    ) -> Double {
      let noDeclarations = { (length: RemoteFloat) in length }
      let distance = try? upper.remote(along: .vertical).trailing
        .trailingDistances(along: .vertical, displayScale: displayScale, declare: noDeclarations)
        .distance(
          to: lower.remote(along: .vertical).leading, along: .vertical,
          displayScale: displayScale, declare: noDeclarations)
      return distance?.constant.map(Double.init) ?? .nan
    }

    /// The display scales Apple's devices use, in pixels per point.
    private static let displayScales = [1.0, 2.0, 3.0]

    /// Side by side, SwiftUI keeps the standard spacing beside text of any size.
    @available(iOS 16, macOS 13, *)
    @Test(arguments: ProbeEdge.all)
    func automaticSpacingInARowIsTheStandardSpacing(_ edge: ProbeEdge) {
      let measured = SpacingProbe.distances(axis: .horizontal) {
        square
        edge.swiftUI
        edge.swiftUI
      }

      let standard = RemoteLayoutMetrics.standardSpacing
      #expect(measured.map(Double.init) == [standard, standard])
    }

    /// The largest difference between SwiftUI's text gaps on iOS and RcCreation's rule over every
    /// measured cell, in points.
    private static let textGapTolerance = 0.01

    /// Runs `body`, known to fail on macOS when the cell involves text.
    private func expectText(_ isText: Bool, _ body: () -> Void) {
      #if os(macOS)
        if isText {
          withKnownIssue("text gaps follow iOS SwiftUI's fonts", isIntermittent: true) { body() }
          return
        }
      #endif
      body()
    }

    @available(iOS 16, macOS 13, *)
    private func renderedSize(_ view: some View) throws -> CGSize {
      let renderer = ImageRenderer(content: view)
      renderer.scale = 1
      let image = try #require(renderer.cgImage)
      return CGSize(width: image.width, height: image.height)
    }
  }

  /// One edge of a probed pair: a 10-pt square, or a text line in a text style or a fixed size.
  enum ProbeEdge: Hashable, Sendable, CustomTestStringConvertible {
    case square
    case text(String, Font, RemoteFont)

    static let squareSide: CGFloat = 10

    static let all: [ProbeEdge] =
      [.square]
      + [
        ("largeTitle", Font.largeTitle, RemoteFont.largeTitle), ("title", .title, .title),
        ("title2", .title2, .title2), ("title3", .title3, .title3),
        ("headline", .headline, .headline), ("body", .body, .body), ("callout", .callout, .callout),
        ("subheadline", .subheadline, .subheadline), ("footnote", .footnote, .footnote),
        ("caption", .caption, .caption), ("caption2", .caption2, .caption2),
        ("system8", .system(size: 8), .system(size: 8)),
        ("system12", .system(size: 12), .system(size: 12)),
        ("system20", .system(size: 20), .system(size: 20)),
        ("system48", .system(size: 48), .system(size: 48)),
      ].map { name, swiftUI, remote in ProbeEdge.text(name, swiftUI, remote) }

    var testDescription: String {
      switch self {
      case .square: "square"
      case .text(let name, _, _): name
      }
    }

    static func == (lhs: ProbeEdge, rhs: ProbeEdge) -> Bool {
      lhs.testDescription == rhs.testDescription
    }

    func hash(into hasher: inout Hasher) { hasher.combine(testDescription) }

    @MainActor @ViewBuilder var swiftUI: some View {
      switch self {
      case .square: Color.red.frame(width: Self.squareSide, height: Self.squareSide)
      case .text(_, let font, _): Text("Ag").font(font)
      }
    }

    /// The member RcCreation plans for this edge in a stack along `axis`.
    func remote(along axis: RemoteAxis) -> RemoteStackMember {
      switch self {
      case .square:
        return RemoteStackMember(content: RemoteColor.red, edge: .standard)
      case .text(_, _, let font):
        var environment = RemoteEnvironmentValues()
        environment.font = font
        return RemoteText("Ag").stackMembers(along: axis, in: environment)[0]
      }
    }
  }

  /// A layout that records `LayoutSubview.spacing.distance(to:along:)` between adjacent members:
  /// SwiftUI's own automatic spacing for that pair.
  @available(iOS 16, macOS 13, *)
  private struct SpacingProbe: Layout {
    /// The distances the last layout pass measured. Layout runs synchronously on the main actor
    /// inside `ImageRenderer`, so the probe and its reader never run at once.
    final class Recording: @unchecked Sendable {
      var distances: [CGFloat] = []
    }

    let axis: Axis
    let recording: Recording

    @MainActor static func distances(
      axis: Axis, displayScale: CGFloat = 1, @ViewBuilder content: () -> some View
    ) -> [CGFloat] {
      let recording = Recording()
      let probe = SpacingProbe(axis: axis, recording: recording)
      let renderer = ImageRenderer(content: probe.callAsFunction(content))
      renderer.scale = displayScale
      _ = renderer.cgImage
      return recording.distances
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      recording.distances = zip(subviews, subviews.dropFirst()).map { pair in
        pair.0.spacing.distance(to: pair.1.spacing, along: axis)
      }
      return .zero
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {}
  }
#endif
