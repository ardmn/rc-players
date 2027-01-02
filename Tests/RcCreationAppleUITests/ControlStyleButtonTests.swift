import RcCreation
import RcCreationAppleUI
import Testing

/// What a chain of styles leaves of a button that is disabled.
@Suite struct ControlStyleButtonTests {
  /// A style that names itself and says whether the button it draws is enabled.
  private struct EnabledStateStyle: RemoteButtonStyle {
    let title: String
    let limit = DrawingLimit()

    func makeBody(configuration: Configuration) -> some RemoteView {
      RemoteVStack(spacing: 0) {
        if limit.allowsAnotherDrawing() { RemoteStyledView(configuration) }
        RemoteText("\(title) \(configuration.isEnabled ? "enabled" : "disabled")")
      }
    }
  }

  @Test(arguments: [false, true])
  func everyStyleOfAChainKnowsWhetherTheButtonIsEnabled(isDisabled: Bool) throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteButton("Go", action: ControlKind.action)
          .buttonStyle(EnabledStateStyle(title: "Near"))
          .buttonStyle(EnabledStateStyle(title: "Far"))
          .disabled(isDisabled)
      })

    let state = isDisabled ? "disabled" : "enabled"
    #expect(try probe.texts() == ["Go", "Far \(state)", "Near \(state)"])
  }

  @Test(arguments: [
    (isDisabled: false, tappableControls: 1), (isDisabled: true, tappableControls: 0),
  ])
  func aButtonInAChainTakesTapsOnlyWhileItIsEnabled(
    isDisabled: Bool, tappableControls: Int
  ) throws {
    let button = ControlKind.button.control(label: controlTitle)

    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        ControlKind.button.set([.around(1), .around(2)], on: button).disabled(isDisabled)
      })

    #expect(try probe.controls().count == tappableControls)
  }

  private struct DisablingStyle: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView {
      RemoteStyledView(configuration).disabled()
    }
  }

  /// Where another style of the button stands. Its stack takes the button's tap.
  enum StyleBeside: CaseIterable { case none, aroundTheDisablingOne, insideTheDisablingOne }

  @Test(arguments: StyleBeside.allCases)
  func aStyleThatDisablesItsButtonIsRefused(beside: StyleBeside) throws {
    let button = RemoteButton("Go", action: ControlKind.action)
    let state = EnabledStateStyle(title: "State")
    let document = RemoteDocument.stateTestScreen {
      switch beside {
      case .none: button.buttonStyle(DisablingStyle())
      case .aroundTheDisablingOne: button.buttonStyle(DisablingStyle()).buttonStyle(state)
      case .insideTheDisablingOne: button.buttonStyle(state).buttonStyle(DisablingStyle())
      }
    }

    #expect(throws: RemoteEncodingError.buttonDisabledInStyle) { try document.encode() }
    // https://developer.apple.com/documentation/swiftui/view/disabled(_:): no tap.
    withKnownIssue("a button's tap is written outside its styles") {
      let controls = try ControlSessionProbe(document).controls()
      #expect(controls.isEmpty)
    }
  }

  /// Hands the button to its own label, where the style that draws it is in force again.
  private struct DisabledInItsLabelStyle: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView {
      configuration.label.environment(
        \.viewForTheLabel,
        AnyRemoteView(RemoteStyledView(configuration).buttonStyle(.plain).disabled()))
    }
  }

  @Test func aButtonThatIsDisabledInItsOwnLabelIsRefused() {
    let document = RemoteDocument.stateTestScreen {
      RemoteButton(action: ControlKind.action) {
        RemoteEnvironmentReader { environment in
          if environment.isEnabled, let view = environment.viewForTheLabel {
            view
          } else {
            RemoteText("Unavailable")
          }
        }
      }
      .buttonStyle(DisabledInItsLabelStyle())
    }

    #expect(throws: RemoteEncodingError.buttonDisabledInStyle) { try document.encode() }
  }

  @Test func aStyleMayDisableAButtonThatIsDisabledAroundIt() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteButton("Go", action: ControlKind.action)
          .buttonStyle(DisablingStyle())
          .buttonStyle(EnabledStateStyle(title: "Far"))
          .disabled()
      })

    #expect(try probe.texts() == ["Go", "Far disabled"])
    #expect(try probe.controls().isEmpty)
  }

  private struct LargeRedStyle: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView {
      RemoteStyledView(configuration).controlSize(.large).tint(.red)
    }
  }

  @Test func theNextStyleSeesTheSizeAndTintSetInAStyle() throws {
    let button = RemoteButton("Go", action: ControlKind.action)

    let changedInAStyle = RemoteDocument.stateTestScreen {
      button.buttonStyle(LargeRedStyle()).buttonStyle(.bordered)
    }
    let changedAround = RemoteDocument.stateTestScreen {
      button.controlSize(.large).tint(.red).buttonStyle(.bordered)
    }
    let unchanged = RemoteDocument.stateTestScreen { button.buttonStyle(.bordered) }

    #expect(try changedInAStyle.encode() == changedAround.encode())
    #expect(try changedInAStyle.encode() != unchanged.encode())
  }
}

private struct ViewForTheLabelKey: RemoteEnvironmentKey {
  static var defaultValue: AnyRemoteView? { nil }
}

extension RemoteEnvironmentValues {
  fileprivate var viewForTheLabel: AnyRemoteView? {
    get { self[ViewForTheLabelKey.self] }
    set { self[ViewForTheLabelKey.self] = newValue }
  }
}
