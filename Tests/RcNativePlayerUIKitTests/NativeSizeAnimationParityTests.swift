import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Plays AndroidX `AnimateMeasure` oracles of single changes and compares every frame; the fixtures
/// are shared with the reference player's tests.
@MainActor @Suite struct NativeSizeAnimationParityTests {
  private typealias OracleName = SizeAnimationOracleName

  @Test func aWidthChangeAnimatesOverTheDefaultSpec() throws {
    try expectSizeAnimationMatchesOracle(sizeAnimationWidthOracle)
  }

  /// The comparison itself: a player that stops before the oracle's last frame does not match.
  @Test func fewerFramesThanTheOracleAreAMismatch() throws {
    let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
    let laidOut = try playSizeAnimationOracle(oracle)

    let mismatches = sizeAnimationMismatches(
      expected: oracle.expectedBounds, actual: Array(laidOut.dropLast()))

    #expect(mismatches.count == 1, "\(mismatches)")
  }

  @Test func aHeightChangeAnimates() throws {
    try expectSizeAnimationMatchesOracle(OracleName.heightChange)
  }

  @Test func aSiblingMovedByTheChangeAnimatesItsPosition() throws {
    try expectSizeAnimationMatchesOracle(OracleName.rowShift)
  }

  @Test func aDisabledSpecLandsWithoutAnimating() throws {
    try expectSizeAnimationMatchesOracle(OracleName.disabledSpec)
  }

  /// AndroidX shows an idle write a frame late; this player, as the reference player, starts its
  /// motion on the write's own frame. Every oracle whose inputs all come while nothing animates,
  /// on an even clock.
  @Test(arguments: [
    sizeAnimationWidthOracle, OracleName.heightChange, OracleName.rowShift, OracleName.disabledSpec,
    OracleName.densityBetweenFrames,
  ])
  func everyIdleChangeStartsOnItsOwnFrame(oracleName: String) throws {
    try expectSizeAnimationRunsOneFrameAheadOfOracle(oracleName)
    try expectSizeAnimationRunsOneFrameAheadOfOracle(OracleName.animationsOff(oracleName))
  }

  /// Restarts from the width shown then over the whole motion: CL 4474075's fix of AndroidX bug
  /// D42. The oracle keeps the start time and jumps part way.
  @Test func aChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let restartOrigin = try Self.defaultMotionWidth(
      move: (from: Self.retargetStartWidth, to: Self.retargetFirstWidth),
      framesAfterItsStart: Self.framesFromFirstMoveToRetarget)

    try expectRestarts(
      oracleName: OracleName.retarget,
      move: (from: restartOrigin, to: Self.retargetSecondWidth))
  }

  @Test func aDensityChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let restartOrigin = try Self.defaultMotionWidth(
      move: (from: Self.densityStartWidth, to: Self.densityFirstWidth),
      framesAfterItsStart: Self.framesFromFirstMoveToRetarget)

    try expectRestarts(
      oracleName: OracleName.densityMidAnimation,
      move: (from: restartOrigin, to: Self.densityFirstWidth * Self.densityAfterTheChange))
  }

  /// A child's position LayoutCompute is applied after its measure ones, so the last one with a
  /// bounds array decides: one that turns animation off makes the change land under a Box
  /// (LayoutComputeOperation.java:226-274@4cd983e99fe1, Component.java:779).
  @Test func aLastAppliedLayoutComputeTurningAnimationOffLandsAChangeUnderABox() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: true),
      ])

    let shownWidth = tree.widthShownAfterTheChildWidens()

    #expect(shownWidth == LayoutComputeTree.wideWidth)
  }

  /// The position LayoutCompute, applied last, calls `setAllowsAnimation(isAnimating())` after a
  /// measure one turned animation off, so the change animates
  /// (LayoutComputeOperation.java:273@4cd983e99fe1).
  @Test func aLastAppliedLayoutComputeTurningAnimationOnAnimatesAChangeUnderABox() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: true),
      ])

    let shownWidth = tree.widthShownAfterTheChildWidens()

    #expect(shownWidth == LayoutComputeTree.narrowWidth)
  }

  /// Only `BoxLayout` runs a child's LayoutComputes (BoxLayout.java:126-191@4cd983e99fe1, the only
  /// layout manager calling `applyComputedLayout`); under a Row the same child animates its change.
  @Test func aLayoutComputeUnderARowDoesNotStopAChangeAnimating() {
    let tree = LayoutComputeTree(
      container: .row,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: true),
      ])

    let shownWidth = tree.widthShownAfterTheChildWidens()

    #expect(shownWidth == LayoutComputeTree.narrowWidth)
  }

  /// AndroidX skips a LayoutCompute without a bounds array (LayoutComputeOperation.java:226-229), so
  /// the one applied before it decides whether the change animates.
  @Test func aLayoutComputeWithoutABoundsArrayLeavesTheDecisionToTheOneBefore() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: false),
        Self.layoutCompute(
          NativeSwiftLayoutComputeType.measure, animatesChanges: true, hasBoundsArray: false),
      ])

    let shownWidth = tree.widthShownAfterTheChildWidens()

    #expect(shownWidth == LayoutComputeTree.wideWidth)
  }

  /// A LayoutCompute of `computeType` that leaves the bounds as they are, its bounds array seeded
  /// as a dynamic list unless `hasBoundsArray` is false.
  private static func layoutCompute(
    _ computeType: Int, animatesChanges: Bool, hasBoundsArray: Bool = true
  ) -> NativeSwiftLayoutComputeSnapshot {
    // Any list id: the computation seeds only this one.
    let boundsListID = 1
    return NativeSwiftLayoutComputeSnapshot(
      type: computeType, boundsID: boundsListID, animateChanges: animatesChanges, steps: [],
      dynamicListIDs: hasBoundsArray ? [boundsListID] : [], lists: [:], values: [:])
  }

  /// Plays `oracleName`: the oracle's frames before `retargetFrame`, then the component's width
  /// moving over the default motion as `move`.
  private func expectRestarts(
    oracleName: String, move: (from: CGFloat, to: CGFloat),
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)
    let componentID = try #require(oracle.expectedBounds.first?.keys.first)
    let restartIndex = Self.retargetFrame - 1
    let beforeTheRestart = Array(oracle.expectedBounds[..<restartIndex])
    let fromTheRestart = try oracle.expectedBounds[restartIndex...].indices.map { index in
      var bounds = try #require(oracle.expectedBounds[index][componentID])
      bounds.size.width = try Self.defaultMotionWidth(
        move: move, framesAfterItsStart: index - restartIndex)
      return [componentID: bounds]
    }

    let laidOut = try playSizeAnimationOracle(oracle)

    #expect(
      sizeAnimationMismatches(
        expected: beforeTheRestart, actual: Array(laidOut.prefix(restartIndex)))
        == [], "\(oracleName)", sourceLocation: sourceLocation)
    #expect(
      sizeAnimationMismatches(
        expected: fromTheRestart, actual: Array(laidOut.dropFirst(restartIndex)),
        tolerance: Self.restartTolerance) == [], "\(oracleName)", sourceLocation: sourceLocation)
  }

  /// The width `move` shows `frames` oracle steps after it starts, eased as `width-step100`'s
  /// 0 -> 16 move.
  private static func defaultMotionWidth(
    move: (from: CGFloat, to: CGFloat), framesAfterItsStart frames: Int
  ) throws -> CGFloat {
    let curve = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
    let componentID = try #require(curve.expectedBounds.first?.keys.first)
    let curveFrame = min(widthOracleMoveStartIndex + frames, widthOracleMoveEndIndex)
    let curveWidth = try #require(curve.expectedBounds[curveFrame][componentID]).width
    let progress = curveWidth / widthOracleMoveWidth
    return move.from + progress * (move.to - move.from)
  }

  /// The frame `width-retarget` and `density-mid` change their target on, mid-animation.
  private static let retargetFrame = 4
  /// The frame their first move starts on: AndroidX lays the idle write before frame 2 out on 3.
  private static let firstMoveStartFrame = 3
  private static let framesFromFirstMoveToRetarget = retargetFrame - firstMoveStartFrame
  /// `width-retarget`'s widths: before the writes, after frame 2's, after frame 4's.
  private static let retargetStartWidth: CGFloat = 0
  private static let retargetFirstWidth: CGFloat = 16
  private static let retargetSecondWidth: CGFloat = 100
  /// `density-mid`'s widths before and after its write, and its density from frame 4.
  private static let densityStartWidth: CGFloat = 10
  private static let densityFirstWidth: CGFloat = 30
  private static let densityAfterTheChange: CGFloat = 2
  /// The oracle curve's 0.005 px rounding over 16 px, scaled to a move of up to 93 px: < 0.03 px.
  private static let restartTolerance: CGFloat = 0.05
  /// `width-step100`'s move: 0 -> 16 from frame 3 (index 2), landed by frame 6 (index 5).
  private static let widthOracleMoveStartIndex = 2
  private static let widthOracleMoveEndIndex = 5
  private static let widthOracleMoveWidth: CGFloat = 16
}

/// A Box or Row container holding one child with LayoutComputes, laid out through the size
/// animations on a still clock.
@MainActor private final class LayoutComputeTree {
  static let narrowWidth: CGFloat = 50
  static let wideWidth: CGFloat = 100
  private static let childHeight: CGFloat = 10
  private static let containerID = 1
  private static let childID = 2

  private let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
  private let container: NativeSizeAnimationLayoutItem
  private let child: NativeSizeAnimationLayoutItem

  /// The reference layout manager a container of `kind` runs.
  enum ContainerKind {
    case box
    case row
  }

  init(container kind: ContainerKind, childComputes: [NativeSwiftLayoutComputeSnapshot]) {
    var childNode = NativeLayoutNode(
      kind: .box, componentID: Self.childID, layoutComputes: childComputes)
    childNode.widthType = NativeSwiftDimensionType.exact
    childNode.widthValue = Self.narrowWidth
    childNode.heightType = NativeSwiftDimensionType.exact
    childNode.heightValue = Self.childHeight
    var containerNode = NativeLayoutNode(
      kind: kind == .box ? .box : .row, componentID: Self.containerID)
    containerNode.componentKind = kind == .box ? "BoxLayout" : "RowLayout"
    child = NativeSizeAnimationLayoutItem(node: childNode)
    container = NativeSizeAnimationLayoutItem(node: containerNode, children: [child])
  }

  /// Lays the child out narrow, widens it and lays it out again at the same time; returns the
  /// width it shows then: narrow while a motion starts, wide when the change lands.
  func widthShownAfterTheChildWidens() -> CGFloat {
    layOut()
    child.layoutNode.widthValue = Self.wideWidth
    layOut()
    return child.frame.width
  }

  private func layOut() {
    layoutAnimations.beginFrame(at: 0)
    container.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
    container.layoutAnimations = layoutAnimations
    for item in [container, child] { item.layoutCache.removeAll() }
    container.layOutTree(engine: NativeLayoutEngine())
  }
}
