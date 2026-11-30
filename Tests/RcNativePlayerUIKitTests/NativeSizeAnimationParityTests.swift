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

  private func expectMatchesOracle(
    _ oracleName: String, sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let oracle = try NativeSizeAnimationOracle.load(oracleName)

    let laidOut = try playSizeAnimationOracle(oracle)

    #expect(
      sizeAnimationMismatches(expected: oracle.expectedBounds, actual: laidOut) == [],
      "\(oracleName)", sourceLocation: sourceLocation)
  }
}
