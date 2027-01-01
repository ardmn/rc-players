#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  import RcCreationFoundation
  import Testing

  /// `RemoteToggle` stands where SwiftUI's `Toggle` does in the system of its theme.
  @Suite struct RemoteToggleFrameTests {
    @Test(arguments: SwitchTheme.allCases, [true, false])
    func theTrackAndTheThumbHaveSwiftUIsFrames(theme: SwitchTheme, isOn: Bool) throws {
      let shown = try SwitchPlayer(in: theme, isOn: isOn).onlySwitch()

      #expect(shown.track == theme.measured.track)
      #expect(shown.thumb == theme.measured.thumb(isOn: isOn))
    }

    @Test(arguments: SwitchTheme.allCases)
    func aTitleHasSwiftUIsRoom(theme: SwitchTheme) throws {
      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch()

      #expect(shown.title.x == 0)
      #expect(shown.title.width == theme.measured.titleWidth)
    }

    @Test(arguments: SwitchTheme.allCases)
    func aRowIsAsHighAsItsSwitch(theme: SwitchTheme) throws {
      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch()

      #expect(shown.row.width == SwitchPlayer.rowWidth)
      #expect(shown.row.height == theme.measured.rowHeight)
    }

    @Test(arguments: SwitchTheme.systems)
    func aShortTitleLeavesTheSwitchAtTheEndOfTheRow(theme: SwitchTheme) throws {
      let shortTitle = MeasuredTitle(width: 24)

      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch(title: shortTitle)

      #expect(shown.title.x == 0)
      #expect(shown.track == theme.measured.track)
    }

    @Test(arguments: SwitchTheme.systems)
    func aSwitchStandsInTheMiddleOfATitleOfSeveralLines(theme: SwitchTheme) throws {
      let severalLines = MeasuredTitle(height: 86)

      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch(title: severalLines)

      #expect(shown.row.height == severalLines.height)
      #expect(shown.title.width == theme.measured.titleWidth)
      #expect(shown.track.middleY == severalLines.height / 2)
      #expect(shown.thumb.middleY == severalLines.height / 2)
    }

    // MARK: Around the row

    @Test(arguments: SwitchTheme.systems)
    func aSwitchInAPaddingEndsBeyondTheInsetAsInSwiftUI(theme: SwitchTheme) throws {
      let padding = 16.0
      let player = try SwitchPlayer {
        theme.applied(
          to: SwitchPlayer.toggle(isOn: true).padding(.horizontal, RemoteFloat(padding)))
      }

      let shown = try player.onlySwitch()

      let track = shown.track.moved(byX: shown.row.x)
      let beyondTheRow = theme.measured.track.maxX - SwitchPlayer.rowWidth
      #expect(shown.title.width == theme.measured.titleWidth - 2 * padding)
      #expect(track.maxX == SwitchPlayer.rowWidth - padding + beyondTheRow)
    }

    @Test(arguments: SwitchTheme.systems)
    func aSwitchInAListEndsBeyondTheRowsInset(theme: SwitchTheme) throws {
      let player = try SwitchPlayer(documentWidth: SwitchPlayer.rowWidth) {
        theme.applied(to: RemoteList { RemoteSection { SwitchPlayer.toggle(isOn: true) } })
      }

      let shown = try player.onlySwitch()

      let inset = shown.row.x + shown.title.x
      let track = shown.track.moved(byX: shown.row.x)
      let beyondTheRow = theme.measured.track.maxX - SwitchPlayer.rowWidth
      #expect(track.width == theme.measured.track.width)
      #expect(track.maxX == SwitchPlayer.rowWidth - inset + beyondTheRow)
    }

    /// The player cuts what lies beyond the document, as SwiftUI does inside `clipped()`.
    @Test(arguments: SwitchTheme.systems)
    func aDocumentAsWideAsTheRowMovesNothing(theme: SwitchTheme) throws {
      let player = try SwitchPlayer(documentWidth: SwitchPlayer.rowWidth) {
        theme.applied(to: SwitchPlayer.toggle(isOn: true))
      }

      let shown = try player.onlySwitch()

      #expect(shown.track == theme.measured.track)
      #expect(shown.thumb == theme.measured.thumbWhenOn)
    }

    // MARK: Which theme

    @Test func theNearestThemeGivesTheLengths() throws {
      let player = try SwitchPlayer {
        RemoteVStack {
          SwitchPlayer.toggle(isOn: true).appleTheme(.iOS27)
          SwitchPlayer.toggle(isOn: true)
        }
        .appleTheme(.iOS18)
      }

      let shown = try player.switches()

      #expect(shown.map(\.track.width) == [MeasuredSwitch.iOS27, .iOS18].map(\.track.width))
    }

    @Test func aColourSetInsideAThemeKeepsItsLengths() throws {
      let player = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: true)
          .environment(\.appleTheme.toggleOn, Paint.red.remote)
          .appleTheme(.iOS27)
      }

      #expect(try player.onlySwitch().track == MeasuredSwitch.iOS27.track)
    }
  }
#endif
