#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// Presses and drags on a 64×50 box at (0, 0) whose 30×20 child stands at (17, 15), or 30
  /// further right and so 13 points out of the box.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxPressTests {
    /// The child's place in the middle of the box, moved or not.
    enum ChildPlace: CaseIterable {
      case inside, stickingOut

      static let outward: CGFloat = 30

      var offset: CGPoint { CGPoint(x: self == .inside ? 0 : Self.outward, y: 0) }
    }

    /// Points on both sides of every edge of the box and of the child at both places.
    private static let points: [CGPoint] = {
      let (childX, childY) = (Scene.centredChildOrigin.x, Scene.centredChildOrigin.y)
      let moved = childX + ChildPlace.outward
      let edgesX = [
        0, childX, childX + Scene.childSize.width, moved, moved + Scene.childSize.width,
        Scene.boxSize.width, CGFloat(Scene.containerSide),
      ]
      let edgesY = [
        0, childY, childY + Scene.childSize.height, Scene.boxSize.height,
        CGFloat(Scene.containerSide),
      ]
      let nextToAnEdge: [CGFloat] = [-0.5, 0, 0.5]
      func beside(_ edges: [CGFloat]) -> [CGFloat] {
        edges.flatMap { edge in nextToAnEdge.map { edge + $0 } }
      }
      return beside(edgesY).flatMap { y in beside(edgesX).map { CGPoint(x: $0, y: y) } }
    }()

    private func document(_ place: ChildPlace, kind: PressKind = .tap) -> WrapperDocument {
      // A painted child answers a tap already.
      let press = kind == .tap ? [] : [WrapperModifier.click(action: Scene.child, kind: kind)]
      let child = Scene.painted(
        Scene.child, .red, size: Scene.childSize, movedBy: place.offset, press)
      return WrapperDocument(items: [Scene.inContainer([Scene.aligning(around: [child])])])
    }

    /// A press enters a component where its box is (`Component.java:1561-1571`), so the part of
    /// the child outside the box is out of reach.
    @Test func aPressReachesTheChildOnlyInsideTheBox() throws {
      let player = try WrapperPlayer(document(.stickingOut))
      let childInsideTheBox = CGPoint(x: Scene.boxSize.width - 1, y: Scene.boxSize.height / 2)
      let childOutsideTheBox = CGPoint(x: Scene.boxSize.width + 1, y: Scene.boxSize.height / 2)
      let boxBesideTheChild = CGPoint(x: 1, y: 1)

      #expect(try player.press(at: childInsideTheBox) == [action(Scene.child)])
      #expect(try player.press(at: childOutsideTheBox) == [action(Scene.container)])
      #expect(try player.press(at: boxBesideTheChild) == [action(Scene.container)])
    }

    @Test(arguments: ChildPlace.allCases, PressKind.allCases)
    func aPressAtAnyEdgeReachesWhatItReachesWithTheBoxsView(
      place: ChildPlace, kind: PressKind
    ) throws {
      let twins = try BoxTwins(document(place, kind: kind))

      let reached = try twins.player.receivers(at: Self.points, kind)

      #expect(reached == (try twins.twin.receivers(at: Self.points, kind)))
      #expect(Set(reached).count > 1, "some points reach the child and some do not")
    }

    /// The outer box moves from 25 / 3 to 0, and the one in it from 25 / 3 + 10 to 10. A component
    /// is pressed at its left edge too (`Component.java:1561-1571`).
    @Test func aPressAtTheEdgeOfABoxThatMovedReachesItsChild() throws {
      let narrowSize = CGSize(width: 30, height: 20)
      let inner = Scene.aligning(
        Scene.box, .center, [Scene.size(narrowSize)], [Scene.painted(size: narrowSize)])
      let outer = Scene.aligning(
        Scene.secondBox, .center, [.size(width: 50, height: 20)], [inner])
      let beside = WrapperItem.node(
        .box, componentID: Scene.sibling, [.size(width: 25, height: 20)])
      let row = WrapperItem.node(
        .evenlySpacedRow, componentID: Scene.container, [.operation(.fillWidth)], [outer, beside])
      let player = try WrapperPlayer(WrapperDocument(items: [row]))

      player.resizeWithoutAFrame(CGSize(width: 100, height: 20))
      player.resizeWithoutAFrame(CGSize(width: 75, height: 20))

      #expect(try player.press(at: CGPoint(x: 10, y: 10)) == [action(Scene.child)])
    }

    /// The later of two boxes that overlap takes a press only where its child is.
    @Test func aPressBesideTheUpperBoxsChildReachesTheLowerBoxsChild() throws {
      let lower = Scene.aligning(BoxAlignment(.start, .start), around: [Scene.painted()])
      let upper = Scene.aligning(
        Scene.secondBox, .bottomEnd, [Scene.size(Scene.boxSize)],
        [Scene.painted(Scene.secondChild, .blue)])
      let twins = try BoxTwins(WrapperDocument(items: [Scene.inContainer([lower, upper])]))

      #expect(
        try twins.player.receivers(at: Self.points) == twins.twin.receivers(at: Self.points))
      try twins.expectSame("opened")
    }

    /// Whether a drag from `point` moves the scroll of `document`; nothing else is dragged.
    private func scrolls(_ document: WrapperDocument, from point: CGPoint) throws -> Bool {
      let distance: CGFloat = 10
      let (movedAt, liftedAt) = (0.1, 0.2)  // lint-ok: R13 seconds, in order
      let drag: [[String: Any]] = [
        ["kind": "touch_down", "x": point.x, "y": point.y, "at": 0],
        ["kind": "touch_drag", "x": point.x - distance, "y": point.y, "at": movedAt],
        ["kind": "touch_up", "x": point.x - distance, "y": point.y, "at": liftedAt],
      ]
      let replay = try WrapperReplay(document, steps: drag, timeSeconds: liftedAt)
      return try #require(replay.scrollPosition) != 0
    }

    @Test(arguments: ChildPlace.allCases)
    func aDragScrollsWhatItScrollsWithTheBoxsView(place: ChildPlace) throws {
      let wideContent = Scene.painted(
        Scene.child, .red, size: CGSize(width: Scene.boxSize.width * 2, height: 1))
      let scroll = WrapperItem.node(
        .row, componentID: Scene.sibling,
        [
          .offset(x: Float(place.offset.x), y: 0), Scene.size(Scene.childSize), .horizontalScroll,
        ], [wideContent])
      let document = WrapperDocument(
        items: [Scene.inContainer([Scene.aligning(around: [scroll])])])
      let step: CGFloat = 8
      let line = stride(from: step / 2, to: CGFloat(Scene.containerSide), by: step)
      // Across the middle of the box, then down through the scroll.
      let points =
        line.map { CGPoint(x: $0, y: Scene.boxSize.height / 2) }
        + line.map { CGPoint(x: Scene.boxSize.width - step, y: $0) }

      let moved = try points.map { try scrolls(document, from: $0) }

      #expect(moved == (try points.map { try scrolls(document.withEveryBoxKept, from: $0) }))
      #expect(moved.contains(true) && moved.contains(false))
    }
  }
#endif
