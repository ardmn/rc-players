#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitGainedControlTests {
    /// The box is as wide as the alternative that is shown: 30 points, then the input's 60.
    @Test(arguments: WrapperScene.measureVersions)
    func aBoxThatGainsAHostsControlIsMeasuredAgain(measureVersion: Int) throws {
      let inputSize = CGSize(width: 60, height: 20)
      let input = WrapperItem.node(
        .textInput, componentID: Scene.secondChild, [Scene.size(inputSize)])
      let alternatives = WrapperItem.content(
        wrapperID: Scene.firstNestedBox, [], [Scene.painted(), input])
      let states = WrapperItem.node(.state, componentID: Scene.secondBox, [], [alternatives])
      let box = Scene.aligning(Scene.box, .center, [.background(.blue)], [states])
      var document = WrapperScene.document(
        [Scene.inContainer([box])],
        write: .integer(variable: WrapperVariables.stateIndex, newValue: 1),
        back: .integer(variable: WrapperVariables.stateIndex, newValue: 0),
        measureVersion: measureVersion)
      document.integers[WrapperVariables.stateIndex] = 0
      let player = try WrapperPlayer(document)
      #expect(try player.tree()[Scene.box]?.frame.width == Scene.childSize.width)

      try player.press(component: WrapperScene.toggle)

      #expect(try player.tree()[Scene.box]?.frame.width == inputSize.width)
    }
  }
#endif
