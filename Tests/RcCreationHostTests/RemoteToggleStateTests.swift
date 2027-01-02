#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// The place of a switch's parts while its document plays.
  @Suite struct RemoteToggleStateTests {
    private static let measured = MeasuredSwitch.iOS18

    @Test func aTapMovesEverySwitchOfTheSameVariable() throws {
      let player = try SwitchPlayer {
        RemoteVStack {
          SwitchPlayer.toggle(isOn: false, title: "First")
          SwitchPlayer.toggle(isOn: false, title: "Second")
        }
      }

      try player.tapRow(1)

      #expect(
        try player.switches().map(\.thumb) == [
          Self.measured.thumbWhenOn, Self.measured.thumbWhenOn,
        ])
    }

    @Test func aTapMovesNoSwitchOfAnotherVariable() throws {
      let player = try SwitchPlayer {
        RemoteVStack {
          RemoteToggle("First", isOn: RemoteVariable("first", default: false))
          RemoteToggle("Second", isOn: RemoteVariable("second", default: false))
        }
      }

      try player.tapRow(1)

      #expect(
        try player.switches().map(\.thumb) == [
          Self.measured.thumbWhenOff, Self.measured.thumbWhenOn,
        ])
    }

    // MARK: A switch in a branch

    private static let showsSwitch = RemoteVariable("showsSwitch", default: true)

    private func playerWithASwitchInABranch(isShown: Bool) throws -> SwitchPlayer {
      let player = try SwitchPlayer {
        RemoteSwitch(Self.showsSwitch) { showsSwitch in
          if showsSwitch { SwitchPlayer.toggle(isOn: false) } else { RemoteText("No switch") }
        }
      }
      if !isShown { try setBranch(ofTheSwitch: false, in: player) }
      return player
    }

    private func setBranch(ofTheSwitch isShown: Bool, in player: SwitchPlayer) throws {
      try #require(player.session.setInteger(isShown ? 1 : 0, for: Self.showsSwitch.name))
    }

    @Test func aSwitchKeepsItsValueAndPlaceWhenItsBranchIsShownAgain() throws {
      let player = try playerWithASwitchInABranch(isShown: true)
      try player.tapRow()

      try setBranch(ofTheSwitch: false, in: player)
      let switchesWhileHidden = try player.switches()
      try setBranch(ofTheSwitch: true, in: player)

      let shown = try player.onlySwitch()
      #expect(switchesWhileHidden.isEmpty)
      #expect(shown.track == Self.measured.track)
      #expect(shown.thumb == Self.measured.thumbWhenOn)
      #expect(shown.spokenState == "On")
    }

    @Test func aHostsValueForAHiddenSwitchIsShownWithItsBranch() throws {
      let player = try playerWithASwitchInABranch(isShown: false)
      try #require(player.session.setInteger(1, for: SwitchPlayer.variableName))

      try setBranch(ofTheSwitch: true, in: player)

      let shown = try player.onlySwitch()
      #expect(shown.track == Self.measured.track)
      #expect(shown.thumb == Self.measured.thumbWhenOn)
    }

    // MARK: A title that changes

    @Test func aTitleThatTheHostChangesLeavesTheSwitchInItsPlace() throws {
      let guests = RemoteVariable("guests", default: 2)
      let player = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: true, title: "Guests \(guests)")
      }

      let newGuests = 11
      try #require(player.session.setInteger(newGuests, for: guests.name))

      let shown = try player.onlySwitch()
      #expect(try player.texts() == ["Guests \(newGuests)"])
      #expect(shown.track == Self.measured.track)
      #expect(shown.thumb == Self.measured.thumbWhenOn)
    }

    #if RemoteState
      /// A button that counts, above a switch with the count in its title.
      private struct CountingScreen: RemoteView {
        @RemoteState private var count = 0
        @RemoteState private var isOn = false

        var body: some RemoteView {
          RemoteVStack {
            RemoteButton("Add", action: $count.set(to: count + 1)).buttonStyle(.plain)
            RemoteToggle("Count \(count)", isOn: $isOn)
          }
        }
      }

      @Test func aTitleBuiltOnStateChangesAndTheSwitchStandsStill() throws {
        let player = try SwitchPlayer { CountingScreen() }
        let button = 0
        let switchRow = 1
        try player.tapRow(switchRow)

        try player.tapRow(button)

        let shown = try player.onlySwitch()
        #expect(try player.texts() == ["Add", "Count 1"])
        #expect(shown.track == Self.measured.track)
        #expect(shown.thumb == Self.measured.thumbWhenOn)
        #expect(shown.spokenState == "On")
      }
    #endif
  }
#endif
