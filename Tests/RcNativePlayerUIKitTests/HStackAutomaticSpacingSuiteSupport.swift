#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// What the suites of the row spacing rules name the same way.
  protocol HStackAutomaticSpacingSuite {}

  extension HStackAutomaticSpacingSuite {
    typealias Palette = SpacingPalette
    static var side: CGFloat { CGFloat(SpacingMember.side) }
    static var explicitSpacing: Double { 4.0 }
    /// The palette colours of the two squares, of a member between them and of the closing bar.
    private static var comparedColours: Range<Int> { 0..<6 }
    private static var barColour: Int { 5 }

    /// Where the automatic row of a square, a member and a square paints unlike the same row with
    /// SwiftUI's own two gaps written out, for every palette colour. A flexible bar closes both
    /// rows, so that a gap moves the second square even beside an unpainted flexible member.
    @available(macOS 13.0, *)
    @MainActor static func mismatchesWithSwiftUIGaps(
      swiftUI: some View, @RemoteViewBuilder remote: () -> some RemoteStackContent
    ) throws -> [String] {
      var gaps = try SpacingPixels.swiftUIDistancesBetweenSquares { swiftUI }
      // A member that is no view leaves the squares side by side, with one gap.
      if gaps.count == 1 { gaps.append(0) }
      try #require(gaps.count == 2)
      let barGap = try #require(
        SpacingPixels.swiftUIDistancesBetweenSquares {}.first)
      let member = remote()
      let bar = RemoteColor.hex(Palette.rgb(barColour))
        .frame(height: RemoteFloat(SpacingMember.side))
        .flexWeight(1)
      let row = { (gaps: [CGFloat]) throws -> SpacingPixels in
        try SpacingPixels.remoteDocument {
          RemoteHStack(spacing: 0) {
            Palette.remoteSquare(0)
            if gaps[0] > 0 { RemoteSpacer(length: RemoteFloat(Float(gaps[0]))) }
            member
            if gaps[1] > 0 { RemoteSpacer(length: RemoteFloat(Float(gaps[1]))) }
            Palette.remoteSquare(1)
            RemoteSpacer(length: RemoteFloat(Float(barGap)))
            bar
          }
        }
      }
      let expected = try row(gaps)
      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          member
          Palette.remoteSquare(1)
          bar
        }
      }
      let extent = { (pixels: SpacingPixels, colour: Int) in
        pixels.extent(of: [colour]).map { "\($0.minX)...\($0.maxX)" } ?? "unpainted"
      }
      // The comparison must see the second square, and a gap must move something it sees.
      #expect(extent(expected, 1) != "unpainted")
      if gaps.contains(where: { $0 > 0 }) {
        let unspaced = try row([0, 0])
        #expect(comparedColours.contains { extent(expected, $0) != extent(unspaced, $0) })
      }
      return comparedColours.compactMap { colour in
        guard extent(painted, colour) != extent(expected, colour) else { return nil }
        return "colour \(colour) at \(extent(painted, colour)), expected "
          + "\(extent(expected, colour)) with gaps \(gaps)"
      }
    }

    func units(_ colours: [Int]...) -> [SpacingUnit] {
      colours.map { SpacingUnit(colours: $0) }
    }
  }

  /// A style of the author's own that draws the button's label alone.
  struct RemoteLabelOnly: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView { configuration.label }
  }

  /// Text in its background's colour, so its box is solid.
  struct SwiftUIText: View {
    let colour: Int

    var body: some View {
      Text(SpacingMember.textContent).foregroundColor(SpacingPalette.color(colour))
        .background(SpacingPalette.color(colour))
    }
  }

  struct RemoteSolidText: RemoteView {
    let colour: Int

    var body: some RemoteView {
      RemoteText(SpacingMember.textContent).foregroundStyle(.hex(SpacingPalette.rgb(colour)))
        .background(.hex(SpacingPalette.rgb(colour)))
    }
  }
#endif
