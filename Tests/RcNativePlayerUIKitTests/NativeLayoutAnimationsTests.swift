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

  /// A GONE child is not placed; shown again, it appears at that frame's bounds with its visibility.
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

  @Test func removingTheOnlyMovingChildStopsFrameDemand() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    #expect(tree.layoutAnimations.needsNextFrame)

    tree.root.layoutChildren = []
    tree.layOut(at: 0)
    tree.layOut(at: 0)

    #expect(!tree.layoutAnimations.needsNextFrame)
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

  /// A root box holding a fixed-size box whose child fills it, directly or through a wrapper.
  @MainActor private final class FillingChildTree {
    let layoutAnimations = NativeLayoutAnimations()
    let child: NativeSizeAnimationLayoutItem
    let container: NativeSizeAnimationLayoutItem
    let root: NativeSizeAnimationLayoutItem
    private let wrapper: NativeSizeAnimationLayoutItem?

    private static let rootID = 1
    private static let containerID = 2
    private static let childID = 3
    private static let wrapperID = 4

    init(underStructuralWrapper: Bool = false) {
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
