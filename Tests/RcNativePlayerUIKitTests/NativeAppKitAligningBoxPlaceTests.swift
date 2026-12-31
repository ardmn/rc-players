#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// Where AndroidX 81a15b38f0c7 puts a 30×20 child: `(self - child) / 2` in the middle and
  /// `self - child` at the end (`BoxLayout.java:221-242`), from the box's own place.
  enum BoxPlaces: CaseIterable {
    case noSize, fixed, fill, weight, padded, paddedWithoutASize

    /// How many boxes stand one inside another.
    static let depths = [1, 3, 20]  // lint-ok: R13 none, a few and many between the views

    /// The child's place for start, center and end.
    private var places: (x: [CGFloat], y: [CGFloat]) {
      switch self {
      // The box is as large as the child.
      case .noSize: ([0, 0, 0], [0, 0, 0])
      // 64×50.
      case .fixed: ([0, 17, 34], [0, 15, 30])
      // 80×80, as the container.
      case .fill: ([0, 25, 50], [0, 30, 60])
      // 60 wide beside a sibling of 20, and 50 high.
      case .weight: ([20, 35, 50], [0, 15, 30])
      // 64×50 less 4 and 8 across, 6 and 10 down: 52×34 from (4, 6).
      case .padded: ([4, 15, 26], [6, 13, 20])
      case .paddedWithoutASize: ([4, 4, 4], [6, 6, 6])
      }
    }

    func childFrame(_ alignment: BoxAlignment) -> CGRect {
      func place(_ side: BoxAlignment.Side, in places: [CGFloat]) -> CGFloat {
        switch side {
        case .start: places[0]
        case .center: places[1]
        case .end: places[2]
        }
      }
      let origin = CGPoint(
        x: place(alignment.horizontal.side, in: places.x),
        y: place(alignment.vertical.side, in: places.y))
      return CGRect(origin: origin, size: BoxScene.childSize)
    }

    private var modifiers: [WrapperModifier] {
      let size = BoxScene.size(BoxScene.boxSize)
      let insets = WrapperModifier.operation(.insets(BoxScene.insets))
      return switch self {
      case .noSize: []
      case .fixed: [size]
      case .fill: [.operation(.fillWidth), .operation(.fillHeight)]
      case .weight:
        [.operation(.weightWidth), .operation(.height(Float(BoxScene.boxSize.height)))]
      case .padded: [size, insets]
      case .paddedWithoutASize: [insets]
      }
    }

    func item(_ alignment: BoxAlignment, _ items: [WrapperItem]) -> WrapperItem {
      let box = BoxScene.aligning(BoxScene.box, alignment, modifiers, items)
      guard self == .weight else { return BoxScene.inContainer([box]) }

      let sibling = BoxScene.painted(
        BoxScene.sibling, .blue,
        size: CGSize(width: CGFloat(BoxScene.siblingWidth), height: BoxScene.childSize.height))
      return BoxScene.inContainer(.row, [], [sibling, box])
    }
  }

  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxPlaceTests {
    /// The child's view and its paint.
    private func expectChild(
      at frame: CGRect, in document: WrapperDocument, _ moment: Comment,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let twins = try BoxTwins(document)
      #expect(
        twins.player.frame(of: Scene.child) == frame, moment, sourceLocation: sourceLocation)
      #expect(
        try twins.player.picture().bounds(of: .red) == frame, moment,
        sourceLocation: sourceLocation)
      try twins.expectSame(moment, sourceLocation: sourceLocation)
    }

    @Test(arguments: BoxPlaces.allCases, BoxAlignment.all)
    func aBoxPutsItsChildWhereAndroidXDoes(places: BoxPlaces, alignment: BoxAlignment) throws {
      for measureVersion in WrapperScene.measureVersions {
        let document = WrapperDocument(
          items: [places.item(alignment, [Scene.painted()])], measureVersion: measureVersion)

        try expectChild(
          at: places.childFrame(alignment), in: document, "measure version \(measureVersion)")
      }
    }

    /// Each box fills the one around it less a padding of 1, so the end is one point nearer
    /// for each box.
    @Test(arguments: BoxPlaces.depths, WrapperScene.measureVersions)
    func boxesInsideBoxesAddTheirPlaces(depth: Int, measureVersion: Int) throws {
      let onePoint = WrapperModifier.padding(1)
      let boxes = Scene.nested(
        depth: depth, .bottomEnd, [.operation(.fillWidth), .operation(.fillHeight), onePoint],
        [Scene.painted()])
      let end = CGFloat(Scene.containerSide) - CGFloat(depth)
      let frame = CGRect(
        x: end - Scene.childSize.width, y: end - Scene.childSize.height,
        width: Scene.childSize.width, height: Scene.childSize.height)

      try expectChild(
        at: frame,
        in: WrapperDocument(
          items: [Scene.inContainer([boxes])], measureVersion: measureVersion), "opened")
    }

    /// The box bounds what it measures (`BoxLayout.java:175`), so nothing is left to align.
    @Test(arguments: BoxAlignment.all, WrapperScene.measureVersions)
    func aChildLargerThanItsBoxGetsTheBoxsSize(
      alignment: BoxAlignment, measureVersion: Int
    ) throws {
      let larger = CGSize(width: Scene.boxSize.width * 2, height: Scene.boxSize.height * 2)
      let box = Scene.aligning(
        alignment, around: [Scene.painted(Scene.child, .red, size: larger)])

      try expectChild(
        at: CGRect(origin: .zero, size: Scene.boxSize),
        in: WrapperDocument(items: [Scene.inContainer([box])], measureVersion: measureVersion),
        "opened")
    }

    /// The tree a host reads names every component, with a view or without one.
    @Test(arguments: BoxPlaces.allCases, WrapperScene.measureVersions)
    func theTreeOfTheDocumentHasEveryBoxInItsPlace(
      places: BoxPlaces, measureVersion: Int
    ) throws {
      let document = WrapperDocument(
        items: [places.item(.center, [Scene.painted()])], measureVersion: measureVersion)

      let tree = try WrapperReplay(document, timeSeconds: 0).components
      let expected = try WrapperReplay(document.withEveryBoxKept, timeSeconds: 0).components

      #expect(tree[Scene.box] != nil)
      #expect(tree == expected)
    }
  }
#endif
