import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// The AndroidX oracles the parity suites play, by the `<name>` of `androidx-main-core-<name>.tsv`.
enum SizeAnimationOracleName {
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
  /// The fixture document `reopenMidAnimation`'s host reopens.
  static let reopenedDocumentName = "reopen-mid"

  /// `oracleName`'s run with the host's animations off throughout.
  static func animationsOff(_ oracleName: String) -> String {
    oracleName + "-contextAnimOff"
  }
}

/// Host steps that open `documentName` before `sizeAnimationHostChangeFrame`.
func sizeAnimationDocumentSwap(to documentName: String) -> NativeSizeAnimationHostSteps {
  NativeSizeAnimationHostSteps(documentSwap: (sizeAnimationHostChangeFrame, documentName))
}

/// Plays `oracleName` with `hostSteps` and expects every frame the oracle laid out.
@MainActor
func expectSizeAnimationMatchesOracle(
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

/// Plays `oracleName` with every write on its own frame and expects the oracle's next frame.
@MainActor
func expectSizeAnimationRunsOneFrameAheadOfOracle(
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

/// Returns once the main queue has run everything queued before this call.
func drainMainQueue() async {
  await withCheckedContinuation { continuation in
    DispatchQueue.main.async { continuation.resume() }
  }
}
