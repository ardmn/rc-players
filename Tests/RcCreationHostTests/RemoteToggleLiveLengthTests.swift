#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  import RcCreationAppleUI
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  /// One document whose switch takes the lengths of the system from the player or the host.
  @Suite struct RemoteToggleLiveLengthTests {
    /// A length that differs between the systems, as a variable that starts with iOS 18's number.
    struct LiveLength: Sendable, CustomTestStringConvertible {
      let name: String
      let path: ThemeLengthPath
      let lengthsPath: WritableKeyPath<SwitchLengths, Double> & Sendable

      var testDescription: String { name }
      var iOS27: Double { SwitchLengths.iOS27[keyPath: lengthsPath] }

      func set(in theme: inout RemoteAppleTheme) {
        let start = SwitchLengths.iOS18[keyPath: lengthsPath]
        theme[keyPath: path] = RemoteFloat(RemoteVariable(name, default: start))
      }

      static let all = [
        LiveLength(name: "width", path: \.toggleWidth, lengthsPath: \.width),
        LiveLength(name: "height", path: \.toggleHeight, lengthsPath: \.height),
        LiveLength(name: "thumbWidth", path: \.toggleThumbWidth, lengthsPath: \.thumbWidth),
      ]
    }

    private static func liveTheme(_ lengths: [LiveLength] = LiveLength.all) -> RemoteAppleTheme {
      var theme = RemoteAppleTheme.iOS18
      for length in lengths { length.set(in: &theme) }
      return theme
    }

    private func write(_ length: LiveLength, in player: SwitchPlayer) throws {
      try #require(player.session.setNamedValue(.float(Float(length.iOS27)), for: length.name))
    }

    @Test(arguments: [true, false])
    func aSwitchWithVariablesStartsAsInIOS18(isOn: Bool) throws {
      let shown = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: isOn).appleTheme(Self.liveTheme())
      }.onlySwitch()

      #expect(shown.track == MeasuredSwitch.iOS18.track)
      #expect(shown.thumb == MeasuredSwitch.iOS18.thumb(isOn: isOn))
    }

    @Test(arguments: [true, false])
    func theHostsLengthsOfIOS27MakeTheRowOfIOS27(isOn: Bool) throws {
      let player = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: isOn).appleTheme(Self.liveTheme())
      }

      for length in LiveLength.all { try write(length, in: player) }

      let shown = try player.onlySwitch()
      #expect(shown.title.width == MeasuredSwitch.iOS27.titleWidth)
      #expect(shown.track == MeasuredSwitch.iOS27.track)
      #expect(shown.thumb == MeasuredSwitch.iOS27.thumb(isOn: isOn))
      #expect(shown.row.height == MeasuredSwitch.iOS27.rowHeight)
    }

    @Test(arguments: LiveLength.all, [true, false])
    func oneLengthThatTheHostWritesMovesOnlyWhatItNames(length: LiveLength, isOn: Bool) throws {
      let player = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: isOn).appleTheme(Self.liveTheme([length]))
      }

      try write(length, in: player)

      var expected = SwitchLengths.iOS18
      expected[keyPath: length.lengthsPath] = length.iOS27
      let shown = try player.onlySwitch()
      #expect(shown.title.width == expected.titleWidth)
      #expect(shown.track == expected.track)
      #expect(shown.thumb == expected.thumb(isOn: isOn))
    }

    @Test func aTapAfterTheHostsLengthsMovesTheThumbInTheNewTrack() throws {
      let player = try SwitchPlayer {
        SwitchPlayer.toggle(isOn: false).appleTheme(Self.liveTheme())
      }
      for length in LiveLength.all { try write(length, in: player) }

      try player.tapRow()

      #expect(try player.onlySwitch().thumb == MeasuredSwitch.iOS27.thumbWhenOn)
    }

    /// The ends follow a height the host writes: 28 in place of 31.
    @MainActor @Test func theEndsStayRoundAfterTheHostsHeight() throws {
      let theme = Self.liveTheme()
      let namedValues = Dictionary(
        uniqueKeysWithValues: LiveLength.all.map { ($0.name, $0.iOS27) })
      let picture = try SwitchPicture(
        in: .none, isOn: true, scale: 2, writing: namedValues
      ) { toggle in
        AnyRemoteView(
          toggle
            .environment(\.appleTheme.toggleWidth, theme.toggleWidth)
            .environment(\.appleTheme.toggleHeight, theme.toggleHeight)
            .environment(\.appleTheme.toggleThumbWidth, theme.toggleThumbWidth))
      }

      let track = picture.edgePaints(of: try picture.box(of: [.green, .red]))
      let thumb = picture.edgePaints(of: try picture.box(of: [.red]))

      #expect(track.corners.allSatisfy { $0 != .green && $0 != .red })
      #expect(track.middles == [.green, .green, .green, .green])
      #expect(thumb.corners.allSatisfy { $0 != .red })
      #expect(thumb.middles == [.red, .red, .red, .red])
    }
  }
#endif
