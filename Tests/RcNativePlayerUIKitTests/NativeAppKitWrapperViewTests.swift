#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = WrapperScene

  /// A content wrapper with nothing of its own, its parent's only child, has no view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitWrapperViewCountTests {
    enum Parent: CaseIterable {
      case box, row, column, flow, collapsibleRow, collapsibleColumn, state

      var kind: WrapperKind {
        switch self {
        case .box: .box
        case .row: .row
        case .column: .column
        case .flow: .flow
        case .collapsibleRow: .collapsibleRow
        case .collapsibleColumn: .collapsibleColumn
        case .state: .state
        }
      }
    }

    enum OnParent: CaseIterable {
      case padding, offset, background, clip, scroll, click, clickThenOffset, visibility
      case semanticsSet, semanticsMerge, semanticsClear

      var modifiers: [WrapperModifier] {
        let inset = WrapperScene.inset
        return switch self {
        case .padding: [.padding(inset)]
        case .offset: [.offset(x: inset, y: inset)]
        case .background: [.background(.gray)]
        case .clip: [.clipRect]
        case .scroll: [.horizontalScroll]
        case .click: [.click(action: WrapperScene.parent)]
        case .clickThenOffset:
          [.click(action: WrapperScene.parent), .offset(x: inset, y: inset)]
        case .visibility: [.visibility(variable: WrapperVariables.firstVisibility)]
        case .semanticsSet: [.semantics(mode: NativeSwiftAccessibilityMode.set)]
        case .semanticsMerge: [.semantics(mode: NativeSwiftAccessibilityMode.merge)]
        case .semanticsClear: [.semantics(mode: NativeSwiftAccessibilityMode.clearAndSet)]
        }
      }
    }

    enum Children: CaseIterable {
      case none, one, several

      var items: [WrapperItem] {
        switch self {
        case .none: []
        case .one: [WrapperScene.box(WrapperScene.first)]
        case .several: WrapperScene.overlappingChildren
        }
      }
    }

    /// `boxes` only align, so they have no view either: `NativeAppKitAligningBoxViewTests`.
    private func expectViewsOnlyForComponents(
      _ document: WrapperDocument, except boxes: [Int] = [],
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let player = try WrapperPlayer(document)

      let components = document.componentIDs.map { player.viewCount(of: $0) }
      let wrappers = document.wrapperIDs.map { player.viewCount(of: $0) }

      let expected = document.componentIDs.map { boxes.contains($0) ? 0 : 1 }
      #expect(components == expected, sourceLocation: sourceLocation)
      #expect(wrappers == wrappers.map { _ in 0 }, sourceLocation: sourceLocation)
    }

    @Test(arguments: Parent.allCases, Scene.measureVersions)
    func aLoneWrapperInAContainerHasNoView(parent: Parent, measureVersion: Int) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)])]
      let onlyAligns =
        parent == .box && measureVersion == NativeSwiftMeasureVersion.compositional

      try expectViewsOnlyForComponents(
        WrapperDocument(
          items: [Scene.parentNode(parent.kind, [], items)], measureVersion: measureVersion),
        except: onlyAligns ? [Scene.parent] : [])
    }

    @Test func aLoneWrapperUnderTheRootHasNoView() throws {
      try expectViewsOnlyForComponents(
        WrapperDocument(items: [Scene.wrapped([Scene.box(Scene.first)])]))
    }

    @Test(arguments: OnParent.allCases)
    func whatTheParentDoesGivesItsWrapperNoView(onParent: OnParent) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)])]

      try expectViewsOnlyForComponents(
        WrapperDocument(items: [Scene.parentNode(.box, onParent.modifiers, items)]),
        except: onParent == .padding ? [Scene.parent] : [])
    }

    @Test(arguments: Children.allCases)
    func aLoneWrapperHasNoViewWhateverItsChildren(children: Children) throws {
      try expectViewsOnlyForComponents(
        WrapperDocument(items: [Scene.parentNode([Scene.wrapped(children.items)])]),
        except: children == .several ? [] : [Scene.parent])
    }

    @Test(arguments: [2, Scene.deepNesting])
    func wrappersInsideWrappersHaveNoViews(depth: Int) throws {
      let items = [Scene.nested(depth: depth, [Scene.box(Scene.first)])]

      try expectViewsOnlyForComponents(
        WrapperDocument(items: [Scene.parentNode(items)]), except: [Scene.parent])
    }
  }

  /// How many views our player makes, not what AndroidX plays: it drops a wrapper's modifiers
  /// (see `WrapperItem`). `NativeAppKitWrapperViewBehaviourTests` compares what they show with it.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitKeptWrapperViewTests {
    enum OnWrapper: CaseIterable {
      case background, padding, offset, size, visibility, click, zIndex, semantics, marquee
      case draw, layoutCompute, boundSize

      var modifier: WrapperModifier {
        let inset = WrapperScene.inset
        let side = WrapperScene.parentSide
        return switch self {
        case .background: .background(.gray)
        case .padding: .padding(inset)
        case .offset: .offset(x: inset, y: inset)
        case .size: .size(width: side, height: side)
        case .visibility: .visibility(variable: WrapperVariables.firstVisibility)
        case .click: .click(action: WrapperScene.wrapper)
        case .zIndex: .zIndex(1)
        case .semantics: .semantics(mode: NativeSwiftAccessibilityMode.set)
        case .marquee: .marquee(velocity: 1)
        case .draw: .draw(side: inset)
        case .layoutCompute: .layoutCompute
        case .boundSize: .boundWidth(variable: WrapperVariables.width, height: side)
        }
      }
    }

    private func viewCounts(of wrappers: [Int], in document: WrapperDocument) throws -> [Int] {
      let player = try WrapperPlayer(document)
      return wrappers.map { player.viewCount(of: $0) }
    }

    @Test(arguments: OnWrapper.allCases)
    func aWrapperWithAnOperationKeepsItsView(onWrapper: OnWrapper) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)], [onWrapper.modifier])]

      let counts = try viewCounts(
        of: [Scene.wrapper], in: WrapperDocument(items: [Scene.parentNode(items)]))

      #expect(counts == [1])
    }

    @Test func aWrapperWhoseSizeAValueReadsKeepsItsView() throws {
      var document = WrapperDocument(
        items: [Scene.parentNode([Scene.wrapped([Scene.box(Scene.first)])])])
      document.measuredID = Scene.wrapper

      let counts = try viewCounts(of: [Scene.wrapper], in: document)

      #expect(counts == [1])
    }

    /// Before compositional layout a FitBox shows its choice whatever that child's own visibility is
    /// (`FitBoxLayout.java:331-352`), so its wrapper still needs a view there.
    @Test(
      arguments: zip(Scene.measureVersions, [1, 0])  // lint-ok: R13 a view, no view
    )
    func theWrapperOfAFitBoxHasAViewOnlyBeforeCompositionalLayout(
      measureVersion: Int, expectedViews: Int
    ) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)])]
      let document = WrapperDocument(
        items: [Scene.parentNode(.fitBox, [], items)], measureVersion: measureVersion)

      let counts = try viewCounts(of: [Scene.wrapper], in: document)

      #expect(counts == [expectedViews])
    }

    @Test func theWrapperUnderAMarqueeKeepsItsView() throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)])]
      let document = WrapperDocument(
        items: [Scene.parentNode(.box, [.marquee(velocity: 1)], items)])

      let counts = try viewCounts(of: [Scene.wrapper], in: document)

      #expect(counts == [1])
    }

    /// A text slides its own glyphs, not what it holds.
    @Test func theWrapperInATextWithAMarqueeHasNoView() throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)])]
      let document = WrapperDocument(
        items: [Scene.parentNode(.text, [.marquee(velocity: 1)], items)])

      let counts = try viewCounts(of: [Scene.wrapper], in: document)

      #expect(counts == [0])
    }

    @Test(arguments: [(Scene.wrapper, Scene.secondWrapper), (Scene.repeatedID, Scene.repeatedID)])
    func wrappersBesideEachOtherKeepTheirViews(first: Int, second: Int) throws {
      let items = [
        Scene.wrapped([Scene.box(Scene.first)], wrapperID: first),
        Scene.wrapped([Scene.box(Scene.second)], wrapperID: second),
      ]

      let player = try WrapperPlayer(WrapperDocument(items: [Scene.parentNode(.row, [], items)]))

      let views = Set([first, second]).reduce(0) { $0 + player.viewCount(of: $1) }
      #expect(views == 2)
    }

    @Test(arguments: [true, false])
    func aCanvasKeepsTheViewOfItsContent(draws: Bool) throws {
      let canvas = WrapperItem.node(
        .canvas(draws: draws), componentID: Scene.first,
        [.size(width: Scene.childSide, height: Scene.childSide)])

      let counts = try viewCounts(
        of: [Scene.first + NativeTestWire.contentIDOffset],
        in: WrapperDocument(items: [Scene.parentNode([Scene.wrapped([canvas])])]))

      #expect(counts == [1])
    }

    @Test func aWrapperBesideAChildKeepsItsView() throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)]), Scene.box(Scene.second)]

      let counts = try viewCounts(
        of: [Scene.wrapper], in: WrapperDocument(items: [Scene.parentNode(.row, [], items)]))

      #expect(counts == [1])
    }
  }

  extension NativeAppKitWrapperViewCountTests.OnParent {
    /// Where AndroidX draws the wrapper's children, on both axes.
    var childOrigin: Float {
      switch self {
      case .padding, .offset, .clickThenOffset: WrapperScene.inset
      case .background, .clip, .scroll, .click, .visibility, .semanticsSet, .semanticsMerge,
        .semanticsClear:
        0
      }
    }
  }

  extension NativeAppKitWrapperViewCountTests.Parent {
    /// Where AndroidX draws a red and a blue child, the blue one last.
    var placesOfTwoChildren: (red: CGRect?, blue: CGRect?) {
      let side = WrapperScene.childSide
      return switch self {
      case .box: (nil, square(side))
      case .row, .flow, .collapsibleRow: (square(side), square(side, x: side))
      case .column, .collapsibleColumn: (square(side), square(side, y: side))
      case .state: (square(side), nil)
      }
    }
  }
#endif
