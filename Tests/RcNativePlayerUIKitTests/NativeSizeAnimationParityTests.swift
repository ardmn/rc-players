import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Each test plays one AndroidX `AnimateMeasure` oracle and compares every frame. Names match the
/// Kotlin `RcSizeAnimationParityTest`, which plays the same fixture bytes, where it has the test.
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

  /// Only `BoxLayout` applies a child's LayoutComputes: measure ones, then position ones, each only
  /// with its bounds array; `animateChanges` comes from the last one applied
  /// (LayoutComputeOperation.java:226-274, read at Component.java:779).
  @Test func theLayoutComputeABoxAppliesLastDecidesWhetherBoundsAnimate() {
    let box = Self.container(kind: Self.boxLayoutKind)
    let row = Self.container(kind: Self.rowLayoutKind)
    let positionHolds = Self.layoutCompute(.position, animatesChanges: false)
    let measureAnimates = Self.layoutCompute(.measure, animatesChanges: true)
    let measureWithoutArray = Self.layoutCompute(
      .measure, animatesChanges: true, hasBoundsArray: false)

    let positionLast = NativeLayoutNode(kind: .box, layoutComputes: [positionHolds, measureAnimates])
    let arrayMissing = NativeLayoutNode(
      kind: .box, layoutComputes: [Self.layoutCompute(.measure, animatesChanges: false), measureWithoutArray])

    #expect(!positionLast.allowsBoundsAnimation(inContainer: box))
    #expect(positionLast.allowsBoundsAnimation(inContainer: row))
    #expect(!arrayMissing.allowsBoundsAnimation(inContainer: box))
    #expect(NativeLayoutNode(kind: .box).allowsBoundsAnimation(inContainer: box))
  }

  /// The reference's layout managers, as `NativeSwiftNodeSnapshot.componentKind` names them.
  private static let boxLayoutKind = "BoxLayout"
  private static let rowLayoutKind = "RowLayout"

  private static func container(kind: String) -> NativeLayoutNode {
    var node = NativeLayoutNode(kind: .box)
    node.componentKind = kind
    return node
  }

  private enum ComputeType { case measure, position }

  /// A LayoutCompute whose bounds array exists (a dynamic list the box is seeded into) unless
  /// `hasBoundsArray` is false.
  private static func layoutCompute(
    _ type: ComputeType, animatesChanges: Bool, hasBoundsArray: Bool = true
  ) -> NativeSwiftLayoutComputeSnapshot {
    let boundsListID = 1
    return NativeSwiftLayoutComputeSnapshot(
      type: type == .measure
        ? NativeSwiftLayoutComputeType.measure : NativeSwiftLayoutComputeType.position,
      boundsID: boundsListID, animateChanges: animatesChanges, steps: [],
      dynamicListIDs: hasBoundsArray ? [boundsListID] : [], lists: [:], values: [:])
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
