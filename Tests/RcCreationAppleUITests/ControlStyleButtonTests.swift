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
}
