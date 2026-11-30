import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Each test plays one AndroidX `AnimateMeasure` oracle and compares every frame; the fixtures are
/// shared with the Kotlin player's tests.
@MainActor @Suite struct NativeSizeAnimationParityTests {
  @Test func aWidthChangeAnimatesOverTheDefaultSpec() throws {
    try expectMatchesOracle(sizeAnimationWidthOracle)
  }

  @Test func aHeightChangeAnimates() throws {
    try expectMatchesOracle(OracleName.heightChange)
  }

  @Test func aSiblingMovedByTheChangeAnimatesItsPosition() throws {
    try expectMatchesOracle(OracleName.rowShift)
  }

  @Test func aDisabledSpecLandsWithoutAnimating() throws {
    try expectMatchesOracle(OracleName.disabledSpec)
  }

  /// AndroidX shows a write made while nothing animates a frame late (the harness's
  /// `writesWhileIdleLandAFrameLate`); this player starts its motion on the write's own frame, as
  /// the Kotlin player does, so it runs one frame ahead of the oracle.
  @Test func aHostWriteStartsItsMotionOnItsOwnFrame() throws {
    try expectRunsOneFrameAheadOfTheOracle(sizeAnimationWidthOracle)
  }

  /// With animations off a write shows on its own frame, one frame ahead of AndroidX.
  @Test func withAnimationsOffAHostWriteShowsOnItsOwnFrame() throws {
    try expectRunsOneFrameAheadOfTheOracle(sizeAnimationWidthOracle + Self.animationsOffSuffix)
  }

  /// Every oracle whose writes and density changes all come while nothing animates, on an even
  /// clock, played with each on its own frame: this player then runs one frame ahead of AndroidX.
  @Test(arguments: [
    sizeAnimationWidthOracle, OracleName.heightChange, OracleName.rowShift, OracleName.disabledSpec,
    OracleName.densityBetweenFrames,
  ])
  func everyIdleChangeStartsOnItsOwnFrame(oracleName: String) throws {
    try expectRunsOneFrameAheadOfTheOracle(oracleName)
    try expectRunsOneFrameAheadOfTheOracle(oracleName + Self.animationsOffSuffix)
  }

  /// A write mid-animation restarts from the width shown then, over the whole default motion: CL
  /// 4474075's fix of AndroidX bug D42. The oracle keeps the start time and jumps part way.
  @Test func aChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let firstMove = (from: Self.retargetStartWidth, to: Self.retargetFirstWidth)
    let restartOrigin = try Self.defaultMotionWidth(
      firstMove, framesAfterItsStart: Self.retargetFrame - Self.retargetFirstMoveStartFrame)

    try expectRestarts(
      OracleName.retarget, atFrame: Self.retargetFrame,
      move: (from: restartOrigin, to: Self.retargetSecondWidth))
  }

  /// A density change mid-animation restarts the same way, from the width shown then.
  @Test func aDensityChangeMidAnimationRestartsFromTheBoundsItShows() throws {
    let firstMove = (from: Self.densityStartWidth, to: Self.densityFirstWidth)
    let restartOrigin = try Self.defaultMotionWidth(
      firstMove, framesAfterItsStart: Self.retargetFrame - Self.retargetFirstMoveStartFrame)

    try expectRestarts(
      OracleName.densityMidAnimation, atFrame: Self.retargetFrame,
      move: (from: restartOrigin, to: Self.densityFirstWidth * Self.densityAfterTheChange))
  }

  /// The frame `width-retarget` and `density-mid` change their target on, mid-animation.
  private static let retargetFrame = 4
  /// The frame their first move starts on: AndroidX lays the idle write before frame 2 out on 3.
  private static let retargetFirstMoveStartFrame = 3
  /// `width-retarget`'s widths: before the writes, its first write (frame 2), its second (frame 4).
  private static let retargetStartWidth: CGFloat = 0
  private static let retargetFirstWidth: CGFloat = 16
  private static let retargetSecondWidth: CGFloat = 100
  /// `density-mid`'s widths before and after its write, and its density from frame 4.
  private static let densityStartWidth: CGFloat = 10
  private static let densityFirstWidth: CGFloat = 30
  private static let densityAfterTheChange: CGFloat = 2
  /// A width computed from the oracle's two-decimal curve carries its rounding scaled by the move:
  /// 0.005 px over 16 px, times a move up to 93 px, is under 0.03 px.
  private static let restartTolerance: CGFloat = 0.05

  @Test func aFrozenDocumentClockHoldsAWidthChangeAtItsOrigin() throws {
    try expectMatchesOracle(OracleName.frozenWidthChange)
  }

  @Test func aFrozenDocumentClockHoldsAHeightChangeAtItsOrigin() throws {
    try expectMatchesOracle(OracleName.frozenHeightChange)
  }

  @Test func aFrozenDocumentClockHoldsAMovedSiblingAtItsOrigin() throws {
    try expectMatchesOracle(OracleName.frozenRowShift)
  }

  @Test func aFrozenDocumentClockHoldsARetargetedChangeAtItsOrigin() throws {
    try expectMatchesOracle(OracleName.frozenRetarget)
  }

  @Test func aFrozenDocumentClockHoldsADisabledChangeAtItsOrigin() throws {
    try expectMatchesOracle(OracleName.frozenDisabledSpec)
  }

  @Test func aHostClockThatIsNotANumberHoldsEveryChangeLikeAFrozenClock() throws {
    let frozen = try NativeSizeAnimationOracle.load(OracleName.frozenWidthChange)

    let laidOut = try playSizeAnimationOracle(
      NativeSizeAnimationOracle.load(sizeAnimationWidthOracle),
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { _, _ in .nan }))

    #expect(sizeAnimationMismatches(expected: frozen.expectedBounds, actual: laidOut) == [])
  }

  @Test func aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne() throws {
    let oracle = try NativeSizeAnimationOracle.load(OracleName.rowShift)

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { frame, clockSeconds in
        frame < Self.numericClockFrame ? .nan : clockSeconds
      }))

    // The move starts on the first frame with a time, so it runs that many frames late.
    let framesLate = Self.numericClockFrame - Self.rowShiftMoveStartFrame
    let expected = Self.delayed(oracle.expectedBounds, byFrames: framesLate)

    #expect(sizeAnimationMismatches(expected: expected, actual: laidOut) == [])
  }

  @Test func theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() throws {
    let frozenClock = try NativeSizeAnimationOracle.load(OracleName.frozenWidthChange)

    let laidOut = try playSizeAnimationOracle(
      frozenClock,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { _, _ in Self.largestHostClockSeconds }))

    #expect(sizeAnimationMismatches(expected: frozenClock.expectedBounds, actual: laidOut) == [])
  }

  @Test func theLargestHostClockMidAnimationLandsInOneFrame() throws {
    let oracle = try NativeSizeAnimationOracle.load(OracleName.clockJumpMidAnimation)

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { frame, clockSeconds in
        frame < Self.clockJumpFrame ? clockSeconds : Self.largestHostClockSeconds
      }))

    #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [])
  }

  /// `frames` shown `frameCount` frames late: the first frame holds until the rest catch up.
  private static func delayed(_ frames: [ComponentBounds], byFrames frameCount: Int)
    -> [ComponentBounds]
  {
    frames.indices.map { frame in frames[max(frame - frameCount, frames.startIndex)] }
  }

  /// One frame's bounds by component id, as an oracle row holds them.
  private typealias ComponentBounds = [Int: CGRect]

  /// The frame `row-shift-step100`'s move starts on: the harness hands its write over on frame 3.
  private static let rowShiftMoveStartFrame = 3
  /// Mid-way through `row-shift-step100`'s move: the first frame the host clock is a number.
  private static let numericClockFrame = 5
  /// The frame `clock-jump-mid-clock`'s clock jumps past the end of its move.
  private static let clockJumpFrame = 5
  /// The largest time a host clock can read, as the Kotlin test's: `Float.greatestFiniteMagnitude`
  /// seconds.
  private static let largestHostClockSeconds = TimeInterval(Float.greatestFiniteMagnitude)

  @Test func theClockGoingBackMidAnimationSnapsToTheOriginAndReplays() throws {
    try expectMatchesOracle(OracleName.clockBackMidAnimation)
  }

  @Test func aChangeAfterTheClockWentBackAnimatesOnTheNewClock() throws {
    try expectMatchesOracle(OracleName.clockBackAfterTheEnd)
  }

  @Test func theClockJumpingPastTheEndMidAnimationLandsInOneFrame() throws {
    try expectMatchesOracle(OracleName.clockJumpMidAnimation)
  }

  @Test func theClockJumpingWhileIdleChangesNothing() throws {
    try expectMatchesOracle(OracleName.clockJumpWhileIdle)
  }

  // The density tests check the animator alone through `setHostDensity`: both shipped hosts land
  // their own density change at once.
  @Test func aDensityChangeBetweenFramesAnimatesToTheNewSize() throws {
    try expectMatchesOracle(OracleName.densityBetweenFrames)
  }

  @Test func turningAnimationsOffMidAnimationLetsItFinishAndTheNextChangeLands() throws {
    try expectMatchesOracle(
      OracleName.animationsOffMidAnimation,
      hostSteps: NativeSizeAnimationHostSteps(
        layoutAnimationsOffFromFrame: sizeAnimationHostChangeFrame))
  }

  @Test(arguments: [
    sizeAnimationWidthOracle, OracleName.heightChange, OracleName.rowShift, OracleName.disabledSpec,
    OracleName.retarget, OracleName.clockBackMidAnimation, OracleName.clockBackAfterTheEnd,
    OracleName.clockJumpMidAnimation, OracleName.clockJumpWhileIdle,
    OracleName.densityBetweenFrames,
    OracleName.densityMidAnimation,
  ])
  func withAnimationsOffEveryChangeLands(oracleName: String) throws {
    try expectMatchesOracle(oracleName + Self.animationsOffSuffix)
  }

  @Test func withAnimationsOffTurningThemOffAgainChangesNothing() throws {
    try expectMatchesOracle(
      OracleName.animationsOffMidAnimation + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(
        layoutAnimationsOffFromFrame: sizeAnimationHostChangeFrame))
  }

  @Test func withAnimationsOffANewDocumentShowsItsOwnValues() throws {
    try expectMatchesOracle(
      sizeAnimationNewDocumentOracle + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (sizeAnimationHostChangeFrame, sizeAnimationNextDocumentName)))
  }

  @Test func withAnimationsOffReopeningTheDocumentShowsItsOwnValues() throws {
    try expectMatchesOracle(
      OracleName.reopenMidAnimation + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (sizeAnimationHostChangeFrame, reopenedDocumentName)))
  }

  /// The oracle variant run with the host's animations off for the whole run.
  private static let animationsOffSuffix = "-contextAnimOff"

  @Test func aNewDocumentMidAnimationStartsWithNoAnimation() throws {
    try expectMatchesOracle(
      sizeAnimationNewDocumentOracle,
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (sizeAnimationHostChangeFrame, sizeAnimationNextDocumentName)))
  }

  @Test func reopeningTheDocumentMidAnimationStartsFromItsOwnValues() throws {
    try expectMatchesOracle(
      OracleName.reopenMidAnimation,
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (sizeAnimationHostChangeFrame, reopenedDocumentName)))
  }

  /// AndroidX lays out only when measure was invalidated (CoreDocument.java:2433-2455): painting the
  /// same frame again re-evaluates running animations at the same time, so nothing moves.
  @Test func layingEveryFrameOutTwiceDoesNotChangeTheAnimation() throws {
    try expectMatchesOracle(
      sizeAnimationWidthOracle,
      hostSteps: NativeSizeAnimationHostSteps(layoutPassesPerFrame: 2))
  }

  /// The Kotlin test's host recomposition is, on this player, one more frame at the previous
  /// frame's time with nothing new; AndroidX does not lay out for it (as above), so the
  /// animation keeps its start and origin.
  @Test func aHostRecompositionMidAnimationDoesNotRestartIt() throws {
    // At frame 4's time, inside the animation that started at frame 3's: at the start time itself
    // a restarted animation would look the same as the running one.
    let unrelatedUpdateFrame = 5

    try expectMatchesOracle(
      sizeAnimationWidthOracle,
      hostSteps: NativeSizeAnimationHostSteps(unrelatedFrameBefore: unrelatedUpdateFrame))
  }

  /// Only `BoxLayout` applies a child's LayoutComputes: measure ones, then position ones, each only
  /// with its bounds array; `animateChanges` comes from the last one applied
  /// (LayoutComputeOperation.java:226-274, read at Component.java:779).
  @Test func theLayoutComputeABoxAppliesLastDecidesWhetherBoundsAnimate() {
    /// A LayoutCompute of `computeType` (a `NativeSwiftLayoutComputeType`) whose bounds array
    /// exists (a dynamic list the box is seeded into) unless `hasBoundsArray` is false.
    func layoutCompute(
      _ computeType: Int, animatesChanges: Bool, hasBoundsArray: Bool = true
    ) -> NativeSwiftLayoutComputeSnapshot {
      let boundsListID = 1
      return NativeSwiftLayoutComputeSnapshot(
        type: computeType, boundsID: boundsListID, animateChanges: animatesChanges, steps: [],
        dynamicListIDs: hasBoundsArray ? [boundsListID] : [], lists: [:], values: [:])
    }
    /// A container laid out by the reference's `layoutManager` (a `componentKind` name).
    func container(_ layoutManager: String) -> NativeLayoutNode {
      var node = NativeLayoutNode(kind: .box)
      node.componentKind = layoutManager
      return node
    }
    let boxLayoutRunsComputes = NativeLayoutEngine.runsLayoutComputes(container("BoxLayout"))
    let rowLayoutRunsComputes = NativeLayoutEngine.runsLayoutComputes(container("RowLayout"))
    let positionHolds = layoutCompute(NativeSwiftLayoutComputeType.position, animatesChanges: false)
    let measureAnimates = layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: true)
    let measureWithoutArray = layoutCompute(
      NativeSwiftLayoutComputeType.measure, animatesChanges: true, hasBoundsArray: false)

    let positionComputeLast = NativeLayoutNode(
      kind: .box, layoutComputes: [positionHolds, measureAnimates])
    let boundsArrayMissing = NativeLayoutNode(
      kind: .box,
      layoutComputes: [
        layoutCompute(NativeSwiftLayoutComputeType.measure, animatesChanges: false),
        measureWithoutArray,
      ])

    #expect(
      !positionComputeLast.allowsBoundsAnimation(
        inContainerRunningLayoutComputes: boxLayoutRunsComputes))
    #expect(
      positionComputeLast.allowsBoundsAnimation(
        inContainerRunningLayoutComputes: rowLayoutRunsComputes))
    #expect(
      !boundsArrayMissing.allowsBoundsAnimation(
        inContainerRunningLayoutComputes: boxLayoutRunsComputes))
    #expect(
      NativeLayoutNode(kind: .box).allowsBoundsAnimation(
        inContainerRunningLayoutComputes: boxLayoutRunsComputes))
  }

  /// Plays `oracleName` with every write on its own frame and expects each frame to show what the
  /// oracle shows a frame later.
  private func expectRunsOneFrameAheadOfTheOracle(
    _ oracleName: String, sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)

    let laidOut = try playSizeAnimationOracle(
      oracle, hostSteps: NativeSizeAnimationHostSteps(writesWhileIdleLandAFrameLate: false))

    #expect(
      sizeAnimationMismatches(
        expected: oracle.expectedBoundsWithWritesOnTheirOwnFrame, actual: laidOut) == [],
      "\(oracleName)", sourceLocation: sourceLocation)
  }

  /// Plays `oracleName` and expects the oracle's frames before `restartFrame`, then the oracle
  /// component's width moving over the default motion as `move` from that frame on.
  private func expectRestarts(
    _ oracleName: String, atFrame restartFrame: Int, move: (from: CGFloat, to: CGFloat),
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)
    let componentID = try #require(oracle.expectedBounds.first?.keys.first)

    let laidOut = try playSizeAnimationOracle(oracle)

    let restartIndex = restartFrame - 1
    let beforeTheRestart = Array(oracle.expectedBounds[..<restartIndex])
    let fromTheRestart = try oracle.expectedBounds[restartIndex...].indices.map { index in
      var bounds = try #require(oracle.expectedBounds[index][componentID])
      bounds.size.width = try Self.defaultMotionWidth(
        move, framesAfterItsStart: index - restartIndex)
      return [componentID: bounds]
    }
    #expect(
      sizeAnimationMismatches(expected: beforeTheRestart, actual: Array(laidOut[..<restartIndex]))
        == [], "\(oracleName)", sourceLocation: sourceLocation)
    #expect(
      sizeAnimationMismatches(
        expected: fromTheRestart, actual: Array(laidOut[restartIndex...]),
        tolerance: Self.restartTolerance) == [], "\(oracleName)", sourceLocation: sourceLocation)
  }

  /// The width `move` shows `frames` oracle steps after it starts over the default spec, eased as
  /// AndroidX's `width-step100` oracle eases its 0 -> 16 move from frame 3.
  private static func defaultMotionWidth(
    _ move: (from: CGFloat, to: CGFloat), framesAfterItsStart frames: Int
  ) throws -> CGFloat {
    let curve = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
    let componentID = try #require(curve.expectedBounds.first?.keys.first)
    let curveFrame = min(widthOracleMoveStartIndex + frames, widthOracleMoveEndIndex)
    let curveWidth = try #require(curve.expectedBounds[curveFrame][componentID]).width
    let progress = curveWidth / widthOracleMoveWidth
    return move.from + progress * (move.to - move.from)
  }

  /// `width-step100`'s first move: 0 -> 16 from frame 3 (index 2), landed by frame 6 (index 5).
  private static let widthOracleMoveStartIndex = 2
  private static let widthOracleMoveEndIndex = 5
  private static let widthOracleMoveWidth: CGFloat = 16

  private func expectMatchesOracle(
    _ oracleName: String,
    hostSteps: NativeSizeAnimationHostSteps = NativeSizeAnimationHostSteps(),
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)

    let laidOut = try playSizeAnimationOracle(oracle, hostSteps: hostSteps)

    #expect(
      sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [],
      "\(oracleName)", sourceLocation: sourceLocation)
  }
}

/// The AndroidX oracles these tests play, by the `<name>` of `androidx-main-core-<name>.tsv`.
private enum OracleName {
  static let heightChange = "height-step100"
  static let rowShift = "row-shift-step100"
  static let disabledSpec = "width-disabled-step100"
  static let retarget = "width-retarget-step100"
  static let frozenWidthChange = "width-step0"
  static let frozenHeightChange = "height-step0"
  static let frozenRowShift = "row-shift-step0"
  static let frozenRetarget = "width-retarget-step0"
  static let frozenDisabledSpec = "width-disabled-step0"
  static let clockJumpMidAnimation = "clock-jump-mid-clock"
  static let clockBackMidAnimation = "clock-back-mid-clock"
  static let clockBackAfterTheEnd = "clock-back-after-end-clock"
  static let clockJumpWhileIdle = "clock-jump-idle-clock"
  static let densityBetweenFrames = "density-between-step100"
  static let densityMidAnimation = "density-mid-step100"
  static let animationsOffMidAnimation = "anim-off-mid-step100"
  static let reopenMidAnimation = "reopen-mid-step100"
}

/// The fixture document `reopenMidAnimation`'s host reopens before frame 4.
private let reopenedDocumentName = "reopen-mid"
