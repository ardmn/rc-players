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

  private func action(_ id: Int) -> String {
    String(describing: RemoteComposeNativePlayerEvent.action(id: id))
  }

  private func square(_ side: Float, x: Float = 0, y: Float = 0) -> CGRect {
    CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(side), height: CGFloat(side))
  }

  /// A lone bare wrapper changes nothing a user can see or do.
  @MainActor @Suite struct NativeAppKitWrapperViewBehaviourTests {
    enum ChildShape: CaseIterable {
      case text, image, box, largerThanTheParent, movedOutOfTheParent, clickable, scrolling

      var item: WrapperItem {
        let side = WrapperScene.childSide
        let larger = WrapperScene.parentSide + side
        return switch self {
        case .text: .node(.text, id: WrapperScene.first)
        case .image:
          .node(.image, id: WrapperScene.first, [.size(width: side, height: side)])
        case .box:
          .node(
            .box, id: WrapperScene.first,
            [.size(width: side, height: side), .background(.red)])
        case .largerThanTheParent: WrapperScene.box(WrapperScene.first, side: larger)
        case .movedOutOfTheParent:
          WrapperScene.box(WrapperScene.first, [.offset(x: larger, y: 0)])
        case .clickable: WrapperScene.box(WrapperScene.first)
        case .scrolling:
          .node(
            .row, id: WrapperScene.first,
            [.size(width: side, height: side), .horizontalScroll],
            [
              .content(
                id: WrapperScene.innerWrapper, [],
                [WrapperScene.box(WrapperScene.second, side: larger)])
            ])
        }
      }
    }

    @Test(arguments: OnParent.allCases, [4, 5])
    fileprivate func theParentsOperationsBehaveAsWithAKeptWrapper(onParent: OnParent, version: Int)
      throws
    {
      let (write, back) = Scene.hiding
      let items = [Scene.wrapped(Scene.overlappingChildren)]
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.box, onParent.modifiers, items)], write: write, back: back,
          measureVersion: version))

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

    @Test(arguments: [1, 2, 5])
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
      let moved: ClickWrite = .float(variable: WrapperVariables.offsetX, value: Scene.inset)
      let notMoved: ClickWrite = .float(variable: WrapperVariables.offsetX, value: 0)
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

    @Test(arguments: [4, 5])
    func aChildRemovedAndAddedUnderABareWrapperReturnsToItsPlace(version: Int) throws {
      let (write, back) = Scene.hiding
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, [.visibility(variable: WrapperVariables.firstVisibility)]),
          Scene.box(Scene.second, .blue),
        ])
      ]
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.row, [], items)], write: write, back: back, measureVersion: version))

      try twins.both { try $0.press(component: Scene.toggle) }
      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide))
      try twins.expectSame("removed")
      try twins.both { try $0.press(component: Scene.restore) }

      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide, x: Scene.childSide))
      try twins.expectSame("added")
    }

    @Test(arguments: [60, 200])
    func aResizedPlayerBehavesAsWithAKeptWrapper(side: Int) throws {
      let items = [Scene.wrapped(Scene.overlappingChildren)]
      let twins = try WrapperTwins(WrapperDocument(items: [Scene.parentNode(items)]))

      twins.both { $0.resize(side) }

      try twins.expectSame("resized")
    }

    /// Matrix cell 1.
    @Test(arguments: [4, 5], [true, false])
    func stateLayoutBranchesThatAreBareWrappersSwitchAndReturn(
      version: Int, isInsideContent: Bool
    ) async throws {
      let branches = [
        Scene.wrapped([Scene.box(Scene.first)]),
        Scene.wrapped([Scene.box(Scene.second, .blue)], id: Scene.secondWrapper),
      ]
      let items =
        isInsideContent ? [Scene.wrapped(branches, id: Scene.innerWrapper)] : branches
      let (write, back) = Scene.switchingState
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.state, [], items)], write: write, back: back,
          measureVersion: version))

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
        Scene.wrapped([Scene.box(Scene.second, .blue)], id: Scene.secondWrapper),
      ]
      let (write, back) = Scene.switchingState
      let items = [Scene.wrapped(branches, id: Scene.innerWrapper)]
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
    @Test(arguments: [4, 5])
    func aFitBoxTakesTheAlternativeAfterAGoneCanvasThatDrawsNothing(version: Int) throws {
      let canvas = WrapperItem.node(
        .canvas(draws: false), id: Scene.second,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      var document = WrapperDocument(
        items: [
          Scene.parentNode(.fitBox, [], [Scene.wrapped([canvas, Scene.box(Scene.first)])])
        ],
        measureVersion: version)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let twins = try WrapperTwins(document)

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      try twins.expectSame("opened")
    }

    /// Matrix cell 3.
    @Test(arguments: [4, 5])
    func aFitBoxChildWithAWrapperThatHasAVisibilityBehavesAsBefore(version: Int) throws {
      let visibility = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let inner = Scene.wrapped([Scene.box(Scene.first)], [visibility], id: Scene.innerWrapper)
      let alternative = WrapperItem.node(.box, id: Scene.second, [], [inner])
      let (write, back) = Scene.hiding
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.fitBox, [], [Scene.wrapped([alternative])])], write: write,
          back: back, measureVersion: version))

      try twins.expectSame("shown")
      try twins.both { try $0.press(component: Scene.toggle) }
      try twins.expectSame("gone")
      try twins.both { try $0.press(component: Scene.restore) }

      try twins.expectSame("shown again")
    }

    /// Matrix cell 4: the twin's wrappers keep their views for a second reason.
    @Test(arguments: [(Scene.wrapper, Scene.secondWrapper), (Scene.repeatedID, Scene.repeatedID)])
    func wrappersAndChildrenBesideEachOtherBehaveAsBefore(first: Int, second: Int) throws {
      let side: Float = 24
      let items = [
        Scene.wrapped([Scene.box(Scene.first, side: side)], id: first),
        Scene.wrapped([Scene.box(Scene.second, .blue, side: side)], id: second),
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
    func aChildWithNegativeZIsPressedAfterItsSibling(behind: Int) throws {
      let front = behind == Scene.first ? Scene.second : Scene.first
      let items = [Scene.first, Scene.second].map { id in
        Scene.box(id, id == Scene.first ? .red : .blue, id == behind ? [.zIndex(-1)] : [])
      }
      let twins = try WrapperTwins(
        WrapperDocument(items: [Scene.parentNode([Scene.wrapped(items)])]))

      let pressed = try twins.player.press(at: Scene.childMiddle)

      #expect(pressed == [action(front)])
      try twins.expectSame("opened")
    }

    /// Matrix cell 7. An unshown AppKit view takes no drag, so the replay scrolls it.
    @Test(arguments: [4, 5])
    func aScrolledRowKeepsItsPositionWhenItsLastChildIsGone(version: Int) throws {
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
        measureVersion: version)
      let (startX, rowY, onTheButton): (CGFloat, CGFloat, CGFloat) = (60, 20, 110)
      let steps: [[String: Any]] = [
        ["kind": "touch_down", "x": startX, "y": rowY, "at": 0.0],
        ["kind": "touch_drag", "x": startX - dragged, "y": rowY, "at": 0.1],
        ["kind": "touch_up", "x": startX - dragged, "y": rowY, "at": 0.2],
        ["kind": "touch_down", "x": onTheButton, "y": onTheButton, "at": 0.3],
        ["kind": "touch_up", "x": onTheButton, "y": onTheButton, "at": 0.4],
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

      let seen = try render(document.data)
      let expected = try render(document.withEveryWrapperKept.data)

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
        .textInput, id: Scene.first,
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
    @Test(arguments: [4, 5])
    func aMarqueeRowKeepsTheNaturalWidthOfItsWrappedContent(version: Int) throws {
      let half: Float = 50
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, side: half), Scene.box(Scene.second, .blue, side: half),
        ])
      ]
      let row = WrapperItem.node(
        .row, id: Scene.parent, [.size(width: half, height: half), .marquee(velocity: 1)], items)

      let player = try WrapperPlayer(WrapperDocument(items: [row], measureVersion: version))

      #expect(player.frame(of: Scene.second) == square(half, x: half))
      #expect(player.viewCount(of: Scene.wrapper) == 1)
    }

    /// Matrix cell 10.
    @Test func aKeptElementAnswersForTheChildShownAgain() throws {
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
      let kept = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)
      try player.press(component: Scene.restore)

      #expect(kept.accessibilityPerformPress())
      #expect(player.events.last == action(Scene.first))
    }

    /// A StateLayout switching branch rebuilds the whole tree.
    @Test func aKeptElementAnswersAfterAStateLayoutRebuildsTheTree() throws {
      let child = Scene.box(
        Scene.first, [.semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true)])
      let branches = [Scene.box(Scene.second, .blue), Scene.box(Scene.third, .green)]
      let (write, back) = Scene.switchingState
      let items = [
        Scene.parentNode([Scene.wrapped([child])]), .node(.state, id: Scene.state, [], branches),
      ]
      let player = try WrapperPlayer(Scene.document(items, write: write, back: back))
      let kept = try #require(
        player.elements().first { $0.accessibilityLabel() == WrapperTexts.label })

      try player.press(component: Scene.toggle)

      let shown = player.elements().first { $0.accessibilityLabel() == WrapperTexts.label }
      #expect(shown === kept)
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
