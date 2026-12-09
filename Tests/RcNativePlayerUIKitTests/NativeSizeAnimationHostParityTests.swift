import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Plays AndroidX oracles through host changes: density, animations off, a new or reopened
/// document, and extra layout passes.
@MainActor @Suite struct NativeSizeAnimationHostParityTests {
  private typealias OracleName = SizeAnimationOracleName

  /// A density the session is given between frames resizes the box as AndroidX's `density-between`
  /// run does: it animates to the new size.
  @Test func aSessionDensityChangeBetweenFramesAnimatesToTheNewSize() throws {
    try expectSizeAnimationMatchesOracle(OracleName.densityBetweenFrames)
  }

  /// A density change the host itself makes shows at once: AndroidX's view reads density only for
  /// a new document or attach (RemoteComposeView.java:316-317, 361-362@4cd983e99fe1), whose first
  /// layout does not animate. The box lands as AndroidX's `density-between` run with animations off.
  @Test func aHostDensityChangeLandsAtOnce() throws {
    let animated = try NativeSizeAnimationOracle.load(OracleName.densityBetweenFrames)
    let landed = try NativeSizeAnimationOracle.load(
      OracleName.animationsOff(OracleName.densityBetweenFrames))

    let laidOut = try playSizeAnimationOracle(
      animated, hostSteps: NativeSizeAnimationHostSteps(hostReportsDensity: true))

    #expect(sizeAnimationMismatches(expected: landed.expectedBounds, actual: laidOut) == [])
  }

  @Test func turningAnimationsOffMidAnimationLetsItFinishAndTheNextChangeLands() throws {
    try expectSizeAnimationMatchesOracle(
      OracleName.animationsOffMidAnimation, hostSteps: Self.animationsOffFromTheHostChange)
  }

  @Test(arguments: [
    sizeAnimationWidthOracle, OracleName.heightChange, OracleName.rowShift, OracleName.disabledSpec,
    OracleName.retarget, OracleName.clockBackMidAnimation, OracleName.clockBackAfterTheEnd,
    OracleName.clockJumpMidAnimation, OracleName.clockJumpWhileIdle,
    OracleName.densityBetweenFrames,
    OracleName.densityMidAnimation,
  ])
  func withAnimationsOffEveryChangeLands(oracleName: String) throws {
    try expectSizeAnimationMatchesOracle(OracleName.animationsOff(oracleName))
  }

  @Test func withAnimationsOffTurningThemOffAgainChangesNothing() throws {
    try expectSizeAnimationMatchesOracle(
      OracleName.animationsOff(OracleName.animationsOffMidAnimation),
      hostSteps: Self.animationsOffFromTheHostChange)
  }

  @Test func withAnimationsOffANewDocumentShowsItsOwnValues() throws {
    try expectSizeAnimationMatchesOracle(
      OracleName.animationsOff(sizeAnimationNewDocumentOracle),
      hostSteps: sizeAnimationDocumentSwap(to: sizeAnimationNextDocumentName))
  }

  @Test func withAnimationsOffReopeningTheDocumentShowsItsOwnValues() throws {
    try expectSizeAnimationMatchesOracle(
      OracleName.animationsOff(OracleName.reopenMidAnimation),
      hostSteps: sizeAnimationDocumentSwap(to: OracleName.reopenedDocumentName))
  }

  @Test func aNewDocumentMidAnimationStartsWithNoAnimation() throws {
    try expectSizeAnimationMatchesOracle(
      sizeAnimationNewDocumentOracle,
      hostSteps: sizeAnimationDocumentSwap(to: sizeAnimationNextDocumentName))
  }

  @Test func reopeningTheDocumentMidAnimationStartsFromItsOwnValues() throws {
    try expectSizeAnimationMatchesOracle(
      OracleName.reopenMidAnimation,
      hostSteps: sizeAnimationDocumentSwap(to: OracleName.reopenedDocumentName))
  }

  /// AndroidX lays out only when measure was invalidated (CoreDocument.java:2433-2455), so
  /// painting a frame again re-evaluates animations at the same time and nothing moves.
  @Test func layingEveryFrameOutTwiceDoesNotChangeTheAnimation() throws {
    try expectSizeAnimationMatchesOracle(
      sizeAnimationWidthOracle, hostSteps: NativeSizeAnimationHostSteps(layoutPassesPerFrame: 2))
  }

  /// The reference test's host recomposition is one more frame at the previous time with nothing
  /// new; AndroidX does not lay it out, so the animation keeps its start and origin.
  @Test func aHostRecompositionMidAnimationDoesNotRestartIt() throws {
    // Frame 4's time, inside the motion started on frame 3: at its start a restart looks the same.
    let unrelatedUpdateFrame = 5

    try expectSizeAnimationMatchesOracle(
      sizeAnimationWidthOracle,
      hostSteps: NativeSizeAnimationHostSteps(unrelatedFrameBefore: unrelatedUpdateFrame))
  }

  private static var animationsOffFromTheHostChange: NativeSizeAnimationHostSteps {
    NativeSizeAnimationHostSteps(layoutAnimationsOffFromFrame: sizeAnimationHostChangeFrame)
  }
}
