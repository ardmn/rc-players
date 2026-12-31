#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// A box that does more than size and align keeps its view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitKeptBoxViewTests {
    enum Operation: CaseIterable {
      case background, border, clipRect, roundedClip, offset, zIndex, graphicsLayer, visibility
      case click, longPress, doubleTap, touchDown, touchUp, touchCancel
      case scroll, marquee, draw, semanticsSet, semanticsMerge, semanticsClear
      case layoutCompute, animationSpec, collapsiblePriority

      var modifier: WrapperModifier {
        let inset = WrapperScene.inset
        return switch self {
        case .background: .background(.blue)
        case .border: .operation(.border)
        case .clipRect: .clipRect
        case .roundedClip: .operation(.roundedClip)
        case .offset: .offset(x: inset, y: inset)
        case .zIndex: .zIndex(1)
        case .graphicsLayer: .operation(.opaqueLayer)
        case .visibility: .visibility(variable: WrapperVariables.firstVisibility)
        case .click: .click(action: BoxScene.box)
        case .longPress: .click(action: BoxScene.box, kind: .longPress)
        case .doubleTap: .click(action: BoxScene.box, kind: .doubleTap)
        case .touchDown: .operation(.touchDown)
        case .touchUp: .operation(.touchUp)
        case .touchCancel: .operation(.touchCancel)
        case .scroll: .horizontalScroll
        case .marquee: .marquee(velocity: 1)
        case .draw: .draw(side: inset)
        case .semanticsSet: .semantics(mode: NativeSwiftAccessibilityMode.set)
        case .semanticsMerge: .semantics(mode: NativeSwiftAccessibilityMode.merge)
        case .semanticsClear: .semantics(mode: NativeSwiftAccessibilityMode.clearAndSet)
        case .layoutCompute: .layoutCompute
        case .animationSpec: .operation(.animationSpec)
        case .collapsiblePriority: .operation(.collapsiblePriority)
        }
      }
    }

    /// The containers that choose or move what they show.
    enum Container: CaseIterable {
      case fitBox, flow, collapsibleRow, collapsibleColumn, state

      var kind: WrapperKind {
        switch self {
        case .fitBox: .fitBox
        case .flow: .flow
        case .collapsibleRow: .collapsibleRow
        case .collapsibleColumn: .collapsibleColumn
        case .state: .state
        }
      }
    }

    private func boxViews(in document: WrapperDocument) throws -> Int {
      try WrapperPlayer(document).viewCount(of: Scene.box)
    }

    @Test(arguments: Operation.allCases)
    func aBoxWithAnyOtherOperationKeepsItsView(operation: Operation) throws {
      let box = Scene.aligning(
        Scene.box, .center, [Scene.size(Scene.boxSize), operation.modifier], [Scene.painted()])

      #expect(try boxViews(in: WrapperDocument(items: [Scene.inContainer([box])])) == 1)
    }

    @Test(arguments: [
      NativeSwiftComponentValueType.width, NativeSwiftComponentValueType.height,
      NativeSwiftComponentValueType.localX, NativeSwiftComponentValueType.localY,
    ])
    func aBoxAValueMeasuresKeepsItsView(measuredValueType: Int) throws {
      var document = WrapperDocument(
        items: [Scene.inContainer([Scene.aligning(around: [Scene.painted()])])])
      document.measuredID = Scene.box
      document.measuredValueType = measuredValueType

      #expect(try boxViews(in: document) == 1)
    }

    /// Two children, so the view stays whatever their z indices.
    @Test func aBoxAroundARaisedChildAndASiblingKeepsItsView() throws {
      let raised = Scene.painted(Scene.child, .red, size: Scene.childSize, [.zIndex(1)])
      let box = Scene.aligning(around: [raised, Scene.painted(Scene.sibling, .blue)])

      #expect(try boxViews(in: WrapperDocument(items: [Scene.inContainer([box])])) == 1)
    }

    @Test(arguments: Container.allCases)
    func aBoxInAContainerThatHidesItsChildrenKeepsItsView(container: Container) throws {
      let box = Scene.aligning(around: [Scene.painted()])

      #expect(
        try boxViews(in: WrapperDocument(items: [Scene.inContainer(container.kind, [], [box])]))
          == 1)
    }

    @Test func aBoxInAContainerWithAMarqueeKeepsItsView() throws {
      let box = Scene.aligning(around: [Scene.painted()])
      let container = Scene.inContainer(.row, [.marquee(velocity: 1)], [box])

      #expect(try boxViews(in: WrapperDocument(items: [container])) == 1)
    }

    /// Without the views that group the inputs, AppKit would visit them by their places.
    @Test(arguments: BoxPlaces.depths)
    func aBoxWithATextInputAnywhereBelowItKeepsItsView(depth: Int) throws {
      let inner = Scene.nested(depth: depth, .center, [.padding(1)], [Scene.input(Scene.child)])
      let box = Scene.aligning(
        Scene.box, .center, [], [.node(.column, componentID: Scene.sibling, [], [inner])])
      let player = try WrapperPlayer(WrapperDocument(items: [Scene.inContainer([box])]))

      let boxes = [Scene.box] + (0..<depth).map { Scene.firstNestedBox + $0 }
      let counts = boxes.map { player.viewCount(of: $0) }

      #expect(counts == counts.map { _ in 1 })
    }

    /// The other tests compare with this document, so its boxes have to have views.
    @Test(arguments: NativeAppKitAligningBoxViewTests.Sizing.allCases)
    func theBoxOfTheTwinKeepsItsView(sizing: NativeAppKitAligningBoxViewTests.Sizing) throws {
      let box = Scene.aligning(Scene.box, .center, sizing.modifiers, [Scene.painted()])
      let document = WrapperDocument(items: [Scene.inContainer(.row, [], [box])])

      #expect(try boxViews(in: document.withEveryBoxKept) == 1)
    }
  }
#endif
