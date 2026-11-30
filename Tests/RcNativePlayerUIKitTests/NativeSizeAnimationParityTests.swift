import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Each test plays one AndroidX `AnimateMeasure` oracle and compares every frame. Names match the
/// Kotlin player's `RcSizeAnimationParityTest`, added with its size animation, which plays the same
/// fixture bytes.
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

  @Test func aDisabledSpecLandsOnTheNextFrameWithoutAnimating() throws {
    try expectMatchesOracle(OracleName.disabledSpec)
  }

  @Test func aChangeMidAnimationRetargetsFromTheCurrentBoundsAndKeepsTheStartTime() throws {
    try expectMatchesOracle(OracleName.retarget)
  }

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

  /// The frame `row-shift-step100`'s move starts on: its write's frame plus the one-frame lag.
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

  // The two density tests check the animator's rule against the oracle via `setHostDensity`, not
  // a host: both shipped hosts land a density change at once.
  @Test func aDensityChangeBetweenFramesAnimatesToTheNewSize() throws {
    try expectMatchesOracle(OracleName.densityBetweenFrames)
  }

  @Test func aDensityChangeMidAnimationRetargetsAndKeepsTheStartTime() throws {
    try expectMatchesOracle(OracleName.densityMidAnimation)
  }

  @Test func turningAnimationsOffMidAnimationLetsItFinishAndTheNextChangeLandsAfterTheLag() throws {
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
  func withAnimationsOffEveryChangeLandsAfterTheLag(oracleName: String) throws {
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
