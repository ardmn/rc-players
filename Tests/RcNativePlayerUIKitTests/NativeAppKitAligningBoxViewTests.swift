#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// A box that only sizes, pads and aligns has no view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxViewTests {
    enum Sizing: CaseIterable {
      case none, fixed, fill, weight, bound, limits, padding, paddingAroundASize

      var modifiers: [WrapperModifier] {
        let size = BoxScene.size(BoxScene.boxSize)
        let insets = WrapperModifier.operation(.insets(BoxScene.insets))
        return switch self {
        case .none: []
        case .fixed: [size]
        case .fill: [.operation(.fillWidth), .operation(.fillHeight)]
        case .weight: [.operation(.weightWidth), .operation(.weightHeight)]
        case .bound: [.boundWidth(variable: WrapperVariables.width, height: BoxScene.siblingWidth)]
        case .limits: [.operation(.limits(minimum: 1, maximum: BoxScene.containerSide))]
        case .padding: [insets]
        case .paddingAroundASize: [insets, size]
        }
      }
    }

    enum Container: CaseIterable {
      case box, row, column

      var kind: WrapperKind {
        switch self {
        case .box: .box
        case .row: .row
        case .column: .column
        }
      }
    }

    enum Children: CaseIterable {
      case none, one, several, text, image, scroll

      var items: [WrapperItem] {
        let child = BoxScene.painted()
        return switch self {
        case .none: []
        case .one: [child]
        case .several: [child, BoxScene.painted(BoxScene.sibling, .blue)]
        case .text: [.node(.text, componentID: BoxScene.child)]
        case .image:
          [.node(.image, componentID: BoxScene.child, [BoxScene.size(BoxScene.childSize)])]
        case .scroll:
          [
            .node(
              .row, componentID: BoxScene.sibling,
              [BoxScene.size(BoxScene.childSize), .horizontalScroll], [child])
          ]
        }
      }
    }

    private func viewCount(
      in items: [WrapperItem],
      measureVersion: Int = NativeSwiftMeasureVersion.compositional
    ) throws -> Int {
      let document = WrapperDocument(items: items, measureVersion: measureVersion)
      return try WrapperPlayer(document).viewCount(of: Scene.box)
    }

    /// An older document may place a box farther than AppKit's frames reach.
    @Test(arguments: Sizing.allCases, WrapperScene.measureVersions)
    func aBoxThatOnlySizesHasAViewOnlyInAnOlderDocument(
      sizing: Sizing, measureVersion: Int
    ) throws {
      let box = Scene.aligning(Scene.box, .center, sizing.modifiers, [Scene.painted()])

      let count = try viewCount(
        in: [Scene.inContainer(.row, [], [box])], measureVersion: measureVersion)

      #expect(count == (measureVersion == NativeSwiftMeasureVersion.compositional ? 0 : 1))
    }

    @Test(arguments: BoxAlignment.all)
    func aBoxOfAnyAlignmentHasNoView(alignment: BoxAlignment) throws {
      let box = Scene.aligning(alignment, around: [Scene.painted()])

      #expect(try viewCount(in: [Scene.inContainer([box])]) == 0)
    }

    @Test(arguments: Container.allCases)
    func aBoxInABoxARowOrAColumnHasNoView(container: Container) throws {
      let box = Scene.aligning(around: [Scene.painted()])

      #expect(try viewCount(in: [Scene.inContainer(container.kind, [], [box])]) == 0)
    }

    @Test func aBoxUnderTheRootHasNoView() throws {
      #expect(try viewCount(in: [Scene.aligning(around: [Scene.painted()])]) == 0)
    }

    @Test(arguments: Children.allCases)
    func aBoxWithAtMostOneChildHasNoViewWhateverItIs(children: Children) throws {
      let expected = children == .several ? 1 : 0

      #expect(
        try viewCount(in: [Scene.inContainer([Scene.aligning(around: children.items)])])
          == expected)
    }

    /// Moving its one view is cheaper than moving each child, also through bare wrappers.
    @Test(arguments: [0, 1, 2])
    func aBoxAroundSeveralChildrenKeepsItsView(wrappers: Int) throws {
      let children = Children.several.items
      let items =
        wrappers == 0 ? children : [WrapperScene.nested(depth: wrappers, children)]

      #expect(try viewCount(in: [Scene.inContainer([Scene.aligning(around: items)])]) == 1)
    }

    /// One child has no sibling for its z index to be compared with.
    @Test func aBoxAroundOneChildWithAZIndexHasNoView() throws {
      let raised = Scene.painted(Scene.child, .red, size: Scene.childSize, [.zIndex(1)])
      let box = Scene.aligning(around: [raised])

      #expect(try viewCount(in: [Scene.inContainer([box])]) == 0)
      try BoxTwins(WrapperDocument(items: [Scene.inContainer([box])])).expectSame("opened")
    }

    @Test func aBoxAroundOneChildInABareWrapperHasNoView() throws {
      let items = [WrapperScene.wrapped([Scene.painted()])]

      #expect(try viewCount(in: [Scene.inContainer([Scene.aligning(around: items)])]) == 0)
    }

    /// The bare wrapper around both is the container's only child, so it has no view either.
    @Test func aBoxBesideAnotherChildInABareWrapperHasNoView() throws {
      let box = Scene.aligning(around: [Scene.painted()])
      let wrapper = WrapperScene.wrapped([box, Scene.painted(Scene.sibling, .blue)])

      #expect(try viewCount(in: [Scene.inContainer([wrapper])]) == 0)
    }

    /// A box that starts to draw gets a new view from the update, with the box it holds.
    @Test func aBoxInsideAReplacedBoxHasNoView() throws {
      let notYet: Float = 1_000_000
      let inner = Scene.aligning(
        Scene.secondBox, .center, [Scene.size(Scene.childSize)], [Scene.painted()])
      let outer = Scene.aligning(
        Scene.box, .center,
        [
          Scene.size(Scene.boxSize),
          .drawFrom(variable: WrapperVariables.drawStart, side: WrapperScene.inset),
        ], [inner])
      var document = WrapperScene.document(
        [Scene.inContainer([outer])],
        write: .float(variable: WrapperVariables.drawStart, newValue: 0),
        back: WrapperScene.hiding.1)
      document.floats[WrapperVariables.drawStart] = notYet
      let player = try WrapperPlayer(document)
      let first = try #require(player.views(of: [Scene.box])[Scene.box])

      try player.press(component: WrapperScene.toggle)

      let second = try #require(player.views(of: [Scene.box])[Scene.box])
      #expect(second !== first)
      #expect(player.viewCount(of: Scene.box) == 1)
      #expect(player.viewCount(of: Scene.secondBox) == 0)
    }

    /// The boxes around the first control are marked once; a later one must mark its own.
    @Test func eachBoxAroundAHostsControlKeepsItsView() throws {
      let holders = [Scene.box, Scene.secondBox].map { componentID in
        Scene.aligning(
          componentID, .center, [Scene.size(Scene.childSize)],
          [Scene.input(componentID + 1)])
      }
      let plain = Scene.aligning(Scene.sibling, .center, [], [])
      let document = WrapperDocument(
        items: [Scene.inContainer(.row, [], holders + [plain])])
      let player = try WrapperPlayer(document)

      let counts = [Scene.box, Scene.secondBox, Scene.sibling].map { player.viewCount(of: $0) }

      #expect(counts == [1, 1, 0])
    }

    @Test(arguments: BoxPlaces.depths)
    func boxesInsideBoxesHaveNoViews(depth: Int) throws {
      let boxes = Scene.nested(depth: depth, .center, [.padding(1)], [Scene.painted()])
      let player = try WrapperPlayer(WrapperDocument(items: [Scene.inContainer([boxes])]))

      let counts = (0..<depth).map { player.viewCount(of: Scene.firstNestedBox + $0) }

      #expect(counts == counts.map { _ in 0 })
    }

    /// A place that a document reads is worked out from the frames of views alone.
    @Test(arguments: BoxPlaces.depths, [false, true])
    func everyBoxAroundAReadComponentKeepsItsView(
      depth: Int, isReadInAdvance: Bool
    ) throws {
      let boxes = Scene.nested(depth: depth, .center, [.padding(1)], [Scene.painted()])
      let beside = Scene.aligning(Scene.box, .center, [], [Scene.painted(Scene.sibling, .blue)])
      var document = WrapperDocument(items: [Scene.inContainer(.row, [], [boxes, beside])])
      document.measuredID = Scene.child
      document.isMeasuredInAdvance = isReadInAdvance
      let player = try WrapperPlayer(document)

      let counts = (0..<depth).map { player.viewCount(of: Scene.firstNestedBox + $0) }

      #expect(counts == counts.map { _ in 1 })
      #expect(player.viewCount(of: Scene.box) == 0)
    }

    @Test func aBoxAroundAScrollWhoseLengthIsReadKeepsItsView() throws {
      let scroll = WrapperItem.node(
        .row, componentID: Scene.sibling, [.horizontalScroll], [Scene.painted()])
      let reader = WrapperItem.node(
        .box, componentID: Scene.secondBox,
        [.boundWidth(variable: WrapperVariables.scrollNotchMaximum, height: 1)])
      let document = WrapperDocument(
        items: [Scene.inContainer(.row, [], [Scene.aligning(around: [scroll]), reader])])

      let player = try WrapperPlayer(document)

      #expect(player.viewCount(of: Scene.box) == 1)
    }

    @Test func aBoxAroundAHiddenComponentThatHoldsAReadOneKeepsItsView() throws {
      let gone = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let hidden = WrapperItem.node(
        .row, componentID: Scene.sibling, [gone], [Scene.painted()])
      var document = WrapperDocument(
        items: [Scene.inContainer([Scene.aligning(around: [hidden])])])
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone
      document.measuredID = Scene.child

      let player = try WrapperPlayer(document)

      #expect(player.viewCount(of: Scene.box) == 1)
    }
  }
#endif
