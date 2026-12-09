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

  /// The comparison itself: a laid-out bound that is not a number matches no oracle bound.
  @Test(arguments: [CGFloat.nan, .infinity, -.infinity])
  func aNonFiniteLaidOutWidthIsAMismatch(laidOutWidth: CGFloat) {
    let componentID = 1
    let expected = CGRect(x: 0, y: 0, width: 16, height: 16)
    var laidOut = expected
    laidOut.size.width = laidOutWidth

    let mismatches = sizeAnimationMismatches(
      expected: [[componentID: expected]], actual: [[componentID: laidOut]])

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
  /// motion on the write's own frame, in every oracle whose inputs all come while nothing animates.
  @Test(arguments: [
    sizeAnimationWidthOracle, OracleName.heightChange, OracleName.rowShift, OracleName.disabledSpec,
    OracleName.densityBetweenFrames,
  ])
  func everyIdleChangeStartsOnItsOwnFrame(oracleName: String) throws {
    try expectSizeAnimationRunsOneFrameAheadOfOracle(oracleName)
    try expectSizeAnimationRunsOneFrameAheadOfOracle(OracleName.animationsOff(oracleName))
  }

  /// Restarts from the width shown over a whole motion, where AndroidX keeps the old start time
  /// and jumps part way (AnimateMeasure.java:641-650@eea249910d72, `updateTarget`).
  @Test func aChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let restartOrigin = try Self.defaultMotionWidth(
      move: (from: Self.retargetStartWidth, to: Self.retargetFirstWidth),
      framesAfterItsStart: Self.framesFromFirstMoveToRetarget(in: OracleName.retarget))

    try expectRestarts(
      oracleName: OracleName.retarget,
      move: (from: restartOrigin, to: Self.retargetSecondWidth))
  }

  @Test func aDensityChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let restartOrigin = try Self.defaultMotionWidth(
      move: (from: Self.densityStartWidth, to: Self.densityFirstWidth),
      framesAfterItsStart: Self.framesFromFirstMoveToRetarget(in: OracleName.densityMidAnimation))

    try expectRestarts(
      oracleName: OracleName.densityMidAnimation,
      move: (from: restartOrigin, to: Self.densityFirstWidth * Self.densityAfterTheChange))
  }

  /// The last applied LayoutCompute with a bounds array decides; position ones apply after
  /// measure ones (LayoutComputeOperation.java:226-274@ef999e6c39ee, Component.java:779).
  @Test func aLastAppliedLayoutComputeTurningAnimationOffLandsAChangeUnderABox() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: true),
      ])

    let shown = tree.widthsShownAfterTheChildWidens()

    #expect(shown.atTheChange == LayoutComputeTree.wideWidth)
  }

  /// A position LayoutCompute, applied after a measure one that turned animation off, turns it
  /// back on (`setAllowsAnimation`, LayoutComputeOperation.java:273@ef999e6c39ee).
  @Test func aLastAppliedLayoutComputeTurningAnimationOnAnimatesAChangeUnderABox() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: true),
      ])

    let shown = tree.widthsShownAfterTheChildWidens()

    #expect(shown.atTheChange == LayoutComputeTree.narrowWidth)
    #expect(shown.afterTheMotion == LayoutComputeTree.wideWidth)
  }

  /// Only `BoxLayout` runs a child's LayoutComputes (BoxLayout.java:126-191@ef999e6c39ee, the only
  /// layout manager calling `applyComputedLayout`); under a Row the same child animates its change.
  @Test func aLayoutComputeUnderARowDoesNotStopAChangeAnimating() {
    let tree = LayoutComputeTree(
      container: .row,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: false),
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: true),
      ])

    let shown = tree.widthsShownAfterTheChildWidens()

    #expect(shown.atTheChange == LayoutComputeTree.narrowWidth)
    #expect(shown.afterTheMotion == LayoutComputeTree.wideWidth)
  }

  /// AndroidX skips a LayoutCompute without a bounds array (LayoutComputeOperation.java:226-229),
  /// so the one applied before it decides whether the change animates.
  @Test func aLayoutComputeWithoutABoundsArrayLeavesTheDecisionToTheOneBefore() {
    let tree = LayoutComputeTree(
      container: .box,
      childComputes: [
        Self.layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: false),
        Self.layoutCompute(
          NativeSwiftLayoutComputeType.measure, animatesChanges: true, hasBoundsArray: false),
      ])

    let shown = tree.widthsShownAfterTheChildWidens()

    #expect(shown.atTheChange == LayoutComputeTree.wideWidth)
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
  /// first move.
  private static func defaultMotionWidth(
    move: (from: CGFloat, to: CGFloat), framesAfterItsStart frames: Int
  ) throws -> CGFloat {
    let curve = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let curveWidth = curve.widths[min(frames, curve.widths.count - 1)]
    let progress = (curveWidth - curve.origin) / (curve.target - curve.origin)
    return move.from + progress * (move.to - move.from)
  }

  /// Oracle frames from the start of `oracleName`'s first move to `retargetFrame`.
  private static func framesFromFirstMoveToRetarget(in oracleName: String) throws -> Int {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)
    return retargetFrame - (try #require(oracle.firstMotionStartFrame))
  }

  /// The frame `width-retarget` and `density-mid` change their target on, mid-animation.
  private static let retargetFrame = 4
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

  /// The reference layout manager a container runs, by the component kind the decoder names it
  /// (NativeSwiftDocumentDecoder.swift `componentKind`).
  enum ContainerKind: String {
    case box = "BoxLayout"
    case row = "RowLayout"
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
    containerNode.componentKind = kind.rawValue
    child = NativeSizeAnimationLayoutItem(node: childNode)
    container = NativeSizeAnimationLayoutItem(node: containerNode, children: [child])
  }

  /// Lays the child out narrow, widens it, and returns the width it shows at that time (narrow
  /// while a motion starts, wide once landed) and a whole default motion later.
  func widthsShownAfterTheChildWidens() -> (atTheChange: CGFloat, afterTheMotion: CGFloat) {
    layOut(atSeconds: 0)
    child.layoutNode.widthValue = Self.wideWidth
    layOut(atSeconds: 0)
    let atTheChange = child.frame.width
    layOut(atSeconds: SizeAnimationFrameClock.defaultMotionSeconds)
    return (atTheChange, child.frame.width)
  }

  private func layOut(atSeconds seconds: TimeInterval) {
    layoutAnimations.beginFrame(at: seconds)
    container.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
    container.layoutAnimations = layoutAnimations
    for item in [container, child] { item.layoutCache.removeAll() }
    container.layOutTree(engine: NativeLayoutEngine())
  }
}
