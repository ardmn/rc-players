#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The places a host reads from the tree, for boxes without a view. The expected ones are those
  /// of the same document whose every box keeps its view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxTreeTests {
    private func tree(_ document: WrapperDocument) throws -> [Int: DrawnComponent] {
      try WrapperReplay(document, timeSeconds: 0).components
    }

    /// What the document reads of the child: its place in its parent's content, and for the root's
    /// each place and padding above too (`Component.java:452-470`, `LayoutComponent.java:700-707`).
    struct PublishedPlace: CustomTestStringConvertible {
      let type: Int
      let before: Double
      let after: Double
      var testDescription: String { "type \(type)" }

      // (64 - 4 - 8 - 30) / 2 and (50 - 6 - 10 - 20) / 2 in the content, a box at (40, 10).
      static let all = [
        PublishedPlace(type: NativeSwiftComponentValueType.localX, before: 11, after: 11),
        PublishedPlace(type: NativeSwiftComponentValueType.localY, before: 7, after: 7),
        PublishedPlace(type: NativeSwiftComponentValueType.rootX, before: 55, after: 65),
        PublishedPlace(type: NativeSwiftComponentValueType.rootY, before: 23, after: 23),
      ]
    }

    @Test(arguments: PublishedPlace.all, WrapperScene.measureVersions)
    func aChildOfABoxThatMovesPublishesItsPlace(
      place: PublishedPlace, measureVersion: Int
    ) throws {
      // 10 more than the width it starts with.
      let movedWidth: Float = 50
      let above: Float = 10
      let spacer = WrapperItem.node(
        .box, componentID: Scene.sibling, [.size(width: 1, height: above)])
      let beside = WrapperItem.node(
        .box, componentID: Scene.secondBox,
        [.boundWidth(variable: WrapperVariables.width, height: 1)])
      let box = Scene.aligning(
        Scene.box, .center, [Scene.size(Scene.boxSize), .operation(.insets(Scene.insets))],
        [Scene.painted()])
      let row = WrapperItem.node(.row, componentID: Scene.secondChild, [], [beside, box])
      let column = WrapperItem.node(.column, componentID: Scene.container, [], [spacer, row])
      var document = WrapperScene.document(
        [column], write: .float(variable: WrapperVariables.width, newValue: movedWidth),
        back: WrapperScene.hiding.0, measureVersion: measureVersion)
      document.measuredID = Scene.child
      document.measuredValueType = place.type

      let before = try WrapperReplay(document, timeSeconds: 0)
      let after = try WrapperReplay.pressing(.tap, at: WrapperScene.toggleMiddle, in: document)

      let keepsItsView = measureVersion < NativeSwiftMeasureVersion.compositional
      #expect(try WrapperPlayer(document).viewCount(of: Scene.box) == (keepsItsView ? 1 : 0))
      #expect(before.measuredValue == place.before)
      #expect(after.measuredValue == place.after)
    }

    /// The box stands at 25 / 3, which no number holds exactly. `BoxLayout.java:232-242` puts its
    /// child at 0, and an expression of the document tells 0 from the least number above it.
    @Test(arguments: WrapperScene.measureVersions)
    func aChildAtTheStartPublishesExactlyZero(measureVersion: Int) throws {
      let replay = try WrapperReplay(
        childAtTheStart(measureVersion: measureVersion), timeSeconds: 0)

      #expect(replay.measuredValue == 0)
      #expect(replay.components[Scene.child]?.frame.minX == 0)
    }

    /// A hidden child keeps the place it had (`BoxLayout.java:215-216` puts only a visible one).
    @Test(arguments: WrapperScene.measureVersions)
    func aChildThatIsHiddenAndShownPublishesExactlyZero(measureVersion: Int) throws {
      let document = childAtTheStart(measureVersion: measureVersion)
      let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
      let show = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)

      let hidden = try WrapperReplay(document, steps: [hide], timeSeconds: 2)
      let shown = try WrapperReplay(document, steps: [hide, show], timeSeconds: 2)

      #expect(hidden.components[Scene.child]?.isGone == true)
      #expect(shown.components[Scene.child]?.isGone == false)
      for replay in [hidden, shown] {
        #expect(replay.measuredValue == 0)
        #expect(replay.components[Scene.child]?.frame.minX == 0)
      }
    }

    /// A new player holds 0 for a child that was hidden from the start (`BoxLayout.java:215-216`).
    @Test func aChildHiddenFromTheStartPublishesZero() throws {
      var document = childAtTheStart(measureVersion: NativeSwiftMeasureVersion.compositional)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let replay = try WrapperReplay(document, timeSeconds: 0)

      #expect(replay.components[Scene.child]?.isGone == true)
      #expect(replay.measuredValue == 0)
      #expect(replay.components[Scene.child]?.frame.minX == 0)
    }

    @Test(arguments: WrapperScene.measureVersions)
    func aHiddenChildKeepsThePlaceItHad(measureVersion: Int) throws {
      let document = childAtTheStart(.center, measureVersion: measureVersion)
      // (50 - 10 - 20) / 2 in the content.
      let place: CGFloat = 10

      let hidden = try WrapperReplay.pressing(.tap, at: WrapperScene.toggleMiddle, in: document)

      #expect(hidden.components[Scene.child]?.isGone == true)
      #expect(hidden.measuredValue == Double(place))
      #expect(hidden.components[Scene.child]?.frame.minX == place)
    }

    private func childAtTheStart(
      _ alignment: BoxAlignment = BoxAlignment(.start, .start), measureVersion: Int
    ) -> WrapperDocument {
      let box = Scene.aligning(
        Scene.box, alignment,
        [.size(width: 50, height: 20), .operation(.insets(BoxInsets(left: 10)))],
        [
          Scene.painted(
            size: CGSize(width: 20, height: 20),
            [.visibility(variable: WrapperVariables.firstVisibility)])
        ])
      let beside = WrapperItem.node(
        .box, componentID: Scene.sibling, [.size(width: 25, height: 20)])
      let row = WrapperItem.node(
        .evenlySpacedRow, componentID: Scene.secondBox, [.size(width: 100, height: 20)],
        [box, beside])
      var document = WrapperScene.document(
        [row], write: WrapperScene.hiding.0, back: WrapperScene.hiding.1,
        measureVersion: measureVersion)
      document.measuredID = Scene.child
      document.measuredValueType = NativeSwiftComponentValueType.localX
      return document
    }

    /// A tree place leaves out the whole padding of the box, not only the last one written.
    @Test(arguments: WrapperScene.measureVersions)
    func aBoxWithTwoPaddingsHasItsChildAtTheContentsStart(measureVersion: Int) throws {
      let paddings: [WrapperModifier] = [.operation(.insets(Scene.insets)), .padding(3)]
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start), paddings, [Scene.painted()])
      let document = WrapperDocument(
        items: [Scene.inContainer([box])], measureVersion: measureVersion)

      let seen = try tree(document)

      #expect(seen[Scene.child]?.frame.origin == .zero)
      #expect(seen == (try tree(document.withEveryBoxKept)))
    }

    /// A FitBox none of whose children fit is gone, but it keeps its place in the box.
    @Test(arguments: WrapperScene.measureVersions)
    func aChildThatHidesItselfKeepsItsPlaceInTheBox(measureVersion: Int) throws {
      let tooLarge = CGSize(width: Scene.boxSize.width * 2, height: Scene.boxSize.height * 2)
      let fitBox = WrapperItem.node(
        .fitBox, componentID: Scene.sibling, [], [Scene.painted(size: tooLarge)])
      let document = WrapperDocument(
        items: [
          Scene.inContainer(.cornerBox, [], [Scene.aligning(around: [fitBox])])
        ], measureVersion: measureVersion)

      let seen = try tree(document)

      #expect(seen[Scene.sibling]?.isGone == true)
      #expect(seen == (try tree(document.withEveryBoxKept)))
    }
  }
#endif
