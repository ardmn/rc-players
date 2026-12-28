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

  func action(_ actionID: Int) -> String {
    String(describing: RemoteComposeNativePlayerEvent.action(id: actionID))
  }

  func square(_ side: Float, x: Float = 0, y: Float = 0) -> CGRect {
    CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(side), height: CGFloat(side))
  }

  extension NativeAppKitWrapperViewCountTests.OnParent {
    /// Where AndroidX draws the wrapper's children, on both axes.
    fileprivate var childOrigin: Float {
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
    fileprivate var placesOfTwoChildren: (red: CGRect?, blue: CGRect?) {
      let side = WrapperScene.childSide
      return switch self {
      case .box: (nil, square(side))
      case .row, .flow, .collapsibleRow: (square(side), square(side, x: side))
      case .column, .collapsibleColumn: (square(side), square(side, y: side))
      case .state: (square(side), nil)
      }
    }
  }

  private let smallerThanTheDocumentSide = 60
  private let largerThanTheDocumentSide = 200

  /// A lone bare wrapper changes nothing a user can see or do.
  ///
  /// Every expected place and press is what AndroidX 81a15b38f0c7's own core gives for the document.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitWrapperViewBehaviourTests {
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

      /// Where AndroidX draws the child's red: a parent bounds a larger child, and a background
      /// before an offset stays in place.
      var redPlace: CGRect? {
        switch self {
        case .text, .image: nil
        case .box, .movedOutOfTheParent, .clickable, .scrolling: square(WrapperScene.childSide)
        case .largerThanTheParent: square(WrapperScene.parentSide)
        }
      }
    }

    /// The wrapper's two overlapping children, with their top left corner at `origin` on both axes.
    private func expectOverlappingChildren(
      at origin: Float?, in player: WrapperPlayer, _ moment: Comment,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let picture = try player.picture()
      let (red, blue) = (picture.bounds(of: .red), picture.bounds(of: .blue))
      #expect(
        red == origin.map { square(Scene.childSide, x: $0, y: $0) }, moment,
        sourceLocation: sourceLocation)
      #expect(
        blue == origin.map { square(Scene.childSide / 2, x: $0, y: $0) }, moment,
        sourceLocation: sourceLocation)
    }

    @Test(arguments: OnParent.allCases, Scene.measureVersions)
    fileprivate func theParentsOperationsBehaveAsWithAKeptWrapper(
      onParent: OnParent, measureVersion: Int
    ) throws {
      let (write, back) = Scene.hiding
      let items = [Scene.wrapped(Scene.overlappingChildren)]
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.box, onParent.modifiers, items)], write: write, back: back,
          measureVersion: measureVersion))
      let origin = onParent.childOrigin
      let originOnceHidden = onParent == .visibility ? nil : origin

      try expectOverlappingChildren(at: origin, in: twins.player, "opened")
      try twins.expectSame("opened")
      try twins.both { try $0.press(component: Scene.toggle) }
      try expectOverlappingChildren(at: originOnceHidden, in: twins.player, "first update")
      try twins.expectSame("first update")
      try twins.both { try $0.press(component: Scene.restore) }

      try expectOverlappingChildren(at: origin, in: twins.player, "second update")
      try twins.expectSame("second update")
    }

    @Test(arguments: ChildShape.allCases)
    fileprivate func everyKindOfChildBehavesAsUnderAKeptWrapper(child: ChildShape) throws {
      let document = WrapperDocument(items: [Scene.parentNode([Scene.wrapped([child.item])])])

      let twins = try WrapperTwins(document)

      let picture = try twins.player.picture()
      withKnownIssue("the player moves a background written before the offset") {
        #expect(picture.bounds(of: .red) == child.redPlace)
      } when: {
        child == .movedOutOfTheParent
      }
      try twins.expectSame("opened")
    }

    @Test(arguments: CountParent.allCases, Scene.measureVersions)
    fileprivate func everyContainerPlacesItsChildrenWhereAKeptWrapperDoes(
      parent: CountParent, measureVersion: Int
    ) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first), Scene.box(Scene.second, .blue)])]

      let twins = try WrapperTwins(
        WrapperDocument(
          items: [Scene.parentNode(parent.kind, [], items)], measureVersion: measureVersion))

      let places = parent.placesOfTwoChildren
      let picture = try twins.player.picture()
      #expect(picture.bounds(of: .red) == places.red)
      #expect(picture.bounds(of: .blue) == places.blue)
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
      // AndroidX gives an inner wrapper no size, so no press gets through it (`Component.java:1562`).
      let expected = depth == 1 ? [action(Scene.first)] : []
      let pressed = try player.press(at: CGPoint(x: middle, y: middle))
      withKnownIssue("the player lets a press through nested wrappers") {
        #expect(pressed == expected)
      } when: {
        depth > 1
      }
    }

    /// The wrapper's own operation changes its value; no view is replaced. AndroidX drops the
    /// operation, so the child stays where it is.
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

      withKnownIssue("the player applies the operations of a wrapper") {
        #expect(updated == square(Scene.childSide))
      }
      // Today the wrapper's offset moves the child, and its visibility hides it.
      let playersPlace = isOffset ? square(Scene.childSide, x: Scene.inset) : nil
      #expect(updated == playersPlace)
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

      try expectOverlappingChildren(at: 0, in: twins.player, "resized")
      try twins.expectSame("resized")
    }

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

    /// AndroidX drops a wrapper's modifiers, so the child looks and answers as under a bare one.
    /// Only a drawing stays: it becomes the parent's and replaces its content
    /// (`CoreDocument.java:1538-1539`).
    @Test(arguments: OnWrapper.allCases)
    fileprivate func anOperationOnAWrapperDoesWhatAndroidXDoes(onWrapper: OnWrapper) throws {
      let items = [Scene.wrapped([Scene.box(Scene.first)], [onWrapper.modifier])]
      let besideTheChild = CGPoint(x: 60, y: 60)

      let player = try WrapperPlayer(WrapperDocument(items: [Scene.parentNode(items)]))

      let picture = try player.picture()
      let isDrawing = onWrapper == .draw
      withKnownIssue("the player applies the operations of a wrapper") {
        #expect(picture.bounds(of: .red) == (isDrawing ? nil : square(Scene.childSide)))
      } when: {
        [.padding, .offset, .draw].contains(onWrapper)
      }
      withKnownIssue("the player drops the drawing of a wrapper") {
        #expect(picture.bounds(of: .gray) == (isDrawing ? square(Scene.inset) : nil))
      } when: {
        isDrawing
      }
      #expect(try player.press(at: Scene.childMiddle) == [action(Scene.first)])
      #expect(try player.press(at: besideTheChild) == [])
    }
  }
#endif
