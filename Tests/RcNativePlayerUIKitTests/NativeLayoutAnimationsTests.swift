import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a host's containers place children through the size animations, beyond the oracles' single
/// box.
@MainActor @Suite struct NativeLayoutAnimationsTests {
  private static let narrowWidth: CGFloat = 50
  private static let wideWidth: CGFloat = 100
  /// A third width, below `narrowWidth`, so a change to it is not on the narrow-to-wide path.
  private static let narrowestWidth: CGFloat = 20
  private static let boxHeight: CGFloat = 10

  /// AndroidX measures children in the target size and paints the box at its animated bounds
  /// (Component.layout, RootLayoutComponent.layout), so a filling child moves with the box.
  @Test func aChildThatFillsAnAnimatingBoxAnimatesWithIt() throws {
    let tree = FillingChildTree()

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// The wrapper's parent places a structural wrapper's children; the box still animates its own.
  @Test func aChildThatFillsAnAnimatingBoxUnderAStructuralWrapperAnimatesWithIt() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A GONE child is not placed; shown again, it and its subtree appear at that frame's bounds, as
  /// AndroidX resets a subtree entering from gone (Component.java:1387-1405).
  @Test func aChildShownAgainAtAnotherSizeLandsAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    tree.container.layoutNode.visibility = NativeSwiftVisibility.gone
    tree.container.isHidden = true
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.container.layoutNode.visibility = NativeSwiftVisibility.visible
    tree.container.isHidden = false
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// AndroidX repaints only while a motion runs (CoreDocument.java:2468-2470).
  @Test func removingTheOnlyMovingChildStopsFrameDemandWhenItsMotionEnds() throws {
    let tree = FillingChildTree()
    let afterTheMotionSeconds = try #require(Self.oracleClockSeconds().last)
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    #expect(tree.layoutAnimations.needsNextFrame)

    tree.root.layoutChildren = []
    tree.layOut(at: afterTheMotionSeconds)

    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// AndroidX never animates a layout's content component (Component.java:780), even one placed
  /// on its own because it draws a background.
  @Test func aContentComponentShowsItsNewSizeAtOnce() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)
    tree.wrapper?.layoutNode.hasBackground = true
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: laterSeconds)

    #expect(tree.wrapper?.frame.width == Self.wideWidth)
  }

  /// A `CanvasContent` is an ordinary component in AndroidX, so it animates.
  @Test func aCanvasContentAnimatesItsNewSize() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)
    tree.wrapper?.layoutNode.hasBackground = true
    tree.wrapper?.layoutNode.isCanvasContent = true
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: laterSeconds)

    #expect(tree.wrapper?.frame.width == Self.narrowWidth)
    #expect(tree.layoutAnimations.needsNextFrame)
  }

  /// A host's own switch stays off when the session starts and reads Reduce Motion.
  @Test func animationsTheHostTurnedOffStayOffAfterStart() throws {
    let tree = FillingChildTree()
    tree.layoutAnimations.animationsEnabled = false
    tree.layoutAnimations.start(at: 0, framesFollow: true) { _ in }

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.dropFirst().allSatisfy { $0.container == Self.wideWidth }, "\(widths)")
  }

  @Test func underReduceMotionAChangeShowsAtOnce() throws {
    let tree = FillingChildTree(layoutAnimations: NativeLayoutAnimations(reducesMotion: { true }))
    tree.layoutAnimations.start(at: 0, framesFollow: true) { _ in }

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.dropFirst().allSatisfy { $0.container == Self.wideWidth }, "\(widths)")
  }

  /// Reduce Motion turned on mid-motion lands the running motion on the next frame, where a host
  /// switch lets it play on (AndroidX has no Reduce Motion; R40 accessibility exception).
  @Test func reduceMotionTurnedOnMidMotionLandsItOnTheNextFrame() throws {
    let reducesMotion = ReduceMotionSetting()
    let tree = FillingChildTree(
      layoutAnimations: NativeLayoutAnimations(reducesMotion: { reducesMotion.isOn }))
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layoutAnimations.start(at: 0, framesFollow: true) { _ in }
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)

    reducesMotion.isOn = true
    tree.layoutAnimations.followReduceMotion()
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// Setting the host switch re-reads Reduce Motion, so a host that only toggles its switch still
  /// lands running motions once Reduce Motion is on.
  @Test func settingTheHostSwitchRereadsReduceMotion() throws {
    let reducesMotion = ReduceMotionSetting()
    let tree = FillingChildTree(
      layoutAnimations: NativeLayoutAnimations(reducesMotion: { reducesMotion.isOn }))
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layoutAnimations.start(at: 0, framesFollow: true) { _ in }
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)

    reducesMotion.isOn = true
    tree.layoutAnimations.animationsEnabled = true
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// With animations off, a change mid-motion plays on to the old target; on the frame the motion
  /// ends, with nothing new written, its container is laid out again and shows the new bounds.
  /// AndroidX keeps the stale old target there until another layout (bug, Component.java:843-860).
  @Test func theFrameAMotionEndsOnShowsTheNewBoundsThroughItsContainersRelayout() throws {
    let tree = FillingChildTree()
    let clockSeconds = try Self.oracleClockSeconds()
    let endSeconds = try #require(clockSeconds.last)
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    tree.layoutAnimations.animationsEnabled = false
    tree.container.layoutNode.widthValue = Self.narrowestWidth
    tree.layOut(at: clockSeconds[1])
    let playingOn = tree.container.frame.width

    tree.layOutMarkedItems(at: endSeconds)

    #expect(playingOn > Self.narrowWidth && playingOn < Self.wideWidth)
    #expect(tree.container.frame.width == Self.narrowestWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// Without later frames no motion could finish, so the layout lands.
  @Test func aFrameNoOtherFrameFollowsShowsItsChangeAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layoutAnimations.beginFrame(at: laterSeconds, framesFollow: false)
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(tree.child.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A gone wrapper's children are shown again at once with it, as AndroidX resets the subtree
  /// of a component entering from gone (Component.java:1387-1405).
  @Test func aChildOfAWrapperShownAgainLandsAtOnce() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)
    let wrapper = try #require(tree.wrapper)
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    wrapper.layoutNode.visibility = NativeSwiftVisibility.gone
    wrapper.isHidden = true
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    wrapper.layoutNode.visibility = NativeSwiftVisibility.visible
    wrapper.isHidden = false
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A host lays out only dirty containers, so each frame asks the container of a moving item to
  /// place it again, as AndroidX re-applies every motion on each paint (CoreDocument.java:2468).
  @Test func aFrameMarksTheContainerOfAMovingItemForLayout() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)

    tree.layoutAnimations.beginFrame(at: laterSeconds)

    #expect(tree.root.needsLayout)
  }

  /// A change Android delivers as a configuration change recreates AndroidX's view, which lays out
  /// from scratch; the host lands it.
  @Test func aChangeOnTheFrameTheHostChangedItsLayoutShowsAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layoutAnimations.hostChangedLayout()
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A gone item is not placed, but still drops an earlier session's animations.
  @Test func placingWithoutAnimationsDropsAnEarlierSessionFromAGoneChild() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.root.layoutAnimations = nil
    tree.container.layoutNode.visibility = NativeSwiftVisibility.gone
    tree.container.isHidden = true
    tree.root.layoutCache.removeAll()

    tree.root.layOutTree(engine: NativeLayoutEngine())

    #expect(tree.container.layoutAnimations == nil)
    #expect(tree.container.laidOutFrame == nil)
  }

  /// A container without animations drops what an earlier session left on its children, so a
  /// view first placed through animations neither arranges its children in its old size nor
  /// places them through the old session.
  @Test func placingWithoutAnimationsDropsAnEarlierSessionsLayout() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.root.layoutAnimations = nil
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.container.layoutCache.removeAll()
    tree.root.layoutCache.removeAll()

    tree.root.layOutTree(engine: NativeLayoutEngine())

    #expect(tree.container.layoutAnimations == nil)
    #expect(tree.child.frame.width == Self.wideWidth)
  }

  /// The width oracle's clock: frames 100 ms apart over the default spec and past it.
  private static func oracleClockSeconds() throws -> [TimeInterval] {
    try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle).documentClockSeconds
  }

  /// Lays `tree` out on the width oracle's clock, its box narrow on the first frame and wide after;
  /// returns the box's and its child's width per frame.
  private static func containerAndChildWidthsWhileWidening(
    _ tree: FillingChildTree
  ) throws -> [(container: CGFloat, child: CGFloat)] {
    let clockSeconds = try oracleClockSeconds()
    return clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? narrowWidth : wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }
  }

  /// A Reduce Motion setting a test turns on and off.
  @MainActor private final class ReduceMotionSetting {
    var isOn = false
  }

  /// A root box holding a fixed-size box whose child fills it, directly or through a wrapper.
  @MainActor private final class FillingChildTree {
    let layoutAnimations: NativeLayoutAnimations
    let child: NativeSizeAnimationLayoutItem
    let container: NativeSizeAnimationLayoutItem
    let root: NativeSizeAnimationLayoutItem
    let wrapper: NativeSizeAnimationLayoutItem?

    private static let rootID = 1
    private static let containerID = 2
    private static let childID = 3
    private static let wrapperID = 4

    init(
      underStructuralWrapper: Bool = false,
      layoutAnimations: NativeLayoutAnimations = NativeLayoutAnimations(reducesMotion: { false })
    ) {
      self.layoutAnimations = layoutAnimations
      var childNode = NativeLayoutNode(kind: .box, componentID: Self.childID)
      childNode.widthType = NativeSwiftDimensionType.fill
      childNode.widthValue = 1
      childNode.heightType = NativeSwiftDimensionType.fill
      childNode.heightValue = 1
      var containerNode = NativeLayoutNode(kind: .box, componentID: Self.containerID)
      containerNode.widthType = NativeSwiftDimensionType.exact
      containerNode.widthValue = NativeLayoutAnimationsTests.narrowWidth
      containerNode.heightType = NativeSwiftDimensionType.exact
      containerNode.heightValue = NativeLayoutAnimationsTests.boxHeight
      child = NativeSizeAnimationLayoutItem(node: childNode)
      container = NativeSizeAnimationLayoutItem(node: containerNode, children: [child])
      wrapper =
        underStructuralWrapper
        ? NativeSizeAnimationLayoutItem(
          node: NativeLayoutNode(kind: .content, componentID: Self.wrapperID),
          children: [container])
        : nil
      root = NativeSizeAnimationLayoutItem(
        node: NativeLayoutNode(kind: .box, componentID: Self.rootID),
        children: [wrapper ?? container])
    }

    /// Starts a frame at `timeSeconds` and lays out only the items marked for layout, as a host
    /// lays out only dirty views.
    func layOutMarkedItems(at timeSeconds: TimeInterval) {
      layoutAnimations.beginFrame(at: timeSeconds)
      for item in [root, wrapper, container, child].compactMap({ $0 }) where item.needsLayout {
        item.layOutTree(engine: NativeLayoutEngine())
      }
    }

    /// Starts a frame at `timeSeconds` and lays the tree out in the oracle documents' size.
    func layOut(at timeSeconds: TimeInterval) {
      layoutAnimations.beginFrame(at: timeSeconds)
      root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      root.layoutAnimations = layoutAnimations
      for item in [root, wrapper, container, child].compactMap({ $0 }) {
        item.layoutCache.removeAll()
      }
      root.layOutTree(engine: NativeLayoutEngine())
    }
  }
}
