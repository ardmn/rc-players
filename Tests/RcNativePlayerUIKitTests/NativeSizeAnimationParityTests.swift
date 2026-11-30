import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A component's size and position animate frame for frame as AndroidX remote-core animates them
/// (`AnimateMeasure`), on the document clock: each test plays one AndroidX oracle and compares every
/// frame. Names match the Kotlin player's `RcSizeAnimationParityTest`, which plays byte-identical
/// fixtures; tests it does not have yet are named in the same style.
@MainActor @Suite struct NativeSizeAnimationParityTests {
  @Test func aWidthChangeAnimatesOverTheDefaultSpec() throws {
    try expectMatchesOracle("width-step100")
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
      hostSteps: NativeSizeAnimationHostSteps(clockIsNotANumber: true))

    #expect(sizeAnimationMismatches(expected: frozen.expectedBounds, actual: laidOut) == [])
  }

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

  @Test func aDensityChangeBetweenFramesAnimatesToTheNewSize() throws {
    try expectMatchesOracle("density-between-step100")
  }

  @Test func aDensityChangeMidAnimationRetargetsAndKeepsTheStartTime() throws {
    try expectMatchesOracle("density-mid-step100")
  }

  @Test func turningAnimationsOffMidAnimationLetsItFinishAndTheNextChangeLandsAfterTheLag() throws {
    try expectMatchesOracle(
      "anim-off-mid-step100",
      hostSteps: NativeSizeAnimationHostSteps(layoutAnimationsOffFromFrame: Self.hostChangeFrame))
  }

  @Test(arguments: ["width", "height", "row-shift", "width-disabled", "width-retarget"])
  func withAnimationsOffEveryChangeLandsAfterTheLag(document: String) throws {
    try expectMatchesOracle("\(document)-step100-contextAnimOff")
  }

  @Test func aNewDocumentMidAnimationStartsWithNoAnimation() throws {
    try expectMatchesOracle(
      "new-doc-mid-step100",
      hostSteps: NativeSizeAnimationHostSteps(
        documentSwap: (Self.hostChangeFrame, "new-doc-mid-next")))
  }

  @Test func reopeningTheDocumentMidAnimationStartsFromItsOwnValues() throws {
    try expectMatchesOracle(
      "reopen-mid-step100",
      hostSteps: NativeSizeAnimationHostSteps(documentSwap: (Self.hostChangeFrame, "reopen-mid")))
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
    try expectMatchesOracle(
      sizeAnimationWidthOracle,
      hostSteps: NativeSizeAnimationHostSteps(unrelatedFrameBefore: Self.unrelatedUpdateFrame))
  }

  /// AndroidX takes `animateChanges` from each LayoutCompute it applies, so the last one decides
  /// (`m.setAllowsAnimation`, LayoutComputeOperation.java:274; read at Component.java:779).
  @Test func theLastLayoutComputeDecidesWhetherBoundsAnimate() {
    let animates = Self.layoutCompute(animatesChanges: true)
    let holds = Self.layoutCompute(animatesChanges: false)

    let lastHolds = NativeLayoutNode(kind: .box, layoutComputes: [animates, holds])
    let lastAnimates = NativeLayoutNode(kind: .box, layoutComputes: [holds, animates])

    #expect(!lastHolds.allowsBoundsAnimation)
    #expect(lastAnimates.allowsBoundsAnimation)
    #expect(NativeLayoutNode(kind: .box).allowsBoundsAnimation)
  }

  private static func layoutCompute(animatesChanges: Bool) -> NativeSwiftLayoutComputeSnapshot {
    NativeSwiftLayoutComputeSnapshot(
      type: NativeSwiftLayoutComputeType.measure, boundsID: 1, animateChanges: animatesChanges,
      steps: [], dynamicListIDs: [], lists: [:], values: [:])
  }

  /// The frame before which the reference runs of `anim-off-mid`, `new-doc-mid` and `reopen-mid`
  /// change the host: the width animation started on frame 3 is then running.
  private static let hostChangeFrame = 4
  /// The unrelated frame comes at frame 4's time, inside the animation that started at frame 3's:
  /// at the start time itself a restarted animation would look the same as the running one.
  private static let unrelatedUpdateFrame = 5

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
