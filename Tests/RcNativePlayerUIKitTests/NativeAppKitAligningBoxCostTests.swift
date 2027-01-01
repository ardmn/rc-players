#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The least CPU time of this thread in which the decoder reads `document`.
  private func decodingNanoseconds(_ document: WrapperDocument) throws -> UInt64 {
    let runs = 5
    let wireBytes = document.wireData
    var times: [UInt64] = []
    for _ in 0..<runs {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let decoded = try NativeSwiftDocumentDecoder.decode(wireBytes)
      times.append(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
      withExtendedLifetime(decoded) {}
    }
    return times.min() ?? 0
  }

  /// How often views were given a frame, an equal one included.
  @MainActor private final class FrameAssignments {
    private(set) var count = 0
    private var observations: [NSKeyValueObservation] = []

    init(of views: [NSView]) {
      observations = views.map { view in
        view.observe(\.frame) { [weak self] _, _ in
          MainActor.assumeIsolated { self?.count += 1 }
        }
      }
    }
  }

  /// How many times views changed their frame, a move of the origin alone included.
  @MainActor private final class FrameChanges: NSObject {
    private(set) var count = 0

    init(of views: [NSView]) {
      super.init()
      // AppKit posts on the main thread, and forgets an observer that is gone.
      for view in views {
        NotificationCenter.default.addObserver(
          self, selector: #selector(changed), name: NSView.frameDidChangeNotification,
          object: view)
      }
    }

    @objc private func changed() { count += 1 }
  }

  /// A new size of the player does not place again what stands in a box that keeps its size.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxCostTests {
    private static let boxCount = 10
    private static let firstChild = 500

    private var childIDs: [Int] { (0..<Self.boxCount).map { Self.firstChild + $0 } }

    /// A column as wide as the player, of boxes of a fixed size.
    private var document: WrapperDocument {
      let boxes = childIDs.enumerated().map { index, childID in
        Scene.aligning(
          Scene.firstNestedBox + index, .center, [Scene.size(Scene.boxSize)],
          [Scene.painted(childID)])
      }
      let column = WrapperItem.node(
        .column, componentID: Scene.container, [.operation(.fillWidth)], boxes)
      return WrapperDocument(items: [column])
    }

    /// The tests below count nothing if AppKit does not report an equal frame.
    @Test func anEqualFrameIsCounted() {
      let view = NSView(frame: NSRect(origin: .zero, size: Scene.childSize))
      let assignments = FrameAssignments(of: [view])

      view.frame = NSRect(origin: .zero, size: Scene.childSize)

      #expect(assignments.count == 1)
    }

    @Test func aMoveIsCounted() {
      let view = NSView(frame: NSRect(origin: .zero, size: Scene.childSize))
      let changes = FrameChanges(of: [view])

      view.setFrameOrigin(CGPoint(x: Scene.childSize.width, y: 0))

      #expect(changes.count == 1)
    }

    /// The box stands at the foot of the player, so a taller one only moves it. Its child is in the
    /// middle of it (`BoxLayout.java:221-242`).
    @Test func aBoxThatOnlyMovesChangesTheFrameOfItsChildOnce() throws {
      let above = WrapperItem.node(
        .box, componentID: Scene.sibling, [.operation(.fillWidth), .operation(.weightHeight)])
      let column = WrapperItem.node(
        .column, componentID: Scene.container,
        [.operation(.fillWidth), .operation(.fillHeight)],
        [above, Scene.aligning(around: [Scene.painted()])])
      let player = try WrapperPlayer(WrapperDocument(items: [column]))
      let child = try #require(player.views(of: [Scene.child])[Scene.child])
      let changes = FrameChanges(of: [child])
      let taller = CGSize(width: WrapperDocument.side, height: WrapperDocument.side * 2)

      player.resizeWithoutAFrame(taller)

      let inTheBox = CGRect(origin: Scene.centredChildOrigin, size: Scene.childSize)
      #expect(changes.count == 1)
      #expect(
        player.frame(of: Scene.child)
          == inTheBox.offsetBy(dx: 0, dy: taller.height - Scene.boxSize.height))
    }

    /// Components of one kind beside each other, inside `depth` bare wrappers.
    private func wrapped(depth: Int, _ item: (Int) -> WrapperItem) -> WrapperDocument {
      // Enough for the climbs to show, within the decoder's 20,000 components.
      let itemCount = 4000
      let firstItemID = 1000
      let items = (0..<itemCount).map { item(firstItemID + $0) }
      return WrapperDocument(
        items: [Scene.inContainer(.row, [], [WrapperScene.nested(depth: depth, items)])])
    }

    /// The wrappers are looked through once, not once for each box in them.
    @Test func boxesInsideDeepWrappersDoNotDecodeManyTimesSlower() throws {
      let deepest = 250
      // Looking through them for each box takes far longer than this, once takes about as long.
      let mostTimesSlower: UInt64 = 4
      let box = { (componentID: Int) in Scene.aligning(componentID, .center, [], []) }
      let shallow = try decodingNanoseconds(wrapped(depth: 1, box))

      let deep = try decodingNanoseconds(wrapped(depth: deepest, box))

      #expect(deep < shallow * mostTimesSlower, "\(deep) ns against \(shallow) ns")
    }

    /// The holders of a host's control are marked once, not once for each control in them.
    @Test func controlsInsideDeepWrappersDoNotDecodeManyTimesSlower() throws {
      let deepest = 250
      // Marking them for each control takes far longer than this, once takes about as long.
      let mostTimesSlower: UInt64 = 2
      let shallow = try decodingNanoseconds(wrapped(depth: 1, Scene.input))

      let deep = try decodingNanoseconds(wrapped(depth: deepest, Scene.input))

      #expect(deep < shallow * mostTimesSlower, "\(deep) ns against \(shallow) ns")
    }

    /// Two boxes of at least 100, one in another, at the foot of the player, around a child of
    /// half the player's width.
    private func nestedShare(inAWrapper: Bool = false) -> WrapperDocument {
      let leastSide: Float = 100
      /// More than the larger player, so that the box's constraint is the player's width.
      let mostSide: Float = 1000
      let childHeight: Float = 20
      let half: Float = 0.5
      let child = WrapperItem.node(
        .box, componentID: Scene.child,
        [.operation(.fillWidthShare(half)), .operation(.height(childHeight)), .background(.red)])
      let bounded = [WrapperModifier.operation(.limits(minimum: leastSide, maximum: mostSide))]
      let inner = Scene.aligning(Scene.secondBox, .center, bounded, [child])
      // A padding of 0 gives the wrapper a view.
      let content = inAWrapper ? WrapperScene.wrapped([inner], [.padding(0)]) : inner
      let outer = Scene.aligning(Scene.box, .center, bounded, [content])
      let above = WrapperItem.node(
        .box, componentID: Scene.sibling, [.operation(.fillWidth), .operation(.weightHeight)])
      let column = WrapperItem.node(
        .column, componentID: Scene.container,
        [.operation(.fillWidth), .operation(.fillHeight)], [above, outer])
      return WrapperDocument(items: [column])
    }

    /// The child takes half of the width (`CompositionalMeasurePolicy.java:803-810`), in the middle
    /// of a box of 100 (`BoxLayout.java:221-242`) that the weight above pushes to the foot.
    @Test func aChildMeasuredAgainInABoxThatMovesIsWrittenOnce() throws {
      let player = try WrapperPlayer(nestedShare())
      try #require(player.viewCount(of: Scene.box) == 0)
      try #require(player.viewCount(of: Scene.secondBox) == 0)
      let child = try #require(player.views(of: [Scene.child])[Scene.child])
      let changes = FrameChanges(of: [child])
      let assignments = FrameAssignments(of: [child])
      let larger = CGSize(width: WrapperDocument.side * 3 / 2, height: WrapperDocument.side * 2)
      let expected = CGRect(x: 5, y: 180, width: 90, height: 20)

      player.resizeWithoutAFrame(larger)

      #expect(changes.count == 1)
      #expect(assignments.count == 1)
      #expect(player.frame(of: Scene.child) == expected)
      let opened = try WrapperPlayer(nestedShare(), openedAt: larger)
      #expect(opened.frame(of: Scene.child) == expected)
    }

    /// The box in the wrapper keeps its size, so AppKit does not lay it out. When it does, its child
    /// takes half of the new width.
    @Test func aBoxInAWrapperKnowsItsNewMeasurementInABoxThatMoves() throws {
      let player = try WrapperPlayer(nestedShare(inAWrapper: true))
      try #require(player.viewCount(of: Scene.box) == 0)
      let inner = try #require(player.views(of: [Scene.secondBox])[Scene.secondBox])

      player.resizeWithoutAFrame(
        CGSize(width: WrapperDocument.side * 3 / 2, height: WrapperDocument.side * 2))
      inner.needsLayout = true
      inner.layoutSubtreeIfNeeded()

      #expect(player.frame(of: Scene.child) == CGRect(x: 5, y: 180, width: 90, height: 20))
    }

    /// A box that a larger player moves and widens, around a FitBox that hides itself: its one
    /// alternative is twice as large as it is.
    private var hidingFitBox: WrapperDocument {
      let tooLarge = CGSize(width: Scene.childSize.width * 2, height: Scene.childSize.height * 2)
      let fitBox = WrapperItem.node(
        .fitBox, componentID: Scene.sibling, [Scene.size(Scene.childSize)],
        [Scene.painted(size: tooLarge)])
      let boxHeight = Float(Scene.boxSize.height)
      let box = Scene.aligning(
        Scene.box, .center, [.operation(.fillWidth), .operation(.height(boxHeight))], [fitBox])
      let above = WrapperItem.node(
        .box, componentID: Scene.secondBox, [.operation(.fillWidth), .operation(.weightHeight)])
      let column = WrapperItem.node(
        .column, componentID: Scene.container,
        [.operation(.fillWidth), .operation(.fillHeight)], [above, box])
      return WrapperDocument(items: [column])
    }

    @Test(arguments: WrapperScene.measureVersions)
    func aHiddenFitBoxInABoxThatMovesAndWidensChangesItsFrameOnce(measureVersion: Int) throws {
      var document = hidingFitBox
      document.measureVersion = measureVersion
      let player = try WrapperPlayer(document)
      try #require(player.viewCount(of: Scene.box) == 0)
      let fitBox = try #require(player.views(of: [Scene.sibling])[Scene.sibling])
      try #require(fitBox.isHidden)
      let changes = FrameChanges(of: [fitBox])
      let larger = CGSize(width: WrapperDocument.side * 3 / 2, height: WrapperDocument.side * 2)

      player.resizeWithoutAFrame(larger)

      #expect(changes.count == 1)
      let opened = try WrapperPlayer(document, openedAt: larger)
      let expected = try #require(opened.views(of: [Scene.sibling])[Scene.sibling])
      #expect(fitBox.frame == expected.frame)
    }

    @Test(arguments: WrapperScene.measureVersions)
    func aWiderPlayerWritesNoFrameOfAChildThatKeepsIt(measureVersion: Int) throws {
      var document = document
      document.measureVersion = measureVersion
      let player = try WrapperPlayer(document)
      let column = try #require(player.views(of: [Scene.container])[Scene.container])
      let children = player.views(of: childIDs)
      try #require(children.count == Self.boxCount)
      let assignments = FrameAssignments(of: Array(children.values))
      let wider = CGSize(width: WrapperDocument.side * 2, height: WrapperDocument.side)

      player.resizeWithoutAFrame(wider)

      #expect(column.frame.width == wider.width)
      #expect(assignments.count == 0)
    }
  }
#endif
