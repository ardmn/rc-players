#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = WrapperScene

  /// Who gets a press.
  extension NativeAppKitWrapperViewBehaviourTests {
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

    /// A clickable row moved right of its click, its marquee sliding the wrapper left of the row.
    private var rowWithASlidWrapper: WrapperDocument {
      let (velocity, spacing, shift) = (Float(10), Float(20), Float(10))  // lint-ok: R13 see below
      // Started a second before the first paint, the marquee opens at `spacing` to the left
      // (`MarqueeModifierOperation.java`, `paint`).
      let marquee = WrapperModifier.marquee(
        velocity: velocity, spacing: spacing, initialDelayMillis: -1_000)
      func click(_ componentID: Int) -> WrapperModifier {
        .click(
          action: componentID,
          write: .integer(variable: WrapperVariables.pressed(componentID), newValue: 1))
      }
      let child = WrapperItem.node(
        .box, componentID: Scene.first,
        [.size(width: Scene.parentSide, height: Scene.parentSide), click(Scene.first)])
      let row = Scene.parentNode(
        .row, [click(Scene.parent), .offset(x: shift, y: 0), marquee], [Scene.wrapped([child])])
      var document = WrapperDocument(
        items: [row], measureVersion: NativeSwiftMeasureVersion.enforceConstraints)
      for componentID in [Scene.parent, Scene.first] {
        document.integers[WrapperVariables.pressed(componentID)] = 0
      }
      return document
    }

    /// Left of the row's view, but on the click it left behind and in the slid wrapper; AndroidX
    /// adds the marquee's scroll on the way to a child (`LayoutComponent.java:696-699`).
    @Test func aPressOutsideARowReachesTheChildItsMarqueeSlidThere() throws {
      let besideTheRow = CGPoint(x: 5, y: 10)
      let player = try WrapperPlayer(rowWithASlidWrapper)

      let pressed = try player.press(at: besideTheRow)
      let replay = try WrapperReplay.pressing(.tap, at: besideTheRow, in: rowWithASlidWrapper)

      #expect(pressed == [action(Scene.first)])
      #expect([Scene.first, Scene.parent].filter(replay.hasPressed) == [Scene.first])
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
      #expect(pressed == [[action(Scene.parent)], [action(Scene.first)], []])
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
  }
#endif
