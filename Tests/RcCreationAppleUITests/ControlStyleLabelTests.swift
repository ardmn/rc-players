import RcCreation
import Testing

/// Which style draws a control that stands in the label of a control of its own kind.
@Suite struct ControlStyleLabelTests {
  /// SwiftUI: a button in the label of one in a style of 100 is 234 wide, 34 of them its own.
  @Test(arguments: ControlKind.allCases)
  func aStyleDoesNotReachItsOwnLabel(kind: ControlKind) throws {
    let nested = kind.control(label: kind.control(label: controlTitle))

    let styled = try screenBytes { kind.set([.labelOnly(MeasuredPadding.far)], on: nested) }

    let written = kind.labelOnly(
      label: kind.builtIn(label: controlTitle), paddings: [MeasuredPadding.far])
    #expect(try styled == screenBytes { written })
  }

  /// SwiftUI: 230 wide with label-only styles of 10 and 100.
  @Test(arguments: ControlKind.allCases)
  func aControlInALabelTakesTheStyleAroundTheOneThatDrawsIt(kind: ControlKind) throws {
    let nested = kind.control(label: kind.control(label: controlTitle))

    let styled = try screenBytes {
      kind.set([.labelOnly(MeasuredPadding.near), .labelOnly(MeasuredPadding.far)], on: nested)
    }

    let inner = kind.labelOnly(label: controlTitle, paddings: [MeasuredPadding.far])
    #expect(
      try styled == screenBytes { kind.labelOnly(label: inner, paddings: [MeasuredPadding.near]) })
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

  @Test(arguments: ControlKind.allCases)
  func manyControlsInEachOthersLabelsAreWritten(kind: ControlKind) throws {
    let depth = 64
    let controls = NestedControls(levels: Array(repeating: [], count: depth))

    #expect(try screenBytes { controls.styled(kind) } == screenBytes { controls.written(kind) })
  }
}
