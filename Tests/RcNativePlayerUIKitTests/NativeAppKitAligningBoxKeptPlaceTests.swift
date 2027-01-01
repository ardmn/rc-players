#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The read place of a hidden child while the box around it changes. It keeps its place in the
  /// content (`BoxLayout.java:215-216`), and its place in the root adds the padding that the box has
  /// now (`LayoutComponent.java:674-706`). The box keeps its view, so the misses here are main's.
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
          measuring: valueType, box: [Self.boundPadding], values: padding,
          isHiddenFromTheStart: isHiddenFromTheStart)
        let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
        let pad = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

        let hidden = try WrapperReplay(document, steps: [hide], timeSeconds: 2)
        let padded = try WrapperReplay(document, steps: [hide, pad], timeSeconds: 2)

        #expect(hidden.components[Scene.child]?.isGone == true)
        #expect(padded.components[Scene.child]?.isGone == true)
        let missesThePaddingItOpenedWith = isHiddenFromTheStart && padding.before != 0
        withKnownIssue("main publishes 0 for a child that was never placed") {
          #expect(hidden.measuredValue == Double(padding.before))
        } when: {
          missesThePaddingItOpenedWith
        }
        withKnownIssue("main keeps the place in the root that the child last had") {
          #expect(padded.measuredValue == Double(padding.after))
        } when: {
          !missesThePaddingItOpenedWith
        }
      }
    }

    /// A change of the offset alone publishes nothing new for a hidden child.
    @Test(
      arguments: [NativeSwiftComponentValueType.rootX, NativeSwiftComponentValueType.rootY],
      [false, true])
    func aHiddenChildIsPublishedWithoutItsOwnOffset(
      valueType: Int, isHiddenFromTheStart: Bool
    ) throws {
      let document = document(
        measuring: valueType,
        child: [.operation(.boundOffset(variable: WrapperVariables.offsetX))],
        values: (0, Self.inset), isHiddenFromTheStart: isHiddenFromTheStart)
      let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
      let move = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

      let moved = try WrapperReplay(document, steps: [hide, move], timeSeconds: 2)

      #expect(moved.components[Scene.child]?.isGone == true)
      #expect(moved.measuredValue == 0)
    }

    /// A change of the offset alone publishes nothing for a child that was hidden from the start.
    @Test(arguments: [
      NativeSwiftComponentValueType.rootX, NativeSwiftComponentValueType.rootY,
      NativeSwiftComponentValueType.localX, NativeSwiftComponentValueType.localY,
    ])
    func aChildHiddenFromTheStartIsNotMovedByItsOffset(valueType: Int) throws {
      let moved: Float = 7.25
      let document = document(
        measuring: valueType,
        child: [.operation(.boundOffset(variable: WrapperVariables.offsetX))],
        values: (0, moved), isHiddenFromTheStart: true)
      let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
      let move = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

      let replay = try WrapperReplay(document, steps: [hide, move], timeSeconds: 2)

      #expect(replay.components[Scene.child]?.isGone == true)
      let isRootPlace =
        valueType == NativeSwiftComponentValueType.rootX
        || valueType == NativeSwiftComponentValueType.rootY
      withKnownIssue("main takes the offset off a child that was never placed") {
        #expect(replay.measuredValue == 0)
      } when: {
        !isRootPlace
      }
    }

    /// A FitBox none of whose children fit was measured before it hides itself
    /// (`CompositionalMeasurePolicy.java:591`, `FitBoxLayout.java:445-449`).
    @Test(arguments: [NativeSwiftComponentValueType.rootX, NativeSwiftComponentValueType.rootY])
    func aChildThatHidesItselfIsPublishedWithoutItsOwnOffset(valueType: Int) throws {
      let fitBox = WrapperItem.node(
        .fitBox, componentID: Scene.child,
        [.operation(.boundOffset(variable: WrapperVariables.offsetX))],
        [Scene.painted(Scene.sibling, .red, size: CGSize(width: 200, height: 200))])
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start), [.size(width: 50, height: 50)], [fitBox])
      var document = WrapperDocument(items: [Scene.inContainer([box])])
      document.floats[WrapperVariables.offsetX] = Self.inset
      document.measuredID = Scene.child
      document.measuredValueType = valueType

      let replay = try WrapperReplay(document, timeSeconds: 0)

      #expect(replay.components[Scene.child]?.isGone == true)
      #expect(replay.measuredValue == 0)
    }

    /// One variable is the padding and the time from which the child draws, for which it gets a new
    /// view.
    @Test(arguments: [NativeSwiftComponentValueType.rootX, NativeSwiftComponentValueType.rootY])
    func aHiddenChildInANewViewFollowsThePaddingOfItsBox(valueType: Int) throws {
      let drawing = WrapperModifier.drawFrom(variable: WrapperVariables.offsetX, side: Self.inset)
      let fixedPadding: Float = 3
      let document = document(
        measuring: valueType, box: [Self.boundPadding, .padding(fixedPadding)], child: [drawing],
        values: (Self.inset, 0))
      let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
      let drawAndPad = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

      let replay = try WrapperReplay(document, steps: [hide, drawAndPad], timeSeconds: 2)

      #expect(replay.components[Scene.child]?.isGone == true)
      withKnownIssue("main publishes 0 for the child in its new view") {
        #expect(replay.measuredValue == Double(fixedPadding))
      }

      let player = try WrapperPlayer(document)
      try player.press(component: WrapperScene.toggle)
      let hidden = try #require(player.views(of: [Scene.child])[Scene.child])
      try player.press(component: WrapperScene.restore)
      let padded = try #require(player.views(of: [Scene.child])[Scene.child])

      #expect(padded !== hidden)
      withKnownIssue("main leaves the new view at zero") {
        #expect(
          padded.frame.origin == CGPoint(x: CGFloat(fixedPadding), y: CGFloat(fixedPadding)))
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

      withKnownIssue("main takes the padding off a canvas that it never placed") {
        #expect(replay.measuredValue == 0)
        #expect(replay.components[Scene.child]?.frame.origin == .zero)
      }
    }

    private static let boundPadding = WrapperModifier.operation(
      .boundInsets(variable: WrapperVariables.offsetX))

    /// The first button hides the child, and the second one changes the bound variable.
    private func document(
      measuring valueType: Int, box boxModifiers: [WrapperModifier] = [],
      child childModifiers: [WrapperModifier] = [], values: (before: Float, after: Float),
      isHiddenFromTheStart: Bool = false
    ) -> WrapperDocument {
      let child = Scene.painted(
        size: CGSize(width: 20, height: 20),
        childModifiers + [.visibility(variable: WrapperVariables.firstVisibility)])
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start),
        [.size(width: 50, height: 50)] + boxModifiers, [child])
      var document = WrapperScene.document(
        [Scene.inContainer([box])], write: WrapperScene.hiding.0,
        back: .float(variable: WrapperVariables.offsetX, newValue: values.after))
      document.floats[WrapperVariables.offsetX] = values.before
      if isHiddenFromTheStart {
        document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone
      }
      document.measuredID = Scene.child
      document.measuredValueType = valueType
      return document
    }
  }
#endif
