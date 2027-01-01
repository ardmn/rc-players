#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The place of a child in a box without a view, while the box around it changes. A hidden child
  /// keeps its place in the content (`BoxLayout.java:215-216`), and its place in the root adds the
  /// padding that the box has now (`LayoutComponent.java:674-706`).
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxKeptPlaceTests {
    private nonisolated static let inset: Float = 10

    /// Hidden at 0 behind a padding that then goes or comes, and hidden from the start.
    @Test(
      arguments: [NativeSwiftComponentValueType.rootX, NativeSwiftComponentValueType.rootY],
      [(inset, 0), (0, inset)] as [(before: Float, after: Float)])
    func aHiddenChildFollowsThePaddingOfItsBox(
      valueType: Int, padding: (before: Float, after: Float)
    ) throws {
      for isHiddenFromTheStart in [false, true] {
        let document = document(
          measuring: valueType, padding: padding, isHiddenFromTheStart: isHiddenFromTheStart)
        let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
        let pad = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

        let hidden = try WrapperReplay(document, steps: [hide], timeSeconds: 2)
        let padded = try WrapperReplay(document, steps: [hide, pad], timeSeconds: 2)

        #expect(hidden.components[Scene.child]?.isGone == true)
        #expect(hidden.measuredValue == Double(padding.before))
        #expect(padded.measuredValue == Double(padding.after))
      }
    }

    /// The layout looks through an empty canvas that wraps its content, and puts it at the start of
    /// the content all the same (`BoxLayout.java:232-242`, `Component.java:452-457`).
    @Test(arguments: [NativeSwiftComponentValueType.localX, NativeSwiftComponentValueType.localY])
    func anEmptyCanvasIsAtTheStartOfTheContent(valueType: Int) throws {
      let canvas = WrapperItem.node(.canvas(draws: false), componentID: Scene.child, [], [])
      let insets = BoxInsets(left: Self.inset, top: Self.inset)
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start),
        [.size(width: 50, height: 50), .operation(.insets(insets))], [canvas])
      var document = WrapperDocument(items: [Scene.inContainer([box])])
      document.measuredID = Scene.child
      document.measuredValueType = valueType

      let replay = try WrapperReplay(document, timeSeconds: 0)

      #expect(replay.measuredValue == 0)
      #expect(replay.components[Scene.child]?.frame.origin == .zero)
    }

    /// The first button hides the child, and the second one changes the padding.
    private func document(
      measuring valueType: Int, padding: (before: Float, after: Float), isHiddenFromTheStart: Bool
    ) -> WrapperDocument {
      let child = Scene.painted(
        size: CGSize(width: 20, height: 20),
        [.visibility(variable: WrapperVariables.firstVisibility)])
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start),
        [
          .size(width: 50, height: 50),
          .operation(.boundInsets(variable: WrapperVariables.offsetX)),
        ], [child])
      var document = WrapperScene.document(
        [Scene.inContainer([box])], write: WrapperScene.hiding.0,
        back: .float(variable: WrapperVariables.offsetX, newValue: padding.after))
      document.floats[WrapperVariables.offsetX] = padding.before
      if isHiddenFromTheStart {
        document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone
      }
      document.measuredID = Scene.child
      document.measuredValueType = valueType
      return document
    }
  }
#endif
