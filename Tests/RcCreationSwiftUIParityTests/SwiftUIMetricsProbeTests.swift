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
    @Test func aSpacerKeepsItsDefaultMinimumLength() throws {
      let stack = HStack(spacing: 0) {
        square
        Spacer()
        square
      }

      let width = try renderedSize(stack.fixedSize()).width

      #expect(Double(width - 2 * Self.side) == RemoteLayoutMetrics.spacerMinLength)
    }

    @available(iOS 16, macOS 13, *)
    private func renderedSize(_ view: some View) throws -> CGSize {
      let renderer = ImageRenderer(content: view)
      renderer.scale = 1
      let image = try #require(renderer.cgImage)
      return CGSize(width: image.width, height: image.height)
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

    @MainActor static func distances(axis: Axis, @ViewBuilder content: () -> some View) -> [CGFloat]
    {
      let recording = Recording()
      let probe = SpacingProbe(axis: axis, recording: recording)
      _ = ImageRenderer(content: probe.callAsFunction(content)).cgImage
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
