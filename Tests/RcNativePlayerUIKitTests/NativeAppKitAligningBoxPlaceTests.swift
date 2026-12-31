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

    /// Where the box puts its child's frame, from its place in the container and its padding.
    private var content: CGRect {
      let (boxSize, insets) = (BoxScene.boxSize, BoxScene.insets)
      let (left, top) = (CGFloat(insets.left), CGFloat(insets.top))
      let side = CGFloat(BoxScene.containerSide)
      let sibling = CGFloat(BoxScene.siblingWidth)
      return switch self {
      // The box is as large as the child.
      case .noSize: CGRect(origin: .zero, size: BoxScene.childSize)
      case .fixed: CGRect(origin: .zero, size: boxSize)
      case .fill: CGRect(x: 0, y: 0, width: side, height: side)
      case .weight: CGRect(x: sibling, y: 0, width: side - sibling, height: boxSize.height)
      case .padded:
        CGRect(
          x: left, y: top, width: boxSize.width - left - CGFloat(insets.right),
          height: boxSize.height - top - CGFloat(insets.bottom))
      case .paddedWithoutASize: CGRect(origin: CGPoint(x: left, y: top), size: BoxScene.childSize)
      }
    }

    func childFrame(_ alignment: BoxAlignment) -> CGRect {
      func place(_ side: BoxAlignment.Side, spare: CGFloat) -> CGFloat {
        switch side {
        case .start: 0
        case .center: spare / 2
        case .end: spare
        }
      }
      let (area, child) = (content, BoxScene.childSize)
      let origin = CGPoint(
        x: area.minX + place(alignment.horizontal.side, spare: area.width - child.width),
        y: area.minY + place(alignment.vertical.side, spare: area.height - child.height))
      return CGRect(origin: origin, size: child)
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
