import RcCreation
import Testing

/// Which style draws a control that stands in the label of a control of its own kind.
@Suite struct ControlStyleLabelTests {
  /// SwiftUI: a button in the label of one in a style of 100 is 234 wide, 34 of them its own.
  @Test func aStyleDoesNotReachItsOwnLabel() throws {
    let kind = ControlKind.dial
    let nested = kind.control(label: kind.control(label: controlTitle))

    let styled = try screenBytes { kind.set([.labelOnly(MeasuredPadding.far)], on: nested) }

    let written = kind.labelOnly(
      label: kind.builtIn(label: controlTitle), paddings: [MeasuredPadding.far])
    #expect(try styled == screenBytes { written })
  }

  /// SwiftUI: 230 wide with label-only styles of 10 and 100.
  @Test func aControlInALabelTakesTheStyleAroundTheOneThatDrawsIt() throws {
    let kind = ControlKind.dial
    let nested = kind.control(label: kind.control(label: controlTitle))

    let styled = try screenBytes {
      kind.set([.labelOnly(MeasuredPadding.near), .labelOnly(MeasuredPadding.far)], on: nested)
    }

    let inner = kind.labelOnly(label: controlTitle, paddings: [MeasuredPadding.far])
    #expect(
      try styled == screenBytes { kind.labelOnly(label: inner, paddings: [MeasuredPadding.near]) })
  }

  /// As before there were styles that add to each other. Two buttons on one component would run
  /// both actions if the inner one had no look of its own.
  @Test func aButtonInALabelTakesTheStyleOfTheButtonAroundIt() throws {
    let kind = ControlKind.button
    let nested = kind.control(label: kind.control(label: controlTitle))

    let styled = try screenBytes { kind.set([.labelOnly(MeasuredPadding.far)], on: nested) }

    let inner = kind.labelOnly(label: controlTitle, paddings: [MeasuredPadding.far])
    #expect(
      try styled == screenBytes { kind.labelOnly(label: inner, paddings: [MeasuredPadding.far]) })
  }

  @Test func aButtonInThePlainStyleKeepsAStyleFurtherOutFromItsLabel() throws {
    let kind = ControlKind.button
    let nested = kind.control(label: kind.control(label: controlTitle))

    let plain = try screenBytes { nested.buttonStyle(.plain) }

    #expect(
      try screenBytes {
        kind.set([.labelOnly(MeasuredPadding.far)], on: nested.buttonStyle(.plain))
      }
        == plain)
  }

  /// SwiftUI: a `GroupBox` in the label of a button whose style draws that label in a `GroupBox`
  /// has its own look inside the one style set for both.
  @Test func aControlAroundAButtonsLabelKeepsItsStyleFromTheControlsInIt() throws {
    struct DialAroundLabelStyle: RemoteButtonStyle {
      func makeBody(configuration: Configuration) -> some RemoteView {
        Dial { configuration.label }
      }
    }
    let dial = ControlKind.dial
    let button = ControlKind.button
    let nested = button.control(label: dial.control(label: controlTitle))

    let styled = try screenBytes {
      dial.set([.labelOnly(MeasuredPadding.far)], on: nested.buttonStyle(DialAroundLabelStyle()))
    }

    let label = dial.labelOnly(
      label: dial.builtIn(label: controlTitle), paddings: [MeasuredPadding.far])
    #expect(try styled == screenBytes { button.control(label: label) })
  }

  /// The label in another styled control must not end the button's style before its body does.
  @Test func aStyleGoesOnWithTheNextOneAfterItsLabelInAnotherControl() throws {
    struct LabelInADialAboveStyle: RemoteButtonStyle {
      let limit = DrawingLimit()

      @RemoteViewBuilder func makeBody(configuration: Configuration) -> some RemoteView {
        if limit.allowsAnotherDrawing() {
          RemoteVStack {
            ControlKind.dial.set(
              [.labelOnly(MeasuredPadding.near)], on: Dial { configuration.label })
            RemoteStyledView(configuration)
          }
        }
      }
    }
    struct WrittenOutStyle: RemoteButtonStyle {
      func makeBody(configuration: Configuration) -> some RemoteView {
        RemoteVStack {
          configuration.label.padding(RemoteFloat(MeasuredPadding.near))
          configuration.label
        }
      }
    }
    let button = RemoteButton("Go", action: ControlKind.action)

    let styled = try screenBytes { button.buttonStyle(LabelInADialAboveStyle()) }

    #expect(try styled == screenBytes { button.buttonStyle(WrittenOutStyle()) })
  }

  /// A style of another kind stays in force in a label.
  @Test func aButtonInADialsLabelKeepsTheButtonsStyle() throws {
    let nested = Dial { ControlKind.button.control(label: controlTitle) }

    let styled = try screenBytes {
      ControlKind.button.set([.around(1)], on: ControlKind.dial.set([.labelOnly(2)], on: nested))
    }

    let button = ControlKind.button.builtIn(label: controlTitle, paddings: [1])
    #expect(try styled == screenBytes { button.padding(2) })
  }

  /// Its body goes on after a button, whose label takes the button's style off the list for a while.
  private struct ButtonAboveTheDialStyle: RemoteStyle {
    let button: AnyRemoteView
    let limit = DrawingLimit()

    func makeBody(configuration: DialConfiguration) -> some RemoteView {
      RemoteVStack(spacing: 0) {
        if limit.allowsAnotherDrawing() {
          button
          RemoteStyledView(configuration)
        }
      }
    }
  }

  @Test func aStyleGoesOnWithTheNextOneAfterAButtonInItsBody() throws {
    let dial = ControlKind.dial
    let button = AnyRemoteView(
      ControlKind.button.control(label: controlTitle).buttonStyle(.bordered))

    let styled = try screenBytes {
      dial.control(label: controlTitle).controlStyle(ButtonAboveTheDialStyle(button: button))
    }

    let written = try screenBytes {
      RemoteVStack(spacing: 0) {
        button
        dial.builtIn(label: controlTitle)
      }
    }
    #expect(styled == written)
  }

  /// A row spaces a plain button by the views of its label.
  @Test func anAutomaticButtonStandsInARowAsOneWithoutAStyle() throws {
    let button = RemoteButton(action: ControlKind.action) {
      controlTitle
      controlTitle
    }

    let automatic = try screenBytes {
      RemoteHStack {
        controlTitle
        button.buttonStyle(.automatic)
      }
    }

    let withoutAStyle = try screenBytes {
      RemoteHStack {
        controlTitle
        button
      }
    }
    #expect(automatic == withoutAStyle)
  }

  @Test(arguments: ControlKind.allCases)
  func manyControlsInEachOthersLabelsAreWritten(kind: ControlKind) throws {
    let depth = 64
    let controls = NestedControls(levels: Array(repeating: [], count: depth))

    #expect(try screenBytes { controls.styled(kind) } == screenBytes { controls.written(kind) })
  }
}
