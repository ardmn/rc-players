#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  private typealias Scene = BoxScene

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

  /// A new size of the player does not place again what stands in a box that keeps its size.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxCostTests {
    private static let boxCount = 10
    private static let firstChild = 500

    private var childIDs: [Int] { (0..<Self.boxCount).map { Self.firstChild + $0 } }

    /// A column of boxes of a fixed size.
    private var document: WrapperDocument {
      let boxes = childIDs.enumerated().map { index, childID in
        Scene.aligning(
          Scene.firstNestedBox + index, .center, [Scene.size(Scene.boxSize)],
          [Scene.painted(childID)])
      }
      return WrapperDocument(items: [.node(.column, componentID: Scene.container, [], boxes)])
    }

    /// The tests below count nothing if AppKit does not report an equal frame.
    @Test func anEqualFrameIsCounted() {
      let view = NSView(frame: NSRect(origin: .zero, size: Scene.childSize))
      let assignments = FrameAssignments(of: [view])

      view.frame = NSRect(origin: .zero, size: Scene.childSize)

      #expect(assignments.count == 1)
    }

    @Test func aNewSizeOfThePlayerPlacesNoChildOfAnUnchangedBox() throws {
      let player = try WrapperPlayer(document)
      let children = player.views(of: childIDs)
      try #require(children.count == Self.boxCount)
      let assignments = FrameAssignments(of: Array(children.values))
      let wider = CGSize(width: WrapperDocument.side * 2, height: WrapperDocument.side)

      player.resizeWithoutAFrame(wider)

      #expect(assignments.count == 0)
    }
  }
#endif
