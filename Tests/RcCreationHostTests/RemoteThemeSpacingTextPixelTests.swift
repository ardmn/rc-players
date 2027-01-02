#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  import RcCreationFoundation
  import Testing

  /// Where the AppKit player draws a label's symbol and title and a linear gauge's two ends, in
  /// points of the picture.
  @MainActor @Suite struct RemoteThemeSpacingTextPixelTests {
    /// Zero, a whole number and one with a fraction, none of them a system's length.
    nonisolated static let lengths = [0, wholeLength, fractionalLength]
    private nonisolated static let wholeLength = 13.0
    private nonisolated static let fractionalLength = 24.5
    /// Each makes the symbol taller than the title, so the label is as tall as its symbol.
    nonisolated static let labelIconScales = [2, 2.5]
    private static let systemLabelIconSpacing = 8.0
    private static let systemLabelIconScale = 1.2
    /// `RemoteFont.body` at the default text size (Apple HIG, Typography).
    private static let bodyPointSize = 17.0
    /// One letter is one part of the picture, apart from the symbol and the other label.
    private static let letter: RemoteString = "H"

    // MARK: Label

    /// A label's parts, measured from its leading edge.
    private struct DrawnLabel {
      let height: Double
      let symbol: ClosedRange<Double>
      let title: ClosedRange<Double>
    }

    private func drawnLabel(
      in environment: (AnyRemoteView) -> some RemoteView
    ) throws -> DrawnLabel {
      let label = RemoteLabel(Self.letter, symbol: .starFill).foregroundStyle(Paint.red.remote)
        .background(Paint.blue.remote)
      let picture = try remotePicture { environment(AnyRemoteView(label)) }
      let box = try #require(picture.bounds(of: .blue))
      let parts = picture.columnExtents(of: .red).map {
        $0.lowerBound - box.minX...$0.upperBound - box.minX
      }

      try #require(parts.count == 2)
      return DrawnLabel(height: box.height, symbol: parts[0], title: parts[1])
    }

    /// The empty part of the letter's box before its ink.
    private func letterInset() throws -> Double {
      let picture = try remotePicture {
        RemoteText(Self.letter).foregroundStyle(Paint.red.remote).background(Paint.blue.remote)
      }
      let ink = try #require(picture.bounds(of: .red))
      let box = try #require(picture.bounds(of: .blue))
      return ink.minX - box.minX
    }

    /// The ink of the symbol alone in a square of `side`, from the square's leading edge.
    private func symbolInk(side: Double) throws -> ClosedRange<Double> {
      let picture = try remotePicture {
        RemoteIcon(.starFill, size: side).foregroundStyle(Paint.red.remote)
          .background(Paint.blue.remote)
      }
      let box = try #require(picture.bounds(of: .blue))
      let ink = try #require(picture.bounds(of: .red))
      return ink.minX - box.minX...ink.maxX - box.minX
    }

    private func expect(
      _ extent: ClosedRange<Double>, _ expected: ClosedRange<Double>,
      sourceLocation: SourceLocation = #_sourceLocation
    ) {
      #expect(
        abs(extent.lowerBound - expected.lowerBound) <= FrameCanvas.boxTolerance
          && abs(extent.upperBound - expected.upperBound) <= FrameCanvas.boxTolerance,
        "drawn at \(extent), expected \(expected)", sourceLocation: sourceLocation)
    }

    @Test func aLabelWithoutAThemeStandsAsTheSystemSays() throws {
      let side = Self.bodyPointSize * Self.systemLabelIconScale
      let titleStart = try side + Self.systemLabelIconSpacing + letterInset()

      let label = try drawnLabel { $0 }

      expect(label.symbol, try symbolInk(side: side))
      #expect(abs(label.title.lowerBound - titleStart) <= FrameCanvas.boxTolerance)
    }

    @Test(arguments: lengths)
    func aLabelsTitleStandsTheThemesSpacingAfterItsSymbol(labelIconSpacing: Double) throws {
      let side = Self.bodyPointSize * Self.systemLabelIconScale
      let titleStart = try side + labelIconSpacing + letterInset()

      let label = try drawnLabel {
        $0.environment(\.baseTheme.labelIconSpacing, RemoteFloat(labelIconSpacing))
      }

      expect(label.symbol, try symbolInk(side: side))
      #expect(abs(label.title.lowerBound - titleStart) <= FrameCanvas.boxTolerance)
    }

    @Test(arguments: labelIconScales)
    func aLabelsSymbolIsTheFontTimesTheThemesScale(labelIconScale: Double) throws {
      let side = Self.bodyPointSize * labelIconScale
      let titleStart = try side + Self.systemLabelIconSpacing + letterInset()

      let label = try drawnLabel { $0.environment(\.baseTheme.labelIconScale, labelIconScale) }

      #expect(label.height == side)
      expect(label.symbol, try symbolInk(side: side))
      #expect(abs(label.title.lowerBound - titleStart) <= FrameCanvas.boxTolerance)
    }

    // MARK: Linear gauge

    /// A width with room to spare for two letters and any gap here.
    private static let wideWidth = 180.0
    /// How much a narrow gauge lacks for two letters and the gap: less than a letter's width, so
    /// that the second one still begins inside it.
    private static let missingWidth = 4.0
    /// A distance between two letters is off by the rounding of both.
    private static let twoEdgesTolerance = 2 * FrameCanvas.boxTolerance
    /// The most a letter's ink stands inside its box, less than any other length here.
    private static let largestLetterInset = 2.0

    /// The gauge's box and its two labels, in points.
    private struct DrawnGauge {
      let box: CGRect
      let minimum: ClosedRange<Double>
      let maximum: ClosedRange<Double>

      var distance: Double { maximum.lowerBound - minimum.upperBound }
    }

    private func drawnGauge(width: Double, stackSpacing: Double?) throws -> DrawnGauge {
      let gauge = RemoteGauge(
        value: 0.5, minimumValueLabel: Self.letter, maximumValueLabel: Self.letter
      )
      .gaugeStyle(.linearCapacity)
      .environment(\.appleTheme.secondaryLabel, Paint.red.remote)
      .frame(width: RemoteFloat(width))
      .background(Paint.green.remote)
      let picture = try remotePicture {
        if let stackSpacing {
          gauge.environment(\.baseTheme.stackSpacing, RemoteFloat(stackSpacing))
        } else {
          gauge
        }
      }
      let labels = picture.columnExtents(of: .red)

      try #require(labels.count == 2)
      return DrawnGauge(
        box: try #require(picture.bounds(of: .green)), minimum: labels[0], maximum: labels[1])
    }

    @Test(arguments: lengths)
    func theEndsOfANarrowGaugeStandTheThemesGapApart(stackSpacing: Double) throws {
      let wide = try drawnGauge(width: Self.wideWidth, stackSpacing: nil)
      let insetBefore = wide.minimum.lowerBound - wide.box.minX
      let insetAfter = wide.box.maxX - wide.maximum.upperBound
      let ink = wide.minimum.upperBound - wide.minimum.lowerBound
      let letterWidth = insetBefore + ink + insetAfter

      let gauge = try drawnGauge(
        width: letterWidth + stackSpacing + letterWidth - Self.missingWidth,
        stackSpacing: stackSpacing)

      let expected = insetAfter + stackSpacing + insetBefore
      withKnownIssue("The player lets a spacer be shorter than its minimum; tracked separately") {
        #expect(
          abs(gauge.distance - expected) <= FrameCanvas.boxTolerance,
          "\(gauge.distance) apart, expected \(expected)")
      } when: {
        // The spacer gives up what the frame lacks, and no more.
        stackSpacing > 0
          && abs(expected - Self.missingWidth - gauge.distance) <= Self.twoEdgesTolerance
      }
    }

    @Test(arguments: lengths)
    func theEndsOfAWideGaugeStandAtItsEdges(stackSpacing: Double) throws {
      let gauge = try drawnGauge(width: Self.wideWidth, stackSpacing: stackSpacing)

      #expect(gauge.box.width == CGFloat(Self.wideWidth))
      #expect((0...Self.largestLetterInset).contains(gauge.minimum.lowerBound - gauge.box.minX))
      #expect((0...Self.largestLetterInset).contains(gauge.box.maxX - gauge.maximum.upperBound))
    }
  }
#endif
