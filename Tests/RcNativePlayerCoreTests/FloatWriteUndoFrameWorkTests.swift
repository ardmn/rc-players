import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// A refused write that is taken back leaves the work a document does once in every frame alone:
/// AndroidX does it when it paints (`RunActionOperation.java:80`, `ParticlesLoop.java:371`).
@Suite struct FloatWriteUndoFrameWorkTests {
  private static let framesPerSecond = 60.0
  private static let frameSeconds = 1 / framesPerSecond
  /// The impulse of the document starts between the frames 3 and 4, where the write comes.
  private static let framesBeforeTheWrite = 0...3
  private static let framesAfterTheWrite = 4...90
  private static let writeSeconds = 3.5 * frameSeconds
  private static let refused: Float = 40

  private struct Frame: Equatable {
    let animated: Float?
    let steps: Float?
    let effectCount: Int
  }

  private static func play(
    _ frames: ClosedRange<Int>, in session: NativeSwiftDocumentSession
  ) throws -> [Frame] {
    try frames.map {
      let snapshot = try session.snapshot(timeSeconds: Double($0) * frameSeconds)
      return Frame(
        animated: snapshot.shown(.animated), steps: snapshot.shown(.steps),
        effectCount: session.takeFrameEffects().count)
    }
  }

  @Test(arguments: InputTimeDocument.Animation.allCases, InputTimeDocument.FrameWork.allCases)
  func anUndoLeavesTheWorkOfTheFramesAlone(
    animation: InputTimeDocument.Animation, frameWork: InputTimeDocument.FrameWork
  ) throws {
    let document = InputTimeDocument(animation: animation, frameWork: frameWork)
    let (twin, undone) = (try document.session(), try document.session())
    _ = try Self.play(Self.framesBeforeTheWrite, in: twin)
    _ = try Self.play(Self.framesBeforeTheWrite, in: undone)

    try #require(
      undone.setNamedValue(.float(Self.refused), for: InputTimeDocument.targetName, undoably: true))
    _ = try undone.snapshot(timeSeconds: Self.writeSeconds, wallClock: nil, isFrame: false)
    #expect(undone.undoNamedFloatWrite())

    let expected = try Self.play(Self.framesAfterTheWrite, in: twin)
    #expect(try Self.play(Self.framesAfterTheWrite, in: undone) == expected)
  }
}
