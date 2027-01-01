#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import Testing

  /// What the AppKit player paints for a switch, at each density of a screen.
  @MainActor @Suite struct RemoteTogglePixelTests {
    nonisolated static let scales = [1, 2, 3]
    /// The edge of a curve and of a fraction of a point may take the neighbouring pixel.
    private static let tolerance = 1.0

    private func isSame(_ painted: PartFrame, _ measured: PartFrame) -> Bool {
      let differences = [
        painted.x - measured.x, painted.maxX - measured.maxX, painted.y - measured.y,
        painted.maxY - measured.maxY,
      ]
      return differences.allSatisfy { abs($0) <= Self.tolerance }
    }

    /// `frame` of a row of 300 points at the end of the picture's shorter row, in pixels.
    private func inPicture(_ frame: PartFrame, scale: Int) -> PartFrame {
      frame.moved(byX: SwitchPicture.rowWidth - SwitchPlayer.rowWidth) * Double(scale)
    }

    @Test(arguments: SwitchTheme.systems, scales)
    func aSwitchIsPaintedInSwiftUIsPlace(theme: SwitchTheme, scale: Int) throws {
      for isOn in [true, false] {
        let picture = try SwitchPicture(in: theme, isOn: isOn, scale: scale)

        let track = try picture.box(of: [.green, .red])
        let thumb = try picture.box(of: [.red])

        let measuredTrack = inPicture(theme.measured.track, scale: scale)
        let measuredThumb = inPicture(theme.measured.thumb(isOn: isOn), scale: scale)
        #expect(isSame(track, measuredTrack), "painted \(track), SwiftUI \(measuredTrack)")
        #expect(isSame(thumb, measuredThumb), "painted \(thumb), SwiftUI \(measuredThumb)")
      }
    }

    @Test(arguments: SwitchTheme.systems, [true, false])
    func theTrackHasRoundEnds(theme: SwitchTheme, isOn: Bool) throws {
      let picture = try SwitchPicture(in: theme, isOn: isOn, scale: 2)

      let edges = picture.edgePaints(of: try picture.box(of: [.green, .red]))

      // The right corners lie beyond the row, on the page.
      #expect(edges.corners.allSatisfy { $0 != .green && $0 != .red })
      #expect(edges.middles == [.green, .green, .green, .green])
    }

    @Test(arguments: SwitchTheme.systems, [true, false])
    func theThumbHasRoundEnds(theme: SwitchTheme, isOn: Bool) throws {
      let picture = try SwitchPicture(in: theme, isOn: isOn, scale: 2)

      let edges = picture.edgePaints(of: try picture.box(of: [.red]))

      #expect(edges.corners.allSatisfy { $0 != .red })
      #expect(edges.middles == [.red, .red, .red, .red])
    }

    /// As wide as the row, a document cuts the 2 points that a switch is drawn beyond it.
    @Test(arguments: SwitchTheme.systems)
    func aDocumentAsWideAsTheRowCutsTheEndOfTheTrack(theme: SwitchTheme) throws {
      let scale = 2
      let height = 40.0
      let document = RemoteDocument(width: SwitchPicture.rowWidth, height: height) {
        theme.applied(to: SwitchPlayer.paintedToggle(isOn: true))
      }
      let picture = try SwitchPicture(
        document, width: SwitchPicture.rowWidth, height: height, scale: scale)

      let track = try picture.box(of: [.green, .red])

      let measured = inPicture(theme.measured.track, scale: scale)
      #expect(abs(track.x - measured.x) <= Self.tolerance)
      #expect(track.maxX == SwitchPicture.rowWidth * Double(scale))
    }
  }
#endif
