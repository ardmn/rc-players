#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The places a host reads from the tree, for boxes without a view. The expected ones are those
  /// of the same document whose every box keeps its view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxTreeTests {
    /// No drawing that starts here is seen.
    private static let notYet: Float = 1_000_000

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
        alignedChildDocument(measureVersion: measureVersion), timeSeconds: 0)

      #expect(replay.measuredValue == 0)
      #expect(replay.components[Scene.child]?.frame.minX == 0)
    }

    /// A hidden child keeps the place it had (`BoxLayout.java:215-216` puts all but a GONE one).
    @Test(arguments: WrapperScene.measureVersions)
    func aChildThatIsHiddenAndShownPublishesExactlyZero(measureVersion: Int) throws {
      let document = alignedChildDocument(measureVersion: measureVersion)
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
      var document = alignedChildDocument(measureVersion: NativeSwiftMeasureVersion.compositional)
      document.integers[WrapperVariables.firstVisibility] = NativeSwiftVisibility.gone

      let replay = try WrapperReplay(document, timeSeconds: 0)

      #expect(replay.components[Scene.child]?.isGone == true)
      #expect(replay.measuredValue == 0)
      #expect(replay.components[Scene.child]?.frame.minX == 0)
    }

    @Test(arguments: WrapperScene.measureVersions)
    func aHiddenChildKeepsThePlaceItHad(measureVersion: Int) throws {
      let document = alignedChildDocument(.center, measureVersion: measureVersion)
      // (50 - 10 - 20) / 2 in the content.
      let place: CGFloat = 10

      let hidden = try WrapperReplay.pressing(.tap, at: WrapperScene.toggleMiddle, in: document)

      #expect(hidden.components[Scene.child]?.isGone == true)
      #expect(hidden.measuredValue == Double(place))
      #expect(hidden.components[Scene.child]?.frame.minX == place)
    }

    /// A component that starts to draw gets a new view, and what it holds with it. The place belongs
    /// to the component (`FlatMeasurePass.java:203-215`).
    @Test(arguments: [Scene.child, Scene.secondBox], WrapperScene.measureVersions)
    func aHiddenChildKeepsItsPlaceInANewView(drawingID: Int, measureVersion: Int) throws {
      let document = alignedChildDocument(
        .center, drawingID: drawingID, measureVersion: measureVersion)
      let hide = WrapperReplay.pressStep(at: WrapperScene.toggleMiddle, seconds: 0)
      let draw = WrapperReplay.pressStep(at: WrapperScene.restoreMiddle, seconds: 1)
      let place: CGFloat = 10

      let drawn = try WrapperReplay(document, steps: [hide, draw], timeSeconds: 2)

      #expect(drawn.components[Scene.child]?.isGone == true)
      withKnownIssue("A box with a view loses the place") {
        #expect(drawn.measuredValue == Double(place))
        #expect(drawn.components[Scene.child]?.frame.minX == place)
      } when: {
        measureVersion != NativeSwiftMeasureVersion.compositional
      }
    }

    /// The box lays out what the wrapper holds (`LayoutComponent.java:371-375`), so the wrapper is at
    /// 0 and its child in the middle of the content. Both are hidden at once, and neither is put anew.
    @Test(arguments: WrapperScene.measureVersions, [Float(0), 10])
    func whatAHiddenWrapperHoldsKeepsItsPlace(measureVersion: Int, padding: Float) throws {
      let visibility = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let (boxWidth, childWidth): (Float, Float) = (50, 30)
      let child = Scene.painted(
        size: CGSize(width: CGFloat(childWidth), height: 20), [visibility])
      let box = Scene.aligning(
        Scene.box, .center,
        [.size(width: boxWidth, height: 20), .operation(.insets(BoxInsets(left: padding)))],
        [.content(wrapperID: Scene.secondChild, [visibility], [child])])
      var document = WrapperScene.document(
        [Scene.inContainer([box])], write: WrapperScene.hiding.0, back: WrapperScene.hiding.1,
        measureVersion: measureVersion)
      document.measuredID = Scene.child
      document.measuredValueType = NativeSwiftComponentValueType.rootX
      let place = Double(padding + (boxWidth - padding - childWidth) / 2)

      let shown = try WrapperReplay(document, timeSeconds: 1)
      let hidden = try WrapperReplay.pressing(.tap, at: WrapperScene.toggleMiddle, in: document)

      #expect(shown.measuredValue == place)
      #expect(hidden.components[Scene.child]?.isGone == true)
      #expect(hidden.measuredValue == place)
    }

    /// With `drawingID` the second button makes that component draw.
    private func alignedChildDocument(
      _ alignment: BoxAlignment = BoxAlignment(.start, .start), drawingID: Int? = nil,
      measureVersion: Int
    ) -> WrapperDocument {
      let drawing = { (id: Int) -> [WrapperModifier] in
        id == drawingID
          ? [.drawFrom(variable: WrapperVariables.drawStart, side: WrapperScene.inset)] : []
      }
      let box = Scene.aligning(
        Scene.box, alignment,
        [.size(width: 50, height: 20), .operation(.insets(BoxInsets(left: 10)))],
        [
          Scene.painted(
            size: CGSize(width: 20, height: 20),
            [.visibility(variable: WrapperVariables.firstVisibility)] + drawing(Scene.child))
        ])
      let beside = WrapperItem.node(
        .box, componentID: Scene.sibling, [.size(width: 25, height: 20)])
      let row = WrapperItem.node(
        .evenlySpacedRow, componentID: Scene.secondBox,
        [.size(width: 100, height: 20)] + drawing(Scene.secondBox),
        [box, beside])
      var document = WrapperScene.document(
        [row], write: WrapperScene.hiding.0,
        back: drawingID == nil
          ? WrapperScene.hiding.1 : .float(variable: WrapperVariables.drawStart, newValue: 0),
        measureVersion: measureVersion)
      if drawingID != nil { document.floats[WrapperVariables.drawStart] = Self.notYet }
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
