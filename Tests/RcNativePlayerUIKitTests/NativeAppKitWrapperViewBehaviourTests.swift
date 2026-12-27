#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = WrapperScene
  private typealias CountParent = NativeAppKitWrapperViewCountTests.Parent
  private typealias OnParent = NativeAppKitWrapperViewCountTests.OnParent
  private typealias OnWrapper = NativeAppKitKeptWrapperViewTests.OnWrapper

  private func action(_ actionID: Int) -> String {
    String(describing: RemoteComposeNativePlayerEvent.action(id: actionID))
  }

  private func square(_ side: Float, x: Float = 0, y: Float = 0) -> CGRect {
    CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(side), height: CGFloat(side))
  }

  private let smallerThanTheDocumentSide = 60
  private let largerThanTheDocumentSide = 200

  /// A lone bare wrapper changes nothing a user can see or do.
  @MainActor @Suite struct NativeAppKitWrapperViewBehaviourTests {
    enum ChildShape: CaseIterable {
      case text, image, box, largerThanTheParent, movedOutOfTheParent, clickable, scrolling

      var item: WrapperItem {
        let side = WrapperScene.childSide
        let larger = WrapperScene.parentSide + side
        return switch self {
        case .text: .node(.text, componentID: WrapperScene.first)
        case .image:
          .node(.image, componentID: WrapperScene.first, [.size(width: side, height: side)])
        case .box:
          .node(
            .box, componentID: WrapperScene.first,
            [.size(width: side, height: side), .background(.red)])
        case .largerThanTheParent: WrapperScene.box(WrapperScene.first, side: larger)
        case .movedOutOfTheParent:
          WrapperScene.box(WrapperScene.first, [.offset(x: larger, y: 0)])
        case .clickable: WrapperScene.box(WrapperScene.first)
        case .scrolling:
          .node(
            .row, componentID: WrapperScene.first,
            [.size(width: side, height: side), .horizontalScroll],
            [
              .content(
                wrapperID: WrapperScene.innerWrapper, [],
                [WrapperScene.box(WrapperScene.second, side: larger)])
            ])
        }
      }
    }

    @Test(arguments: OnParent.allCases, Scene.measureVersions)
    fileprivate func theParentsOperationsBehaveAsWithAKeptWrapper(
      onParent: OnParent, measureVersion: Int
    )
      throws
    {
      let (write, back) = Scene.hiding
      let items = [Scene.wrapped(Scene.overlappingChildren)]
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.box, onParent.modifiers, items)], write: write, back: back,
          measureVersion: measureVersion))

      try twins.expectSame("opened")
      try twins.both { try $0.press(component: Scene.toggle) }
      try twins.expectSame("first update")
      try twins.both { try $0.press(component: Scene.restore) }

      try twins.expectSame("second update")
    }

    @Test(arguments: ChildShape.allCases)
    func everyKindOfChildBehavesAsUnderAKeptWrapper(child: ChildShape) throws {
      let document = WrapperDocument(items: [Scene.parentNode([Scene.wrapped([child.item])])])

      let twins = try WrapperTwins(document)

      try twins.expectSame("opened")
    }

    @Test(arguments: CountParent.allCases)
    fileprivate func everyContainerPlacesItsChildrenWhereAKeptWrapperDoes(parent: CountParent)
      throws
    {
      let items = [Scene.wrapped([Scene.box(Scene.first), Scene.box(Scene.second, .blue)])]

      let twins = try WrapperTwins(
        WrapperDocument(items: [Scene.parentNode(parent.kind, [], items)]))

      try twins.expectSame("opened")
    }

    @Test(arguments: [1, 2, Scene.deepNesting])
    func childrenKeepTheirFramesAtEveryDepth(depth: Int) throws {
      let items = [Scene.nested(depth: depth, [Scene.box(Scene.first)])]

      let player = try WrapperPlayer(
        WrapperDocument(items: [Scene.parentNode(.box, [.padding(Scene.inset)], items)]))

      #expect(
        player.frame(of: Scene.first)
          == square(Scene.childSide, x: Scene.inset, y: Scene.inset))
      let middle = CGFloat(Scene.inset) + Scene.childMiddle.x
      #expect(try player.press(at: CGPoint(x: middle, y: middle)) == [action(Scene.first)])
    }

    /// The wrapper's own operation changes its value; no view is replaced.
    @Test(arguments: [true, false])
    func aWrappersOwnOperationUpdatesWithoutReplacingTheChild(isOffset: Bool) throws {
      let modifier: WrapperModifier =
        isOffset
        ? .boundOffsetX(variable: WrapperVariables.offsetX)
        : .visibility(variable: WrapperVariables.firstVisibility)
      let moved: ClickWrite = .float(variable: WrapperVariables.offsetX, newValue: Scene.inset)
      let notMoved: ClickWrite = .float(variable: WrapperVariables.offsetX, newValue: 0)
      let (hide, show) = Scene.hiding
      let items = [Scene.wrapped([Scene.box(Scene.first)], [modifier])]
      let player = try WrapperPlayer(
        Scene.document(
          [Scene.parentNode(items)], write: isOffset ? moved : hide,
          back: isOffset ? notMoved : show))
      let wrapper = try #require(player.view.componentView(withID: Scene.wrapper))
      let child = try #require(player.view.componentView(withID: Scene.first))

      try player.press(component: Scene.toggle)
      let updated = player.frame(of: Scene.first)
      try player.press(component: Scene.restore)

      #expect(updated == (isOffset ? square(Scene.childSide, x: Scene.inset) : nil))
      #expect(player.view.componentView(withID: Scene.wrapper) === wrapper)
      #expect(player.view.componentView(withID: Scene.first) === child)
      #expect(player.frame(of: Scene.first) == square(Scene.childSide))
    }

    @Test(arguments: Scene.measureVersions)
    func aChildRemovedAndAddedUnderABareWrapperReturnsToItsPlace(measureVersion: Int) throws {
      let (write, back) = Scene.hiding
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, [.visibility(variable: WrapperVariables.firstVisibility)]),
          Scene.box(Scene.second, .blue),
        ])
      ]
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.row, [], items)], write: write, back: back,
          measureVersion: measureVersion))

      try twins.both { try $0.press(component: Scene.toggle) }
      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide))
      try twins.expectSame("removed")
      try twins.both { try $0.press(component: Scene.restore) }

      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide, x: Scene.childSide))
      try twins.expectSame("added")
    }

    @Test(arguments: [smallerThanTheDocumentSide, largerThanTheDocumentSide])
    func aResizedPlayerBehavesAsWithAKeptWrapper(side: Int) throws {
      let items = [Scene.wrapped(Scene.overlappingChildren)]
      let twins = try WrapperTwins(WrapperDocument(items: [Scene.parentNode(items)]))

      twins.both { $0.resize(side) }

      try twins.expectSame("resized")
    }

    /// Matrix cell 1.
    @Test(arguments: Scene.measureVersions, [true, false])
    func stateLayoutBranchesThatAreBareWrappersSwitchAndReturn(
      measureVersion: Int, isInsideContent: Bool
    ) async throws {
      let branches = [
        Scene.wrapped([Scene.box(Scene.first)]),
        Scene.wrapped([Scene.box(Scene.second, .blue)], wrapperID: Scene.secondWrapper),
      ]
      let items =
        isInsideContent ? [Scene.wrapped(branches, wrapperID: Scene.innerWrapper)] : branches
      let (write, back) = Scene.switchingState
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.state, [], items)], write: write, back: back,
          measureVersion: measureVersion))

      try twins.expectSame("state 0")
      try twins.both { try $0.press(component: Scene.toggle) }
      try await twins.settle()
      #expect(twins.player.frame(of: Scene.second) != nil)
      #expect(twins.player.frame(of: Scene.first) == nil)
      try twins.expectSame("state 1")
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) != nil)
      try twins.expectSame("state 0 again")
    }

    @Test func aSecondPressDuringAFadeEndsAsWithAKeptWrapper() async throws {
      let branches = [
        Scene.wrapped([Scene.box(Scene.first)]),
        Scene.wrapped([Scene.box(Scene.second, .blue)], wrapperID: Scene.secondWrapper),
      ]
      let (write, back) = Scene.switchingState
      let items = [Scene.wrapped(branches, wrapperID: Scene.innerWrapper)]
      let twins = try WrapperTwins(
        Scene.document([Scene.parentNode(.fadingState, [], items)], write: write, back: back))

      try twins.both { try $0.press(component: Scene.toggle) }
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) != nil)
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("settled")
    }

    /// Matrix cell 2.
    @Test(arguments: Scene.measureVersions)
    func aFitBoxTakesTheAlternativeAfterAGoneCanvasThatDrawsNothing(measureVersion: Int) throws {
      let canvas = WrapperItem.node(
        .canvas(draws: false), componentID: Scene.second,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      var document = WrapperDocument(
        items: [
          Scene.parentNode(.fitBox, [], [Scene.wrapped([canvas, Scene.box(Scene.first)])])
        ],
        measureVersion: measureVersion)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let twins = try WrapperTwins(document)

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      try twins.expectSame("opened")
    }

    /// Matrix cell 3.
    @Test(arguments: Scene.measureVersions)
    func aFitBoxChildWithAWrapperThatHasAVisibilityBehavesAsBefore(measureVersion: Int) throws {
      let visibility = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let inner = Scene.wrapped(
        [Scene.box(Scene.first)], [visibility], wrapperID: Scene.innerWrapper)
      let alternative = WrapperItem.node(.box, componentID: Scene.second, [], [inner])
      let (write, back) = Scene.hiding
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.fitBox, [], [Scene.wrapped([alternative])])], write: write,
          back: back, measureVersion: measureVersion))

      try twins.expectSame("shown")
      try twins.both { try $0.press(component: Scene.toggle) }
      try twins.expectSame("gone")
      try twins.both { try $0.press(component: Scene.restore) }

      try twins.expectSame("shown again")
    }

    /// Matrix cell 4: the twin's wrappers keep their views for a second reason.
    @Test(arguments: [(Scene.wrapper, Scene.secondWrapper), (Scene.repeatedID, Scene.repeatedID)])
    func wrappersAndChildrenBesideEachOtherBehaveAsBefore(
      firstWrapperID: Int, secondWrapperID: Int
    ) throws {
      let side: Float = 24
      let items = [
        Scene.wrapped([Scene.box(Scene.first, side: side)], wrapperID: firstWrapperID),
        Scene.wrapped([Scene.box(Scene.second, .blue, side: side)], wrapperID: secondWrapperID),
        Scene.box(Scene.third, .green, side: side),
      ]

      let twins = try WrapperTwins(WrapperDocument(items: [Scene.parentNode(.row, [], items)]))

      #expect(twins.player.frame(of: Scene.second) == square(side, x: side))
      #expect(twins.player.frame(of: Scene.third) == square(side, x: 2 * side))
      try twins.expectSame("opened")
    }

    enum ContentOfClickedBox: CaseIterable {
      case bareWrapper, wrapperWithOffset, childBesideWrapper, childMovedBackOut

      var items: [WrapperItem] {
        let child = WrapperScene.box(WrapperScene.first)
        return switch self {
        case .bareWrapper: [WrapperScene.wrapped([child])]
        case .wrapperWithOffset:
          [WrapperScene.wrapped([child], [.offset(x: WrapperScene.inset, y: WrapperScene.inset)])]
        case .childBesideWrapper:
          [
            WrapperScene.wrapped([child]),
            WrapperScene.box(WrapperScene.second, .blue, side: WrapperScene.inset),
          ]
        case .childMovedBackOut:
          // Offsets the child, then clicks: it answers outside the box, over the parent's place.
          [WrapperScene.wrapped([WrapperScene.childMovedBack(by: WrapperScene.inset * 3)])]
        }
      }
    }

    /// Matrix cell 5: a grid reaches inside and outside the box.
    @Test(arguments: ContentOfClickedBox.allCases)
    func aClickThenOffsetPressesTheSamePoints(content: ContentOfClickedBox) throws {
      let modifiers: [WrapperModifier] = [
        .click(action: Scene.parent), .offset(x: Scene.inset * 3, y: Scene.inset * 3),
      ]

      let twins = try WrapperTwins(
        WrapperDocument(items: [Scene.parentNode(.box, modifiers, content.items)]))

      try twins.expectSame("opened")
      let beforeTheOffset = CGPoint(x: 5, y: 5)
      let insideBoth = CGPoint(x: 40, y: 40)
      let outsideTheBox = CGPoint(x: 115, y: 60)
      for point in [beforeTheOffset, insideBoth, outsideTheBox] {
        #expect(try twins.player.press(at: point) == twins.twin.press(at: point))
      }
    }

    /// Matrix cell 6.
    @Test(arguments: [Scene.first, Scene.second])
    func aChildWithNegativeZIsPressedAfterItsSibling(componentIDBehind: Int) throws {
      let componentIDInFront = componentIDBehind == Scene.first ? Scene.second : Scene.first
      let items = [Scene.first, Scene.second].map { componentID in
        Scene.box(
          componentID, componentID == Scene.first ? .red : .blue,
          componentID == componentIDBehind ? [.zIndex(-1)] : [])
      }
      let twins = try WrapperTwins(
        WrapperDocument(items: [Scene.parentNode([Scene.wrapped(items)])]))

      let pressed = try twins.player.press(at: Scene.childMiddle)

      #expect(pressed == [action(componentIDInFront)])
      try twins.expectSame("opened")
    }

    /// Matrix cell 7. An unshown AppKit view takes no drag, so the replay scrolls it.
    @Test(arguments: Scene.measureVersions)
    func aScrolledRowKeepsItsPositionWhenItsLastChildIsGone(measureVersion: Int) throws {
      let dragged: CGFloat = 30
      let side: Float = 50
      let gone = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, side: side), Scene.box(Scene.second, .blue, side: side),
          Scene.box(Scene.third, .green, side: side, [gone]),
        ])
      ]
      let (write, back) = Scene.hiding
      let document = Scene.document(
        [Scene.parentNode(.row, [.horizontalScroll], items)], write: write, back: back,
        measureVersion: measureVersion)
      let startX = CGFloat(WrapperDocument.side) / 2
      let insideTheRow: CGFloat = 20
      let onTheButton = CGFloat(Scene.buttonCorner + Scene.buttonSide / 2)
      // Seconds on the replay's clock: the drag, then a tap on the button.
      let dragDownAt = 0.0
      let dragMoveAt = 0.1  // lint-ok: R13 replay order
      let dragUpAt = 0.2  // lint-ok: R13 replay order
      let tapDownAt = 0.3  // lint-ok: R13 replay order
      let tapUpAt = 0.4  // lint-ok: R13 replay order
      let steps: [[String: Any]] = [
        ["kind": "touch_down", "x": startX, "y": insideTheRow, "at": dragDownAt],
        ["kind": "touch_drag", "x": startX - dragged, "y": insideTheRow, "at": dragMoveAt],
        ["kind": "touch_up", "x": startX - dragged, "y": insideTheRow, "at": dragUpAt],
        ["kind": "touch_down", "x": onTheButton, "y": onTheButton, "at": tapDownAt],
        ["kind": "touch_up", "x": onTheButton, "y": onTheButton, "at": tapUpAt],
      ]
      func render(_ data: Data) throws -> (png: Data, frames: [String], position: Double) {
        let frame = try NativeAppKitWindowController.renderFrame(
          data: data, timeSeconds: 1, executionLimits: .init(),
          values: NativeMacValueRequest(floats: [String(WrapperVariables.scrollPosition)]),
          steps: try JSONDecoder().decode(
            [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)))
        let floats = try #require(frame.values?["floats"] as? [String: Any])
        let position = try #require(floats[String(WrapperVariables.scrollPosition)] as? NSNumber)
        let components = frame.tree.filter { node in
          document.componentIDs.contains(node["id"] as? Int ?? 0)
        }
        let frames = components.map { node in
          ["id", "x", "y", "width", "height"].map { "\(node[$0] ?? "")" }.joined(separator: " ")
        }
        return (frame.png, frames, position.doubleValue)
      }

      let seen = try render(document.wireData)
      let expected = try render(document.withEveryWrapperKept.wireData)

      #expect(seen.position == Double(dragged))
      #expect(seen.position == expected.position)
      #expect(seen.frames == expected.frames)
      #expect(seen.png == expected.png)
    }

    /// Matrix cell 8.
    @Test func aFieldBeingEditedKeepsFocusAndTextWhenASiblingComesAndGoes() throws {
      let sibling = Scene.box(
        Scene.second, .blue, [.visibility(variable: WrapperVariables.firstVisibility)])
      let field = WrapperItem.node(
        .textInput, componentID: Scene.first,
        [.size(width: Scene.parentSide, height: Scene.childSide)])
      let (write, back) = Scene.hiding
      let player = try WrapperPlayer(
        Scene.document(
          [Scene.parentNode(.column, [], [Scene.wrapped([field, sibling])])], write: write,
          back: back))
      func keyView(in view: NSView) -> NSView? {
        if view.acceptsFirstResponder { return view }
        return view.subviews.lazy.compactMap { keyView(in: $0) }.first
      }
      let input = try #require(player.view.componentView(withID: Scene.first).flatMap(keyView))
      #expect(player.window.makeFirstResponder(input))
      let editor = try #require(player.window.firstResponder as? NSTextView)
      editor.insertText(WrapperTexts.typed, replacementRange: editor.selectedRange())

      try player.press(component: Scene.toggle)
      try player.press(component: Scene.restore)

      #expect(player.window.firstResponder === editor)
      #expect(editor.string == WrapperTexts.typed)
    }

    /// Matrix cell 9, without the sweep: a view that is never shown does not slide.
    @Test(arguments: Scene.measureVersions)
    func aMarqueeRowKeepsTheNaturalWidthOfItsWrappedContent(measureVersion: Int) throws {
      let half: Float = 50
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, side: half), Scene.box(Scene.second, .blue, side: half),
        ])
      ]
      let row = WrapperItem.node(
        .row, componentID: Scene.parent, [.size(width: half, height: half), .marquee(velocity: 1)],
        items)

      let player = try WrapperPlayer(WrapperDocument(items: [row], measureVersion: measureVersion))

      #expect(player.frame(of: Scene.second) == square(half, x: half))
      #expect(player.viewCount(of: Scene.wrapper) == 1)
    }

    /// Matrix cell 10.
    @Test func anElementTakenBeforeHidingPressesTheChildShownAgain() throws {
      let child = Scene.box(
        Scene.first,
        [
          .visibility(variable: WrapperVariables.firstVisibility),
          .semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true),
        ])
      let (write, back) = Scene.hiding
      let player = try WrapperPlayer(
        Scene.document(
          [Scene.parentNode([Scene.wrapped([child])])], write: write, back: back))
      let elementBeforeHiding = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)
      try player.press(component: Scene.restore)

      #expect(elementBeforeHiding.accessibilityPerformPress())
      #expect(player.events.last == action(Scene.first))
    }

    /// A StateLayout switching branch rebuilds the whole tree.
    @Test func aStateLayoutRebuildListsTheSameElement() throws {
      let child = Scene.box(
        Scene.first, [.semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true)])
      let branches = [Scene.box(Scene.second, .blue), Scene.box(Scene.third, .green)]
      let (write, back) = Scene.switchingState
      let items = [
        Scene.parentNode([Scene.wrapped([child])]),
        .node(.state, componentID: Scene.state, [], branches),
      ]
      let player = try WrapperPlayer(Scene.document(items, write: write, back: back))
      let elementBeforeRebuild = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)

      let shown = player.elements().first { $0.accessibilityLabel() == WrapperTexts.label }
      #expect(shown === elementBeforeRebuild)
    }

    /// An operation on the wrapper keeps its view, so both documents already agree.
    @Test(arguments: OnWrapper.allCases)
    fileprivate func aWrapperWithAnOperationBehavesAsBefore(onWrapper: OnWrapper) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)], [onWrapper.modifier])]

      let twins = try WrapperTwins(WrapperDocument(items: [Scene.parentNode(items)]))

      try twins.expectSame("opened")
    }
  }
#endif
