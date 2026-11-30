import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a host's containers place their children through the size animations, beyond the AndroidX
/// oracles' single box: what a container arranges its children in, and what is never animated.
@MainActor @Suite struct NativeLayoutAnimationsTests {
  private static let narrowWidth: CGFloat = 50
  private static let wideWidth: CGFloat = 100
  private static let boxHeight: CGFloat = 10

  /// AndroidX measures a component's children in its target size and only moves and paints it at
  /// its animated bounds (Component.layout, RootLayoutComponent.layout), so a child that fills an
  /// animating box animates with it, frame for frame, instead of trailing it.
  @Test func aChildThatFillsAnAnimatingBoxAnimatesWithIt() throws {
    let tree = FillingChildTree()
    let clockSeconds = try Self.oracleClockSeconds()

    let widths = clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? Self.narrowWidth : Self.wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A structural wrapper's children are placed by the wrapper's parent, so a box under one still
  /// arranges its own children through the animations.
  @Test func aChildThatFillsAnAnimatingBoxUnderAStructuralWrapperAnimatesWithIt() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)
    let clockSeconds = try Self.oracleClockSeconds()

    let widths = clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? Self.narrowWidth : Self.wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A GONE child is not placed; shown again, it appears where it is laid out on that frame, as
  /// its visibility does.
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

  /// AndroidX lays a text with a line or tab break out as lines (TextLayout.java:519-527), which
  /// a visible overflow leaves unclipped however wide its run is.
  @Test func aRunWithALineBreakIsNotPaintedAsOneRun() {
    let run = NativeTextRun(
      text: "MMMM\nMMMM", maximumLines: 1, width: Self.wideWidth, ascent: Self.textAscent)

    #expect(!run.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: Self.wideWidth))
  }

  /// AndroidX wraps a text allowed several lines when its run's right edge less its top, its
  /// width plus ascent, passes the laid-out width (TextLayout.java:532), so a run that fits by
  /// width alone still lays out as lines; one allowed a single line stays one run.
  @Test func aRunWhoseWidthPlusAscentPassesTheBoxWrapsOnlyWhenAllowedSeveralLines() {
    let widthLeavingLessThanTheAscent = Self.wideWidth - Self.textAscent / 2
    func run(maximumLines: Int) -> NativeTextRun {
      NativeTextRun(
        text: "MMMM", maximumLines: maximumLines, width: widthLeavingLessThanTheAscent,
        ascent: Self.textAscent)
    }

    let severalLines = run(maximumLines: 2)
    let oneLine = run(maximumLines: 1)

    #expect(!severalLines.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: Self.wideWidth))
    #expect(oneLine.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: Self.wideWidth))
    #expect(!oneLine.paintsAsOneRun(widerThan: Self.wideWidth, laidOutIn: Self.wideWidth))
  }

  /// Any font ascent smaller than `wideWidth`.
  private static let textAscent: CGFloat = 12

  /// The width oracle's clock: frames 100 ms apart over the default spec and past it.
  private static func oracleClockSeconds() throws -> [TimeInterval] {
    try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle).documentClockSeconds
  }

  /// A root (a box here) holding a fixed-height box whose child fills it, directly or through a
  /// structural content wrapper.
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
