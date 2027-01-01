#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import RcCreationAppleUI
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// A host's integer behind a switch: 0 is off and every other one is on, as AndroidX reads it
  /// (`RemoteBoolean.fromRemoteInt`, RemoteBoolean.kt:213 at 81a15b38f0c7).
  @Suite struct RemoteToggleHostValueTests {
    /// iOS `systemGreen` in light mode: a track that is on.
    private static let systemGreen: UInt32 = 0xFF34_C759
    static let hostValues = [0, 1, 2, -1, Int(Int32.min), Int(Int32.max)]

    private func player(writing hostValue: Int) throws -> SwitchPlayer {
      let isOnAtFirst = hostValue == 0
      let player = try SwitchPlayer(in: .iOS18, isOn: isOnAtFirst)
      try #require(player.session.setInteger(hostValue, for: SwitchPlayer.variableName))
      return player
    }

    private func spokenState(isOn: Bool) -> String { isOn ? "On" : "Off" }

    // MARK: What is shown

    @Test(arguments: hostValues)
    func theThumbStandsOnTheSideOfTheValue(hostValue: Int) throws {
      let shown = try player(writing: hostValue).onlySwitch()

      #expect(shown.hasThumbAtTheEnd == (hostValue != 0))
    }

    @Test(arguments: hostValues)
    func theTrackHasTheColourOfTheValue(hostValue: Int) throws {
      let shown = try player(writing: hostValue).onlySwitch()

      #expect((shown.trackARGB == Self.systemGreen) == (hostValue != 0))
    }

    @Test(arguments: hostValues)
    func voiceOverSaysTheStateOfTheValue(hostValue: Int) throws {
      let shown = try player(writing: hostValue).onlySwitch()

      #expect(shown.spokenState == spokenState(isOn: hostValue != 0))
    }

    // MARK: A tap

    @Test(arguments: hostValues)
    func aTapTurnsTheShownStateRound(hostValue: Int) throws {
      let player = try player(writing: hostValue)

      try player.tapRow()

      let shown = try player.onlySwitch()
      let isOnAfterTheTap = hostValue == 0
      #expect(shown.hasThumbAtTheEnd == isOnAfterTheTap)
      #expect((shown.trackARGB == Self.systemGreen) == isOnAfterTheTap)
      #expect(shown.spokenState == spokenState(isOn: isOnAfterTheTap))
    }

    @Test(arguments: hostValues)
    func aSecondTapReturnsToTheFirstState(hostValue: Int) throws {
      let player = try player(writing: hostValue)

      try player.tapRow()
      try player.tapRow()

      let shown = try player.onlySwitch()
      #expect(shown.hasThumbAtTheEnd == (hostValue != 0))
      #expect(shown.spokenState == spokenState(isOn: hostValue != 0))
    }

    // MARK: Other readers of the value

    /// A view beside the switch that shows a word while the same value is true.
    enum Reader: String, CaseIterable, Sendable {
      case select, visible, remoteIf, remoteSwitch

      /// The host's integers that this view reads in another way than `select` does.
      var valuesReadInAnotherWay: [Int] {
        switch self {
        case .select: []
        case .visible: [2, -1]
        case .remoteIf, .remoteSwitch: [-1]
        }
      }

      @RemoteViewBuilder func view(of isOn: RemoteBool) -> some RemoteView {
        let textWhenOn = RemoteString(rawValue)
        switch self {
        case .select: RemoteText(isOn.select(ifTrue: textWhenOn, ifFalse: "off"))
        case .visible: RemoteText(textWhenOn).visible(if: isOn)
        case .remoteIf: RemoteIf(isOn) { RemoteText(textWhenOn) }
        case .remoteSwitch:
          RemoteSwitch(isOn) { isOn in
            if isOn { RemoteText(textWhenOn) } else { RemoteText("off") }
          }
        }
      }
    }

    private static let valuesOfTheReaders = [0, 1, 2, -1]

    @Test(arguments: Reader.allCases, valuesOfTheReaders)
    func aReaderBesideTheSwitchAgreesWithIt(reader: Reader, hostValue: Int) throws {
      let isOn = RemoteVariable(SwitchPlayer.variableName, default: hostValue == 0)
      let player = try SwitchPlayer {
        RemoteVStack {
          RemoteToggle("On", isOn: isOn)
          reader.view(of: RemoteBool(isOn))
        }
      }
      try #require(player.session.setInteger(hostValue, for: isOn.name))

      let isSwitchOn = try player.onlySwitch().hasThumbAtTheEnd
      let isWordSeen = try player.seenTexts().contains(reader.rawValue)

      if reader.valuesReadInAnotherWay.contains(hostValue) {
        withKnownIssue("A host's Bool that is neither 0 nor 1 is read raw by this view") {
          #expect(isWordSeen == isSwitchOn)
        }
      } else {
        #expect(isWordSeen == isSwitchOn)
      }
    }
  }

  extension SwitchPlayer {
    /// The texts a user sees: none under a node that is gone or invisible.
    fileprivate func seenTexts() throws -> [String] {
      func seen(_ node: NativeSwiftNodeSnapshot) -> [String] {
        node.visibility == NativeSwiftVisibility.visible
          ? [node.text?.value].compactMap { $0 } + node.children.flatMap(seen) : []
      }
      return seen(try session.snapshot().root)
    }
  }
#endif
