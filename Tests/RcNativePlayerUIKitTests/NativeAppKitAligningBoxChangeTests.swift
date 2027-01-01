#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  private typealias Scene = BoxScene

  /// After every change a box without a view shows, presses and reads as one with a view, and what
  /// has a view keeps it.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxChangeTests {
    private static let small = CGSize(width: 70, height: 90)
    private static let large = CGSize(width: 200, height: 150)
    private static let narrowWidth: Float = 40
    private static let wideWidth: Float = 70

    /// A child centred in a box that fills the document.
    private var filled: WrapperItem {
      Scene.aligning(
        Scene.box, .center, [.operation(.fillWidth), .operation(.fillHeight)], [Scene.painted()])
    }

    /// A child centred in a box as wide as the document's variable says.
    private var bound: WrapperItem {
      Scene.aligning(
        Scene.box, .center,
        [.boundWidth(variable: WrapperVariables.width, height: Float(Scene.boxSize.height))],
        [Scene.painted()])
    }

    private var widening: (ClickWrite, ClickWrite) {
      (
        .float(variable: WrapperVariables.width, newValue: Self.wideWidth),
        .float(variable: WrapperVariables.width, newValue: Self.narrowWidth)
      )
    }

    private func childOrigin(in player: WrapperPlayer) -> CGPoint? {
      player.frame(of: Scene.child)?.origin
    }

    /// (40 - 30) / 2, then (70 - 30) / 2, and always (50 - 20) / 2 down.
    @Test(arguments: WrapperScene.measureVersions)
    func aWriteThatChangesTheBoxsWidthMovesItsChild(measureVersion: Int) throws {
      let (write, back) = widening
      let twins = try BoxTwins(
        WrapperScene.document(
          [Scene.inContainer([bound])], write: write, back: back, measureVersion: measureVersion))
      let (narrow, wide) = (CGPoint(x: 5, y: 15), CGPoint(x: 20, y: 15))

      #expect(childOrigin(in: twins.player) == narrow)
      try twins.expectSame("opened")
      try twins.expectSame(after: "wider") { try $0.press(component: WrapperScene.toggle) }
      #expect(childOrigin(in: twins.player) == wide)
      try twins.expectSame(after: "as at first") {
        try $0.press(component: WrapperScene.restore)
      }

      #expect(childOrigin(in: twins.player) == narrow)
    }

    /// (200 - 30) / 2 and (150 - 20) / 2, then (70 - 30) / 2 and (90 - 20) / 2.
    @Test(arguments: WrapperScene.measureVersions, [true, false])
    func aNewSizeOfThePlayerMovesTheChildOfAFilledBox(
      measureVersion: Int, makesAFrame: Bool
    ) throws {
      let (write, back) = widening
      let twins = try BoxTwins(
        WrapperScene.document([filled], write: write, back: back, measureVersion: measureVersion))
      func resize(_ size: CGSize, pressing button: Int, _ moment: Comment) throws {
        try twins.expectSame(after: moment) { player in
          player.resizeWithoutAFrame(size)
          if makesAFrame { try player.press(component: button) }
        }
      }

      try resize(Self.large, pressing: WrapperScene.toggle, "larger")
      #expect(childOrigin(in: twins.player) == CGPoint(x: 85, y: 65))
      try resize(Self.small, pressing: WrapperScene.restore, "smaller")

      #expect(childOrigin(in: twins.player) == CGPoint(x: 20, y: 35))
    }

    /// The child takes half of the player's width (`CompositionalMeasurePolicy.java:803-810`)
    /// and the box stays 100 wide, so its child is at (100 - 60) / 2, then (100 - 90) / 2.
    private func halfShare(column modifiers: [WrapperModifier]) -> WrapperDocument {
      let leastSide: Float = 100
      /// More than the wider player, so that the box's constraint is the player's width.
      let mostSide: Float = 1000
      let childHeight: Float = 20
      let half: Float = 0.5
      let child = WrapperItem.node(
        .box, componentID: Scene.child,
        [.operation(.fillWidthShare(half)), .operation(.height(childHeight)), .background(.red)])
      let box = Scene.aligning(
        Scene.box, .center, [.operation(.limits(minimum: leastSide, maximum: mostSide))], [child])
      let column = WrapperItem.node(.column, componentID: Scene.container, modifiers, [box])
      return WrapperDocument(items: [column])
    }

    private static let narrowShare = CGRect(x: 20, y: 40, width: 60, height: 20)
    private static let wideShare = CGRect(x: 5, y: 40, width: 90, height: 20)
    private static let wider = CGSize(
      width: WrapperDocument.side * 3 / 2, height: WrapperDocument.side)

    @Test func aChildMeasuredForANewWidthMovesInABoxThatKeepsItsSize() throws {
      let player = try WrapperPlayer(
        halfShare(column: [.operation(.fillWidth), .operation(.fillHeight)]))

      #expect(player.frame(of: Scene.child) == Self.narrowShare)
      player.resizeWithoutAFrame(Self.wider)
      #expect(player.frame(of: Scene.child) == Self.wideShare)
      #expect(try player.tree()[Scene.child]?.frame == Self.wideShare)
      player.resizeWithoutAFrame(CGSize(width: WrapperDocument.side, height: WrapperDocument.side))

      #expect(player.frame(of: Scene.child) == Self.narrowShare)
    }

    /// Main's own fault, with a box's view too: a column that keeps its size is not laid out again.
    @Test(arguments: [false, true])
    func aShareOfANewWidthIsKeptInAColumnThatKeepsItsSize(keepsEveryBox: Bool) throws {
      let document = halfShare(column: [])
      let player = try WrapperPlayer(keepsEveryBox ? document.withEveryBoxKept : document)
      try #require(player.frame(of: Scene.child) == Self.narrowShare)

      player.resizeWithoutAFrame(Self.wider)

      withKnownIssue("main does not measure a column that keeps its size again") {
        #expect(player.frame(of: Scene.child) == Self.wideShare)
      }
    }

    /// The box keeps its size and moves down: a weight above it follows the player's height.
    @Test(arguments: WrapperScene.measureVersions)
    func aBoxThatOnlyMovesTakesItsChildAlong(measureVersion: Int) throws {
      let above = WrapperItem.node(
        .box, componentID: Scene.sibling, [.operation(.fillWidth), .operation(.weightHeight)])
      let column = WrapperItem.node(
        .column, componentID: Scene.container,
        [.operation(.fillWidth), .operation(.fillHeight)],
        [above, Scene.aligning(around: [Scene.painted()])])
      let twins = try BoxTwins(
        WrapperDocument(items: [column], measureVersion: measureVersion))
      /// The box is the lowest part of the player, with its child in the middle of it.
      func expectedOrigin(_ size: CGSize) -> CGPoint {
        CGPoint(
          x: Scene.centredChildOrigin.x,
          y: size.height - Scene.boxSize.height + Scene.centredChildOrigin.y)
      }

      for size in [Self.large, Self.small, Self.large] {
        try twins.expectSame(after: "\(size)") { $0.resizeWithoutAFrame(size) }

        #expect(childOrigin(in: twins.player) == expectedOrigin(size), "\(size)")
      }
    }

    @Test(arguments: WrapperScene.measureVersions)
    func aScreenOfAnotherDensityShowsTheSame(measureVersion: Int) throws {
      let text = WrapperItem.node(.text, componentID: Scene.secondChild)
      let twins = try BoxTwins(
        WrapperDocument(
          items: [
            Scene.inContainer(
              .column, [],
              [
                Scene.aligning(around: [Scene.painted()]),
                Scene.aligning(Scene.secondBox, .center, [.operation(.fillWidth)], [text]),
              ])
          ], measureVersion: measureVersion))
      let origin = childOrigin(in: twins.player)
      let (retina, plain) = (CGFloat(2), CGFloat(1))

      for pixelsPerPoint in [retina, plain] {
        twins.moveToScreen(pixelsPerPoint: pixelsPerPoint)

        #expect(
          CGFloat(try twins.player.bitmap().pixelsWide)
            == CGFloat(WrapperDocument.side) * pixelsPerPoint)
        #expect(childOrigin(in: twins.player) == origin)
        try twins.expectSame("\(pixelsPerPoint) pixels a point")
      }
    }

    enum HiddenChild: CaseIterable {
      case gone, invisible

      var write: ClickWrite {
        WrapperScene.visibility(
          self == .gone ? NativeSwiftVisibility.gone : NativeSwiftVisibility.invisible)
      }
    }

    /// The box has no size of its own, so a child that is gone leaves it empty; an invisible one
    /// keeps its room.
    @Test(arguments: HiddenChild.allCases, WrapperScene.measureVersions)
    func aChildHiddenAndShownAgainComesBack(hidden: HiddenChild, measureVersion: Int) throws {
      let child = Scene.painted(
        Scene.child, .red, size: Scene.childSize,
        [.visibility(variable: WrapperVariables.firstVisibility)])
      let below = Scene.aligning(
        Scene.secondBox, .center, [], [Scene.painted(Scene.secondChild, .blue)])
      let column = Scene.inContainer(
        .column, [], [Scene.aligning(Scene.box, .center, [], [child]), below])
      let twins = try BoxTwins(
        WrapperScene.document(
          [column], write: hidden.write,
          back: WrapperScene.visibility(NativeSwiftVisibility.visible),
          measureVersion: measureVersion))
      let belowTheChild = CGPoint(x: 0, y: Scene.childSize.height)

      #expect(twins.player.frame(of: Scene.secondChild)?.origin == belowTheChild)
      try twins.expectSame(after: "hidden") { try $0.press(component: WrapperScene.toggle) }
      #expect(try twins.player.picture().bounds(of: .red) == nil)
      #expect(
        twins.player.frame(of: Scene.secondChild)?.origin
          == (hidden == .gone ? .zero : belowTheChild))
      try twins.expectSame(after: "shown again") {
        try $0.press(component: WrapperScene.restore)
      }

      #expect(childOrigin(in: twins.player) == .zero)
      #expect(twins.player.frame(of: Scene.secondChild)?.origin == belowTheChild)
    }

    /// A child that starts to draw gets a new view, also while it is hidden and nothing moves.
    @Test(arguments: HiddenChild.allCases, WrapperScene.measureVersions)
    func aHiddenChildReplacedByANewViewStaysInItsPlace(
      hidden: HiddenChild, measureVersion: Int
    ) throws {
      let notYet: Float = 1_000_000
      let child = Scene.painted(
        Scene.child, .red, size: Scene.childSize,
        [
          .visibility(variable: WrapperVariables.firstVisibility),
          .drawFrom(variable: WrapperVariables.drawStart, side: WrapperScene.inset),
        ])
      let sibling = Scene.painted(Scene.sibling, .blue)
      let column = Scene.inContainer(.column, [], [sibling, Scene.aligning(around: [child])])
      var document = WrapperScene.document(
        [column],
        write: .float(variable: WrapperVariables.drawStart, newValue: 0),
        back: WrapperScene.visibility(NativeSwiftVisibility.visible),
        measureVersion: measureVersion)
      document.floats[WrapperVariables.drawStart] = notYet
      document.integers[WrapperVariables.firstVisibility] =
        hidden == .gone ? NativeSwiftVisibility.gone : NativeSwiftVisibility.invisible
      let twins = try BoxTwins(document)
      let first = try #require(twins.player.views(of: [Scene.child])[Scene.child])

      try twins.both { try $0.press(component: WrapperScene.toggle) }

      let second = try #require(twins.player.views(of: [Scene.child])[Scene.child])
      #expect(second !== first)
      try twins.expectSame("replaced while hidden")
      try twins.both { try $0.press(component: WrapperScene.restore) }
      try twins.expectSame("shown")
    }

    /// The host gives a new document a player view of its own, so the box gets its view with it.
    @Test func aBoxThatGetsABackgroundInANewDocumentShowsIt() throws {
      let size = Scene.size(Scene.boxSize)
      func document(_ modifiers: [WrapperModifier]) -> WrapperDocument {
        WrapperDocument(
          items: [
            Scene.inContainer([Scene.aligning(Scene.box, .center, modifiers, [Scene.painted()])])
          ])
      }
      let (plain, filled) = (document([size]), document([size, .background(.blue)]))
      let host = NativeMacRepresentableHost()
      host.frame = NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side)
      try #require(WrapperWindow.containerOfRunningCase).addSubview(host)
      func childFrame(afterLoading document: WrapperDocument) throws -> CGRect {
        host.load(data: document.wireData, policy: .compatible, executionLimits: .init())
        host.layoutSubtreeIfNeeded()
        let child = try #require(host.subviews.last?.componentView(withID: Scene.child))
        return child.convert(child.bounds, to: host.subviews.last)
      }
      let place = CGRect(origin: Scene.centredChildOrigin, size: Scene.childSize)

      #expect(try childFrame(afterLoading: plain) == place)
      #expect(try childFrame(afterLoading: filled) == place)

      let box = try #require(host.subviews.last?.componentView(withID: Scene.box))
      #expect(box.convert(box.bounds, to: host.subviews.last).size == Scene.boxSize)
      try BoxTwins(plain).expectSame("first document")
      try BoxTwins(filled).expectSame("new document")
    }
  }
#endif
