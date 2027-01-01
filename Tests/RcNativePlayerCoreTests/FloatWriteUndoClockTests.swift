import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// The refused write is resolved with another wall clock than the frames around it, or with none.
@Suite struct FloatWriteUndoClockTests {
  typealias Scenario = FloatWriteUndoScenario

  private static let clocks: [Scenario.ClockOfWrite] = [.ahead, .missing]
  private static let histories: [[FloatWriteUndoStep]] = [[], [.frame(0), .frame(1)]]

  private static func refuseWrite(
    in player: FloatWriteUndoSession, asksForAnUndo: Bool = true
  ) throws {
    try player.write(player.scenario.refused)
    try player.resolveWrite()
    if asksForAnUndo { #expect(player.undo()) }
  }

  /// The numbers the session holds, but for the one the host wrote.
  private static func numbersOfTheDocument(_ player: FloatWriteUndoSession) -> [Int: UInt32] {
    player.held.floatBits.filter { $0.key != FloatWriteUndoDocument.floatID }
  }

  @Test(arguments: clocks, histories)
  func anUndoPutsBackTheTimesOfTheWallClock(
    clock: Scenario.ClockOfWrite, history: [FloatWriteUndoStep]
  ) throws {
    let scenario = Scenario(
      testDescription: "time attributes", reader: .wallClock, history: history,
      clockOfWrite: clock)
    let twin = try FloatWriteUndoSession(scenario)
    let kept = try FloatWriteUndoSession(scenario)
    try Self.refuseWrite(in: kept, asksForAnUndo: false)
    try #require(Self.numbersOfTheDocument(kept) != Self.numbersOfTheDocument(twin))
    let undone = try FloatWriteUndoSession(scenario)

    try Self.refuseWrite(in: undone)

    expectSameViews([undone.held], as: [twin.held])
    expectSameViews(try undone.viewsAfterTheWrite(), as: try twin.viewsAfterTheWrite())
  }

  /// The particles are read with the wall clock of the last frame, which the undo has to put back.
  @Test(arguments: clocks, [0, 0.5])
  func particlesReadAfterAnUndoFollowTheClockOfTheLastFrame(
    clock: Scenario.ClockOfWrite, secondsAfterTheWrite: Double
  ) throws {
    let scenario = Scenario(
      testDescription: "a particle", reader: .particle, clockOfWrite: clock)
    let readSeconds = scenario.writeSeconds + secondsAfterTheWrite
    func particles(of player: FloatWriteUndoSession) throws -> [[Float]] {
      try #require(
        try player.session.particleSnapshot(
          id: FloatWriteUndoDocument.particleSystemID, timeSeconds: readSeconds)
      ).particles
    }
    let twin = try FloatWriteUndoSession(scenario)
    let kept = try FloatWriteUndoSession(scenario)
    try Self.refuseWrite(in: kept, asksForAnUndo: false)
    let undone = try FloatWriteUndoSession(scenario)

    try Self.refuseWrite(in: undone)

    expectSameViews([undone.held], as: [twin.held])
    let expected = try particles(of: twin)
    try #require(try particles(of: kept) != expected)
    #expect(try particles(of: undone) == expected)
    expectSameViews([undone.held], as: [twin.held])
    expectSameViews(try undone.viewsAfterTheWrite(), as: try twin.viewsAfterTheWrite())
  }
}
