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

    @Test(arguments: Scene.measureVersions, [true, false])
    func stateLayoutBranchesInBareWrappersSwitchAndReturn(
      measureVersion: Int, isOneWrapper: Bool
    ) async throws {
      let (first, second) = (Scene.box(Scene.first), Scene.box(Scene.second, .blue))
      let items =
        isOneWrapper
        ? [Scene.wrapped([first, second])]
        : [Scene.wrapped([first]), Scene.wrapped([second], wrapperID: Scene.secondWrapper)]
      let (write, back) = Scene.switchingState
      let twins = try WrapperTwins(
        Scene.document(
          [Scene.parentNode(.state, [], items)], write: write, back: back,
          measureVersion: measureVersion))

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("state 0")
      try twins.both { try $0.press(component: Scene.toggle) }
      try await twins.settle()
      #expect(twins.player.frame(of: Scene.second) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.first) == nil)
      try twins.expectSame("state 1")
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("state 0 again")
    }

    @Test func aSecondPressDuringAFadeEndsAsWithAKeptWrapper() async throws {
      let (write, back) = Scene.switchingState
      let items = [Scene.wrapped([Scene.box(Scene.first), Scene.box(Scene.second, .blue)])]
      let twins = try WrapperTwins(
        Scene.document([Scene.parentNode(.state, [], items)], write: write, back: back))

      try twins.both { try $0.press(component: Scene.toggle) }
      #expect(twins.player.isFading)
      try twins.both { try $0.press(component: Scene.restore) }
      try await twins.settle()

      #expect(twins.player.frame(of: Scene.first) == square(Scene.childSide))
      #expect(twins.player.frame(of: Scene.second) == nil)
      try twins.expectSame("settled")
    }

    /// What a FitBox shows: `first` 30 wide, `second` smaller, or neither.
    private struct FitBoxPicture: Equatable {
      static let first = FitBoxPicture(red: square(WrapperScene.childSide), blue: nil)
      static let second = FitBoxPicture(red: nil, blue: square(WrapperScene.childSide / 2))
      static let nothing = FitBoxPicture(red: nil, blue: nil)

      let red: CGRect?
      let blue: CGRect?
    }

    private func fitBoxPicture(_ player: WrapperPlayer) throws -> FitBoxPicture {
      let picture = try player.picture()
      return FitBoxPicture(red: picture.bounds(of: .red), blue: picture.bounds(of: .blue))
    }

    private func fitBoxDocument(
      first: WrapperItem, hidingWrites visibility: Int, measureVersion: Int
    ) -> WrapperDocument {
      let second = Scene.box(Scene.second, .blue, side: Scene.childSide / 2)
      return Scene.document(
        [Scene.parentNode(.fitBox, [], [Scene.wrapped([first, second])])],
        write: Scene.visibility(visibility), back: Scene.hiding.1, measureVersion: measureVersion)
    }

    /// Before compositional layout the first child that fits is shown whatever its
    /// own visibility is (`FitBoxLayout.java:331-352`); compositional layout skips a gone child and
    /// keeps the place of an invisible one (`:381-384`).
    @Test(
      arguments: Scene.measureVersions,
      [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
    func aFitBoxChoosesAsAndroidXWhenItsFirstChildIsHidden(
      measureVersion: Int, hiddenAs visibility: Int
    ) throws {
      let first = Scene.box(
        Scene.first, [.visibility(variable: WrapperVariables.firstVisibility)])
      let player = try WrapperPlayer(
        fitBoxDocument(first: first, hidingWrites: visibility, measureVersion: measureVersion))
      let isCompositional = measureVersion == NativeSwiftMeasureVersion.compositional
      let insteadOfAHidden: FitBoxPicture =
        visibility == NativeSwiftVisibility.gone ? .second : .nothing

      #expect(try fitBoxPicture(player) == .first)
      try player.press(component: Scene.toggle)
      #expect(try fitBoxPicture(player) == (isCompositional ? insteadOfAHidden : .first))
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .first)
    }

    @Test(arguments: Scene.measureVersions)
    func aFitBoxShowsTheSecondChildWhenTheFirstIsTooLarge(measureVersion: Int) throws {
      let tooLarge = Scene.box(
        Scene.first, .red, side: Scene.parentSide + Scene.childSide,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      let player = try WrapperPlayer(
        fitBoxDocument(
          first: tooLarge, hidingWrites: NativeSwiftVisibility.gone,
          measureVersion: measureVersion))

      #expect(try fitBoxPicture(player) == .second)
      try player.press(component: Scene.toggle)
      #expect(try fitBoxPicture(player) == .second)
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .second)
    }

    @Test(arguments: Scene.measureVersions)
    func aFitBoxWithAGoneCanvasThatDrawsNothingChoosesAsAndroidX(measureVersion: Int) throws {
      let canvas = WrapperItem.node(
        .canvas(draws: false), componentID: Scene.first,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      var document = fitBoxDocument(
        first: canvas, hidingWrites: NativeSwiftVisibility.gone, measureVersion: measureVersion)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let shown = try fitBoxPicture(WrapperPlayer(document))

      let isCompositional = measureVersion == NativeSwiftMeasureVersion.compositional
      #expect(try shown == fitBoxPicture(WrapperPlayer(document.withEveryWrapperKept)))
      withKnownIssue("a FitBox before compositional layout passes over a gone empty canvas") {
        #expect(shown == (isCompositional ? .second : .nothing))
      } when: {
        !isCompositional
      }
    }

    /// AndroidX drops the inner wrapper's visibility, so the child stays.
    @Test(arguments: Scene.measureVersions)
    func aFitBoxChildWithAWrapperThatHasAVisibilityStays(measureVersion: Int) throws {
      let visibility = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let inner = Scene.wrapped(
        [Scene.box(Scene.first)], [visibility], wrapperID: Scene.innerWrapper)
      let alternative = WrapperItem.node(.box, componentID: Scene.third, [], [inner])
      let player = try WrapperPlayer(
        fitBoxDocument(
          first: alternative, hidingWrites: NativeSwiftVisibility.gone,
          measureVersion: measureVersion))

      #expect(try fitBoxPicture(player) == .first)
      try player.press(component: Scene.toggle)
      let hidden = try fitBoxPicture(player)
      withKnownIssue("the player applies the operations of a wrapper") {
        #expect(hidden == .first)
      }
      try player.press(component: Scene.restore)

      #expect(try fitBoxPicture(player) == .first)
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

    /// A box moved by an offset after its click, whose child an offset moves back.
    struct MovedBox: CustomTestStringConvertible {
      enum Clip: CaseIterable { case none, beforeTheOffset, afterTheOffset }

      static let distance = WrapperScene.inset * 3
      static let all = PressKind.allCases.flatMap { kind in
        Clip.allCases.flatMap { clip in
          WrapperScene.measureVersions.map {
            MovedBox(kind: kind, clip: clip, measureVersion: $0)
          }
        }
      }

      let kind: PressKind
      let clip: Clip
      let measureVersion: Int

      var testDescription: String { "\(kind), clip \(clip), version \(measureVersion)" }

      private func click(_ componentID: Int) -> WrapperModifier {
        .click(
          action: componentID,
          write: .integer(variable: WrapperVariables.pressed(componentID), newValue: 1), kind: kind)
      }

      var document: WrapperDocument {
        let moved = WrapperModifier.offset(x: Self.distance, y: Self.distance)
        let onParent: [WrapperModifier] =
          switch clip {
          case .none: [click(WrapperScene.parent), moved]
          case .beforeTheOffset: [.clipRect, click(WrapperScene.parent), moved]
          case .afterTheOffset: [click(WrapperScene.parent), moved, .clipRect]
          }
        let child = WrapperItem.node(
          .box, componentID: WrapperScene.first,
          [
            .size(width: WrapperScene.childSide, height: WrapperScene.childSide),
            .offset(x: -Self.distance, y: -Self.distance), click(WrapperScene.first),
          ])
        var document = WrapperDocument(
          items: [WrapperScene.parentNode(.box, onParent, [WrapperScene.wrapped([child])])],
          measureVersion: measureVersion)
        for componentID in [WrapperScene.parent, WrapperScene.first] {
          document.integers[WrapperVariables.pressed(componentID)] = 0
        }
        return document
      }
    }

    /// A point and the component AndroidX gives its press to: it asks the children in their own
    /// places first, then the parent where its click is, and no clip (`Component.java:1610-1669`).
    enum PressedPoint: CaseIterable {
      case inTheChildOnly, inBoth, inTheParentOnly, whereOnlyTheOffsetMovedTheParent, outsideBoth

      var place: CGPoint {
        switch self {
        case .inTheChildOnly: CGPoint(x: 5, y: 5)
        case .inBoth: CGPoint(x: 27, y: 27)
        case .inTheParentOnly: CGPoint(x: 60, y: 60)
        case .whereOnlyTheOffsetMovedTheParent: CGPoint(x: 90, y: 90)
        case .outsideBoth: CGPoint(x: 110, y: 110)
        }
      }

      var receivers: [Int] {
        switch self {
        case .inTheChildOnly, .inBoth: [WrapperScene.first]
        case .inTheParentOnly: [WrapperScene.parent]
        case .whereOnlyTheOffsetMovedTheParent, .outsideBoth: []
        }
      }

      /// Who main gives the press to: it enters a bare wrapper only inside the box's bounds.
      var receiversOnMain: [Int] {
        self == .inTheChildOnly ? [WrapperScene.parent] : receivers
      }
    }

    @Test(arguments: MovedBox.all)
    func aPressReachesTheComponentAndroidXGivesItTo(box: MovedBox) throws {
      let player = try WrapperPlayer(box.document)

      for point in PressedPoint.allCases {
        let pressed = try player.press(at: point.place, box.kind)

        withKnownIssue("a press stops at a bare wrapper's old bounds") {
          #expect(pressed == point.receivers.map(action), "\(point)")
        } when: {
          point.receiversOnMain != point.receivers
        }
        #expect(pressed == point.receiversOnMain.map(action), "\(point)")
      }
    }

    @Test(arguments: MovedBox.all)
    func aReplayedPressReachesTheComponentAndroidXGivesItTo(box: MovedBox) throws {
      for point in PressedPoint.allCases {
        let replay = try WrapperReplay.pressing(box.kind, at: point.place, in: box.document)

        let pressed = [Scene.first, Scene.parent].filter(replay.hasPressed)
        withKnownIssue("a press stops at a bare wrapper's old bounds") {
          #expect(pressed == point.receivers, "\(point)")
        } when: {
          point.receiversOnMain != point.receivers
        }
        #expect(pressed == point.receiversOnMain, "\(point)")
      }
    }

    enum ContentOfClickedBox: CaseIterable {
      case bareWrapper, wrapperWithOffset, childBesideWrapper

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
        }
      }

      /// The topmost child at its own top left corner.
      var topmostChild: Int {
        self == .childBesideWrapper ? WrapperScene.second : WrapperScene.first
      }
    }

    /// An offset moves the children's presses with their picture only in compositional layout
    /// (`LayoutComponent.java:677-697`).
    @Test(arguments: ContentOfClickedBox.allCases, Scene.measureVersions)
    func theChildrenOfAMovedBoxArePressedWhereAndroidXPressesThem(
      content: ContentOfClickedBox, measureVersion: Int
    ) throws {
      let modifiers: [WrapperModifier] = [
        .click(action: Scene.parent), .offset(x: MovedBox.distance, y: MovedBox.distance),
      ]
      let twins = try WrapperTwins(
        WrapperDocument(
          items: [Scene.parentNode(.box, modifiers, content.items)],
          measureVersion: measureVersion))
      let isCompositional = measureVersion == NativeSwiftMeasureVersion.compositional
      let atTheOldPlace = CGPoint(x: 5, y: 5)
      let inTheMovedChild = CGPoint(x: 40, y: 40)
      let outsideTheBox = CGPoint(x: 115, y: 60)

      let pressed = try [atTheOldPlace, inTheMovedChild, outsideTheBox].map {
        try twins.player.press(at: $0)
      }

      withKnownIssue("the player moves the children's presses in version 4 too") {
        #expect(
          pressed
            == (isCompositional
              ? [[action(Scene.parent)], [action(Scene.first)], []]
              : [[action(content.topmostChild)], [action(Scene.parent)], []]))
      } when: {
        !isCompositional
      }
      try twins.expectSame("opened")
    }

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

    /// An unshown AppKit view takes no drag, so the replay scrolls it. The variable
    /// keeps the dragged distance; the picture stops at the end of what is left
    /// (`ScrollModifierOperation.java`, `paint`).
    @Test(
      arguments: Scene.measureVersions,
      [ScrolledRow(side: 60, shownOffset: 30), ScrolledRow(side: 50, shownOffset: 20)])
    func aScrolledRowKeepsItsPositionWhenItsLastChildIsGone(
      measureVersion: Int, row: ScrolledRow
    ) throws {
      let hidden = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let items = [
        Scene.wrapped([
          Scene.box(Scene.first, side: row.side), Scene.box(Scene.second, .blue, side: row.side),
          Scene.box(Scene.third, .green, side: row.side, [hidden]),
        ])
      ]
      let (write, back) = Scene.hiding
      let document = Scene.document(
        [Scene.parentNode(.row, [.horizontalScroll], items)], write: write, back: back,
        measureVersion: measureVersion)
      let hidesTheThird = WrapperReplay.pressStep(
        at: Scene.toggleMiddle, seconds: ScrolledRow.pressedAt)
      let captured = 1.0

      let scrolled = try WrapperReplay(document, steps: ScrolledRow.drag, timeSeconds: captured)
      let shortened = try WrapperReplay(
        document, steps: ScrolledRow.drag + [hidesTheThird], timeSeconds: captured)
      let kept = try WrapperReplay(
        document.withEveryWrapperKept, steps: ScrolledRow.drag + [hidesTheThird],
        timeSeconds: captured)

      #expect(scrolled.integer(WrapperVariables.firstVisibility) == NativeSwiftVisibility.visible)
      #expect(scrolled.scrollPosition == ScrolledRow.dragged)
      withKnownIssue("a replayed picture does not follow the scroll position, wrapped or not") {
        #expect(
          scrolled.picture.bounds(of: .red)?.width
            == CGFloat(row.side) - CGFloat(ScrolledRow.dragged))
      }
      withKnownIssue("a replayed picture does not follow the scroll position, wrapped or not") {
        #expect(
          shortened.picture.bounds(of: .red)?.width == CGFloat(row.side - row.shownOffset))
      }
      #expect(shortened.integer(WrapperVariables.firstVisibility) == NativeSwiftVisibility.gone)
      #expect(shortened.scrollPosition == ScrolledRow.dragged)
      #expect(kept.scrollPosition == shortened.scrollPosition)
      #expect(kept.picture.bounds(of: .red) == shortened.picture.bounds(of: .red))
    }

    /// A row of three children `side` wide, dragged and then without its last child.
    struct ScrolledRow {
      static let dragged = 30.0
      static let pressedAt = 0.3  // lint-ok: R13 seconds, after the drag
      static var drag: [[String: Any]] {
        let (startX, y) = (60.0, 20.0)
        let (movedAt, liftedAt) = (0.1, 0.2)  // lint-ok: R13 seconds, in order
        return [
          ["kind": "touch_down", "x": startX, "y": y, "at": 0],
          ["kind": "touch_drag", "x": startX - dragged, "y": y, "at": movedAt],
          ["kind": "touch_up", "x": startX - dragged, "y": y, "at": liftedAt],
        ]
      }

      let side: Float
      /// How far two children of this side can still be scrolled, up to the dragged distance.
      let shownOffset: Float
    }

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

    /// A 50 wide marquee row and the part of its first child still in it after 0.5 and 1 second.
    struct MarqueeRow: CustomTestStringConvertible {
      static let side: Float = 50
      /// Slides the 50 that overflow there and back in 2 seconds, on a cosine
      /// (`MarqueeModifierOperation.java:177-188`).
      static let velocity: Float = 25
      static let halfway = 0.5
      static let farthest = 1.0

      static let all = [
        MarqueeRow(
          items: 2, measureVersion: NativeSwiftMeasureVersion.enforceConstraints,
          widthHalfway: side / 2, widthFarthest: 0),
        // An exact width is the whole content width there (`RowLayout.java:291-296`).
        MarqueeRow(
          items: 2, measureVersion: NativeSwiftMeasureVersion.compositional, widthHalfway: side,
          widthFarthest: side),
        MarqueeRow(
          items: 1, measureVersion: NativeSwiftMeasureVersion.enforceConstraints,
          widthHalfway: side, widthFarthest: side),
        MarqueeRow(
          items: 1, measureVersion: NativeSwiftMeasureVersion.compositional, widthHalfway: side,
          widthFarthest: side),
      ]

      let items: Int
      let measureVersion: Int
      let widthHalfway: Float
      let widthFarthest: Float

      var testDescription: String { "\(items) items, version \(measureVersion)" }

      var document: WrapperDocument {
        let children = [
          WrapperScene.box(WrapperScene.first, side: Self.side),
          WrapperScene.box(WrapperScene.second, .blue, side: Self.side),
        ]
        let row = WrapperItem.node(
          .row, componentID: WrapperScene.parent,
          [.size(width: Self.side, height: Self.side), .marquee(velocity: Self.velocity)],
          [WrapperScene.wrapped(Array(children.prefix(items)))])
        return WrapperDocument(items: [row], measureVersion: measureVersion)
      }
    }

    /// Only a row whose content is wider than it slides.
    @Test(arguments: MarqueeRow.all)
    func aMarqueeRowSlidesItsWrappedContentAsAndroidX(row: MarqueeRow) throws {
      let firstPaint = 1.0
      func widthOfTheFirstChild(after seconds: TimeInterval) throws -> CGFloat {
        let frame = try WrapperReplay(
          row.document, timeSeconds: firstPaint + seconds, firstPaintTime: firstPaint)
        return frame.picture.bounds(of: .red)?.width ?? 0
      }

      let halfway = try widthOfTheFirstChild(after: MarqueeRow.halfway)
      let farthest = try widthOfTheFirstChild(after: MarqueeRow.farthest)

      withKnownIssue("a marquee container measures its wrapper, not what the wrapper holds") {
        #expect(halfway == CGFloat(row.widthHalfway))
        #expect(farthest == CGFloat(row.widthFarthest))
      } when: {
        row.widthFarthest < MarqueeRow.side
      }
    }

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
