import Testing

/// A component's size and position animate frame for frame as AndroidX remote-core animates them
/// (`AnimateMeasure`), on the document clock: each test plays one AndroidX oracle and compares every
/// frame. The names mirror the Kotlin player's `RcSizeAnimationParityTest`.
@Suite struct NativeSizeAnimationParityTests {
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

  @Test(arguments: ["width", "height", "row-shift", "width-disabled", "width-retarget"])
  func aFrozenDocumentClockHoldsEveryChangeAtItsOrigin(document: String) throws {
    try expectMatchesOracle("\(document)-step0")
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

  @Test func layingEveryFrameOutTwiceDoesNotChangeTheAnimation() throws {
    try expectMatchesOracle(
      "width-step100", hostSteps: NativeSizeAnimationHostSteps(layoutPassesPerFrame: 2))
  }

  @Test func anUnrelatedFrameMidAnimationDoesNotRestartIt() throws {
    try expectMatchesOracle(
      "width-step100",
      hostSteps: NativeSizeAnimationHostSteps(unrelatedFrameBefore: Self.unrelatedUpdateFrame))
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
