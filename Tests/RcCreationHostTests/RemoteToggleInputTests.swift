#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcCreationAppleUI
  import Testing

  /// What takes a tap, and what assistive technologies and the keyboard find, in the AppKit player.
  @MainActor @Suite struct RemoteToggleInputTests {
    private static let title = "Wi-Fi"

    private func toggle(isOn: Bool) -> AnyRemoteView {
      AnyRemoteView(
        RemoteToggle(RemoteString(Self.title), isOn: RemoteVariable("wifi", default: isOn))
          .environment(\.appleTheme.toggleOn, Paint.green.remote)
          .environment(\.appleTheme.toggleOff, Paint.blue.remote)
          .environment(\.appleTheme.thumb, Paint.red.remote))
    }

    private func isOn(_ player: LivePlayer) throws -> Bool {
      let picture = try player.picture()
      return picture.bounds(of: .green) != nil && picture.bounds(of: .blue) == nil
    }

    // MARK: Tap

    /// A part of a switch that is on, in a row as wide as the canvas.
    enum Part: CaseIterable {
      case title, track, thumb

      var pointsFromTheEndOfTheRow: Double {
        switch self {
        case .title: 190
        case .track: 40
        case .thumb: 14
        }
      }
    }

    @Test(arguments: Part.allCases)
    func oneTargetTakesATapOnEachPart(part: Part) throws {
      let middleOfTheRow = 15.0
      let point = CGPoint(
        x: FrameCanvas.width - part.pointsFromTheEndOfTheRow, y: middleOfTheRow)

      let receivers = try tapReceivers(at: point) { toggle(isOn: true) }

      #expect(receivers == 1)
    }

    // MARK: VoiceOver

    @Test(arguments: [true, false])
    func aSwitchIsOneElementWithItsTitleAndState(isOn: Bool) throws {
      let player = try LivePlayer { toggle(isOn: isOn) }
      defer { player.close() }

      let children = try #require(player.view.accessibilityChildren())
      let elements = children.compactMap { $0 as? any NSAccessibilityProtocol }

      #expect(elements.map { $0.accessibilityLabel() } == [Self.title])
      #expect(elements.map { $0.accessibilityValue() as? String } == [isOn ? "On" : "Off"])
      #expect(elements.map { $0.accessibilityRole() } == [.checkBox])
      #expect(elements.map { $0.accessibilitySubrole() } == [.switch])
    }

    @Test(arguments: [true, false])
    func aPressByVoiceOverTurnsTheSwitch(startsOn: Bool) throws {
      let player = try LivePlayer { toggle(isOn: startsOn) }
      defer { player.close() }

      try player.press(Self.title)

      #expect(try isOn(player) == !startsOn)
    }
  }
#endif
