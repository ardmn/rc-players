#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// `RemoteToggle` in a row laid out right to left, beside SwiftUI's `Toggle`.
  @Suite struct RemoteToggleRightToLeftTests {
    @Test(arguments: SwitchTheme.systems)
    func theTitleBeginsWhereSwiftUIsDoes(theme: SwitchTheme) throws {
      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch(.rightToLeft)

      #expect(shown.title.x == theme.measured.rightToLeftTitle)
      #expect(shown.title.maxX == SwitchPlayer.rowWidth)
    }

    @Test(arguments: SwitchTheme.systems, [true, false])
    func theThumbStandsOnTheOtherSideOfItsTrack(theme: SwitchTheme, isOn: Bool) throws {
      let shown = try SwitchPlayer(in: theme, isOn: isOn).onlySwitch(.rightToLeft)

      #expect(shown.thumbInsets == theme.measured.thumbInsets(isOn: isOn, rightToLeft: true))
    }

    /// An offset is not turned round on iPhone, so the switch stands over the title's side.
    @Test(arguments: SwitchTheme.systems)
    func theTrackBeginsAtTheRowsEdge(theme: SwitchTheme) throws {
      let shown = try SwitchPlayer(in: theme, isOn: true).onlySwitch(.rightToLeft)

      #expect(shown.track.width == theme.measured.track.width)
      let tooFarRight = shown.track.x - theme.measured.rightToLeftTrack
      #expect((0...2).contains(tooFarRight), "\(tooFarRight) points")
      withKnownIssue("A switch is 2 points too far right in a row laid out right to left") {
        #expect(tooFarRight == 0)
      }
    }
  }
#endif
