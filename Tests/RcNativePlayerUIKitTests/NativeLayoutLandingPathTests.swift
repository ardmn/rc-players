import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A host's own layout change lands without reading the motion input; Reduce Motion lands the same
/// change through it. Both show the same frames and leave the same state for later motions.
@MainActor @Suite struct NativeLayoutLandingPathTests {
  private static let narrowWidth: CGFloat = 50
  private static let wideWidth: CGFloat = 80
  private static let boxHeight: CGFloat = 10

  /// How a host lands a layout change at once.
  enum Landing: CaseIterable {
    /// `NativeLayoutAnimations.hostChangedLayout()`: the host changed its size or text size.
    case hostChange
    /// The system's Reduce Motion setting.
    case reduceMotion
  }

  /// What a host shows of a tree after one frame.
  struct ShownFrame: Equatable {
    let frames: [Int: CGRect]
    let hiddenIDs: Set<Int>
    let asksForFrames: Bool
  }

  @Test func aFirstPlacementLandsTheSameWay() throws {
    let shown = try Self.framesThroughEachLanding { tree, landing in
      [tree.land(at: 0, by: landing)]
    }

    #expect(shown[.hostChange] == shown[.reduceMotion])
  }

  @Test func aMotionAfterALandingStartsFromTheSameState() throws {
    let laterSeconds = try Self.oracleClockSeconds().dropFirst()
    let landingSeconds = try #require(laterSeconds.first)

    let shown = try Self.framesThroughEachLanding { tree, landing in
      tree.layOut(at: 0)
      tree.container.layoutNode.widthValue = Self.wideWidth
      let landed = tree.land(at: landingSeconds, by: landing)
      tree.container.layoutNode.widthValue = Self.narrowWidth
      return [landed] + laterSeconds.dropFirst().map { tree.layOut(at: $0) }
    }

    #expect(shown[.hostChange] == shown[.reduceMotion])
    let moving = shown[.hostChange]?.contains { frame in
      frame.frames[Tree.containerID].map {
        $0.width > Self.narrowWidth && $0.width < Self.wideWidth
      }
        == true
    }
    #expect(moving == true, "the retarget never moved: the comparison proves nothing")
  }

  @Test func aGoneSiblingLandsAndShowsAgainTheSameWay() throws {
    let laterSeconds = try Self.oracleClockSeconds().dropFirst()
    let landingSeconds = try #require(laterSeconds.first)

    let shown = try Self.framesThroughEachLanding { tree, landing in
      tree.layOut(at: 0)
      tree.setSiblingGone(true)
      tree.container.layoutNode.widthValue = Self.wideWidth
      let landed = tree.land(at: landingSeconds, by: landing)
      tree.setSiblingGone(false)
      tree.sibling.layoutNode.widthValue = Self.wideWidth
      return [landed] + laterSeconds.dropFirst().map { tree.layOut(at: $0) }
    }

    #expect(shown[.hostChange] == shown[.reduceMotion])
  }

  /// A FitBox places only the alternative that fits, so the walk over its covered items runs.
  @Test func aFitBoxAlternativeLandsTheSameWay() throws {
    let laterSeconds = try Self.oracleClockSeconds().dropFirst()
    let landingSeconds = try #require(laterSeconds.first)

    let shown = try Self.framesThroughEachLanding(fitBox: true) { tree, landing in
      tree.layOut(at: 0)
      tree.container.layoutNode.widthValue = Self.narrowWidth
      let landed = tree.land(at: landingSeconds, by: landing)
      tree.container.layoutNode.widthValue = Self.wideWidth
      return [landed] + laterSeconds.dropFirst().map { tree.layOut(at: $0) }
    }

    #expect(shown[.hostChange] == shown[.reduceMotion])
    let alternatives = shown[.hostChange]?.first?.hiddenIDs
    #expect(alternatives == [Tree.childID], "the narrow box shows the narrow alternative")
  }

  /// Runs `scenario` on a fresh tree for each landing and returns what each showed.
  private static func framesThroughEachLanding(
    fitBox: Bool = false, _ scenario: (Tree, Landing) throws -> [ShownFrame]
  ) throws -> [Landing: [ShownFrame]] {
    try Dictionary(
      uniqueKeysWithValues: Landing.allCases.map { landing in
        (landing, try scenario(Tree(fitBox: fitBox), landing))
      })
  }

  /// The width oracle's clock: frames 100 ms apart over the default spec and past it.
  private static func oracleClockSeconds() throws -> [TimeInterval] {
    try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle).documentClockSeconds
  }

  /// A root holding a fixed-height container and a sibling box. The container holds a filling
  /// child, or as a FitBox a wide and a narrow alternative.
  @MainActor final class Tree {
    static let rootID = 1
    static let containerID = 2
    static let childID = 3
    static let siblingID = 4
    static let narrowAlternativeID = 5

    private var reducesMotion = false
    private(set) lazy var layoutAnimations = NativeLayoutAnimations(
      reducesMotion: { [unowned self] in self.reducesMotion }, systemSeconds: { 0 })
    private var asksForFrames = false
    let root: NativeSizeAnimationLayoutItem
    let container: NativeSizeAnimationLayoutItem
    let sibling: NativeSizeAnimationLayoutItem

    init(fitBox: Bool) {
      var containerNode = Self.box(Self.containerID, width: NativeLayoutLandingPathTests.wideWidth)
      let children: [NativeSizeAnimationLayoutItem]
      if fitBox {
        containerNode.componentKind = "FitBoxLayout"
        children = [
          NativeSizeAnimationLayoutItem(
            node: Self.box(Self.childID, width: NativeLayoutLandingPathTests.wideWidth)),
          NativeSizeAnimationLayoutItem(
            node: Self.box(
              Self.narrowAlternativeID, width: NativeLayoutLandingPathTests.narrowWidth)),
        ]
      } else {
        var childNode = NativeLayoutNode(kind: .box, componentID: Self.childID)
        childNode.widthType = NativeSwiftDimensionType.fill
        childNode.widthValue = 1
        childNode.heightType = NativeSwiftDimensionType.fill
        childNode.heightValue = 1
        children = [NativeSizeAnimationLayoutItem(node: childNode)]
      }
      container = NativeSizeAnimationLayoutItem(node: containerNode, children: children)
      sibling = NativeSizeAnimationLayoutItem(
        node: Self.box(Self.siblingID, width: NativeLayoutLandingPathTests.narrowWidth))
      root = NativeSizeAnimationLayoutItem(
        node: NativeLayoutNode(kind: .column, componentID: Self.rootID),
        children: [container, sibling])
    }

    /// Lands this frame's layout at once by `landing`, then shows it.
    func land(at timeSeconds: TimeInterval, by landing: Landing) -> ShownFrame {
      switch landing {
      case .hostChange:
        layoutAnimations.hostChangedLayout()
        return layOut(at: timeSeconds)
      case .reduceMotion:
        reducesMotion = true
        defer { reducesMotion = false }
        return layOut(at: timeSeconds)
      }
    }

    /// Starts a frame at `timeSeconds` as a host does, lays the tree out and returns what it shows.
    @discardableResult func layOut(at timeSeconds: TimeInterval) -> ShownFrame {
      layoutAnimations.start(at: timeSeconds, framesFollow: true) { [unowned self] demand in
        self.asksForFrames = demand
      }
      root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      root.layoutAnimations = layoutAnimations
      forEachItem { $0.layoutCache.removeAll() }
      root.layOutTree(engine: NativeLayoutEngine())
      var frames: [Int: CGRect] = [:]
      var hiddenIDs: Set<Int> = []
      forEachItem { item in
        frames[item.layoutNode.componentID] = item.frame
        if item.isHidden { hiddenIDs.insert(item.layoutNode.componentID) }
      }
      return ShownFrame(frames: frames, hiddenIDs: hiddenIDs, asksForFrames: asksForFrames)
    }

    /// Makes the sibling GONE or visible again, as a host's view update does.
    func setSiblingGone(_ isGone: Bool) {
      sibling.layoutNode.visibility =
        isGone ? NativeSwiftVisibility.gone : NativeSwiftVisibility.visible
      sibling.isHidden = isGone
    }

    private func forEachItem(_ body: (NativeSizeAnimationLayoutItem) -> Void) {
      var pending = [root]
      while let item = pending.popLast() {
        body(item)
        pending += item.layoutChildren
      }
    }

    private static func box(_ componentID: Int, width: CGFloat) -> NativeLayoutNode {
      var node = NativeLayoutNode(kind: .box, componentID: componentID)
      node.widthType = NativeSwiftDimensionType.exact
      node.widthValue = width
      node.heightType = NativeSwiftDimensionType.exact
      node.heightValue = NativeLayoutLandingPathTests.boxHeight
      return node
    }
  }
}
