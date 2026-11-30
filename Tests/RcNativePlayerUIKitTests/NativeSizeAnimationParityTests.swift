import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Each test plays one AndroidX `AnimateMeasure` oracle and compares every frame. Names match the
/// Kotlin player's `RcSizeAnimationParityTest`, added with its size animation, which plays the same
/// fixture bytes.
@MainActor @Suite struct NativeSizeAnimationParityTests {
  @Test func aWidthChangeAnimatesOverTheDefaultSpec() throws {
    try expectMatchesOracle(sizeAnimationWidthOracle)
  }

  @Test func aHeightChangeAnimates() throws {
    try expectMatchesOracle("height-step100")
  }

  @Test func aSiblingMovedByTheChangeAnimatesItsPosition() throws {
    try expectMatchesOracle("row-shift-step100")
  }

  @Test func aDisabledSpecLandsOnTheNextFrameWithoutAnimating() throws {
    try expectMatchesOracle("width-disabled-step100")
  }

  @Test func aChangeMidAnimationRetargetsFromTheCurrentBoundsAndKeepsTheStartTime() throws {
    try expectMatchesOracle("width-retarget-step100")
  }

  @Test func aFrozenDocumentClockHoldsAWidthChangeAtItsOrigin() throws {
    try expectMatchesOracle("width-step0")
  }

  @Test func aFrozenDocumentClockHoldsAHeightChangeAtItsOrigin() throws {
    try expectMatchesOracle("height-step0")
  }

  @Test func aFrozenDocumentClockHoldsAMovedSiblingAtItsOrigin() throws {
    try expectMatchesOracle("row-shift-step0")
  }

  @Test func aFrozenDocumentClockHoldsARetargetedChangeAtItsOrigin() throws {
    try expectMatchesOracle("width-retarget-step0")
  }

  @Test func aFrozenDocumentClockHoldsADisabledChangeAtItsOrigin() throws {
    try expectMatchesOracle("width-disabled-step0")
  }

  @Test func aHostClockThatIsNotANumberHoldsEveryChangeLikeAFrozenClock() throws {
    let frozen = try NativeSizeAnimationOracle.load("width-step0")

    let laidOut = try playSizeAnimationOracle(
      NativeSizeAnimationOracle.load(sizeAnimationWidthOracle),
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { _, _ in .nan }))

    #expect(sizeAnimationMismatches(expected: frozen.expectedBounds, actual: laidOut) == [])
  }

  @Test func aHostClockThatIsNotANumberHoldsAChangeUntilItIsOne() throws {
    let oracle = try NativeSizeAnimationOracle.load("row-shift-step100")

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { frame, clockSeconds in
        frame < Self.numericClockFrame ? .nan : clockSeconds
      }))

    // The move starts on the first frame with a time, so it runs that many frames late.
    let framesLate = Self.numericClockFrame - Self.rowShiftMoveStartFrame
    let late = oracle.expectedBounds.indices.map { oracle.expectedBounds[max($0 - framesLate, 0)] }
    #expect(sizeAnimationMismatches(expected: late, actual: laidOut) == [])
  }

  @Test func theLargestHostClockHoldsAChangeAsAnyFrozenClockDoes() throws {
    let frozenClock = try NativeSizeAnimationOracle.load("width-step0")

    let laidOut = try playSizeAnimationOracle(
      frozenClock,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { _, _ in Self.largestHostClockSeconds }))

    #expect(sizeAnimationMismatches(expected: frozenClock.expectedBounds, actual: laidOut) == [])
  }

  @Test func theLargestHostClockMidAnimationLandsInOneFrame() throws {
    let oracle = try NativeSizeAnimationOracle.load("clock-jump-mid-clock")

    let laidOut = try playSizeAnimationOracle(
      oracle,
      hostSteps: NativeSizeAnimationHostSteps(hostClock: { frame, clockSeconds in
        frame < Self.clockJumpFrame ? clockSeconds : Self.largestHostClockSeconds
      }))

    #expect(sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [])
  }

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
    try expectMatchesOracle("clock-back-mid-clock")
  }

  @Test func aChangeAfterTheClockWentBackAnimatesOnTheNewClock() throws {
    try expectMatchesOracle("clock-back-after-end-clock")
  }

  @Test func theClockJumpingPastTheEndMidAnimationLandsInOneFrame() throws {
    try expectMatchesOracle("clock-jump-mid-clock")
  }

  @Test func theClockJumpingWhileIdleChangesNothing() throws {
    try expectMatchesOracle("clock-jump-idle-clock")
  }

  /// The density tests drive the animator through `setHostDensity` on a live session; a Swift
  /// host whose density changes reopens the session instead, so on the hosts it lands (see
  /// the harness).
  @Test func aDensityChangeBetweenFramesAnimatesToTheNewSize() throws {
    try expectMatchesOracle("density-between-step100")
  }

  @Test func aDensityChangeMidAnimationRetargetsAndKeepsTheStartTime() throws {
    try expectMatchesOracle("density-mid-step100")
  }

  @Test func turningAnimationsOffMidAnimationLetsItFinishAndTheNextChangeLandsAfterTheLag() throws {
    try expectMatchesOracle(
      "anim-off-mid-step100",
      hostSteps: NativeSizeAnimationHostSteps(layoutAnimationsOffFromFrame: sizeAnimationHostChangeFrame))
  }

  @Test(arguments: [
    "width-step100", "height-step100", "row-shift-step100", "width-disabled-step100",
    "width-retarget-step100", "clock-back-mid-clock", "clock-back-after-end-clock",
    "clock-jump-mid-clock", "clock-jump-idle-clock", "density-between-step100",
    "density-mid-step100",
  ])
  func withAnimationsOffEveryChangeLandsAfterTheLag(oracleName: String) throws {
    try expectMatchesOracle(oracleName + Self.animationsOffSuffix)
  }

  @Test func withAnimationsOffTurningThemOffAgainChangesNothing() throws {
    try expectMatchesOracle(
      "anim-off-mid-step100" + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(layoutAnimationsOffFromFrame: sizeAnimationHostChangeFrame))
  }

  @Test func withAnimationsOffANewDocumentShowsItsOwnValues() throws {
    try expectMatchesOracle(
      sizeAnimationNewDocumentOracle + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (sizeAnimationHostChangeFrame, sizeAnimationNextDocumentName)))
  }

  @Test func withAnimationsOffReopeningTheDocumentShowsItsOwnValues() throws {
    try expectMatchesOracle(
      "reopen-mid-step100" + Self.animationsOffSuffix,
      hostSteps: NativeSizeAnimationHostSteps(documentSwap: (sizeAnimationHostChangeFrame, "reopen-mid")))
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
      "reopen-mid-step100",
      hostSteps: NativeSizeAnimationHostSteps(documentSwap: (sizeAnimationHostChangeFrame, "reopen-mid")))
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
    enum ComputeType { case measure, position }
    /// A LayoutCompute whose bounds array exists (a dynamic list the box is seeded into) unless
    /// `hasBoundsArray` is false.
    func layoutCompute(
      _ type: ComputeType, animatesChanges: Bool, hasBoundsArray: Bool = true
    ) -> NativeSwiftLayoutComputeSnapshot {
      let boundsListID = 1
      return NativeSwiftLayoutComputeSnapshot(
        type: type == .measure
          ? NativeSwiftLayoutComputeType.measure : NativeSwiftLayoutComputeType.position,
        boundsID: boundsListID, animateChanges: animatesChanges, steps: [],
        dynamicListIDs: hasBoundsArray ? [boundsListID] : [], lists: [:], values: [:])
    }
    /// A container laid out by the reference's `layoutManager` (a `componentKind` name).
    func container(_ layoutManager: String) -> NativeLayoutNode {
      var node = NativeLayoutNode(kind: .box)
      node.componentKind = layoutManager
      return node
    }
    let box = container("BoxLayout")
    let row = container("RowLayout")
    let positionHolds = layoutCompute(.position, animatesChanges: false)
    let measureAnimates = layoutCompute(.measure, animatesChanges: true)
    let measureWithoutArray = layoutCompute(
      .measure, animatesChanges: true, hasBoundsArray: false)

    let positionLast = NativeLayoutNode(kind: .box, layoutComputes: [positionHolds, measureAnimates])
    let arrayMissing = NativeLayoutNode(
      kind: .box, layoutComputes: [layoutCompute(.measure, animatesChanges: false), measureWithoutArray])

    #expect(!positionLast.allowsBoundsAnimation(inContainer: box))
    #expect(positionLast.allowsBoundsAnimation(inContainer: row))
    #expect(!arrayMissing.allowsBoundsAnimation(inContainer: box))
    #expect(NativeLayoutNode(kind: .box).allowsBoundsAnimation(inContainer: box))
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
