import RcCreation
import Testing

/// Every sort of style, in every order of two, in every place, and random deeper ones.
@Suite struct ControlStyleSpaceTests {
  private func expectWrittenByHand(
    _ controls: NestedControls, _ kind: ControlKind, in place: ControlPlace = .alone,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let styled = try screenBytes { place.screen(of: controls.styled(kind)) }

    let written = try screenBytes { place.screen(of: controls.written(kind)) }
    #expect(styled == written, "\(place)", sourceLocation: sourceLocation)
  }

  @Test(arguments: ControlKind.allCases, NestedControls.alone)
  func aChainIsDrawnAsWrittenByHandInEveryPlace(
    kind: ControlKind, controls: NestedControls
  ) throws {
    for place in ControlPlace.allCases { try expectWrittenByHand(controls, kind, in: place) }
  }

  @Test(arguments: ControlKind.allCases, NestedControls.inALabel)
  func aControlInALabelIsDrawnAsWrittenByHand(kind: ControlKind, controls: NestedControls) throws {
    try expectWrittenByHand(controls, kind)
  }

  @Test(arguments: ControlKind.allCases, NestedControls.random)
  func randomChainsAreDrawnAsWrittenByHand(kind: ControlKind, controls: NestedControls) throws {
    try expectWrittenByHand(controls, kind)
  }
}
