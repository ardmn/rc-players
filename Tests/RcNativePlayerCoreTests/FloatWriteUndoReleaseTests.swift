import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// A finger lifts right after a refused write is taken back: the scroll settles on the notches of
/// the last frame's layout, not of the refused one (`TouchExpression.java`, `STOP_NOTCHES_EVEN`).
@Suite struct FloatWriteUndoReleaseTests {
  typealias ExtentSource = FloatWriteUndoDocument.ExtentSource

  /// Of the four notches over an extent of 300 the nearest is at 75, over one of 600 at 150.
  private static let dragged: Float = 100

  /// The measured widths that make the extent 300 in the frames and 600 in the refused layout.
  private static func scenario(_ source: ExtentSource) -> FloatWriteUndoScenario {
    let (width, refusedWidth): (Float, Float) =
      switch source {
      case .measuredBox: (100, 200)
      case .measuredScroll: (400, 700)
      }
    return FloatWriteUndoScenario(
      testDescription: "a measured extent", reader: .measuredExtent(source),
      history: [.measuredFrame(width: width, at: 0), .measuredFrame(width: width, at: 1)],
      measuredWidthOfWrite: refusedWidth, measuredWidthLater: width)
  }

  private static func draggedPlayer(_ source: ExtentSource) throws -> FloatWriteUndoSession {
    let player = try FloatWriteUndoSession(scenario(source))
    try #require(player.session.setFloat(dragged, forID: FloatWriteUndoDocument.otherPositionID))
    try player.play([.measuredFrame(width: player.scenario.measuredWidthLater ?? 0, at: 1.1)])
    return player
  }

  /// Whether the release settles, what the session holds after it, and the frames that follow.
  private static func release(
    _ player: FloatWriteUndoSession, secondsAfterTheWrite: Double, hasWallClock: Bool
  ) throws -> [FloatWriteUndoView] {
    let seconds = player.scenario.writeSeconds + secondsAfterTheWrite
    let settles = try player.session.releaseScroll(
      componentID: FloatWriteUndoDocument.scrolledRowID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
      measurement: nil, timeSeconds: seconds,
      wallClock: hasWallClock ? FloatWriteUndoSession.wallClock(at: seconds) : nil)
    #expect(settles)
    let released = player.held
    return try [released] + player.viewsAfterTheWrite()
  }

  @Test(arguments: ExtentSource.allCases, [0, 0.01])
  func aReleaseAfterAnUndoSettlesOnTheNotchesOfTheLastFrame(
    source: ExtentSource, secondsAfterTheWrite: Double
  ) throws {
    for hasWallClock in [false, true] {
      let twin = try Self.draggedPlayer(source)
      let (kept, undone) = (try Self.draggedPlayer(source), try Self.draggedPlayer(source))
      for player in [kept, undone] {
        try player.write(player.scenario.refused)
        try player.resolveWrite()
      }

      #expect(undone.undo())

      expectSameViews([undone.held], as: [twin.held])
      let expected = try Self.release(
        twin, secondsAfterTheWrite: secondsAfterTheWrite, hasWallClock: hasWallClock)
      try #require(
        try Self.release(
          kept, secondsAfterTheWrite: secondsAfterTheWrite, hasWallClock: hasWallClock
        ).last?.snapshot != expected.last?.snapshot, "the refused layout settles the same")
      expectSameViews(
        try Self.release(
          undone, secondsAfterTheWrite: secondsAfterTheWrite, hasWallClock: hasWallClock),
        as: expected)
    }
  }
}
