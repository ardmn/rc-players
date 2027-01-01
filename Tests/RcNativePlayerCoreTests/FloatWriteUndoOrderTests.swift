import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Which write an undo takes back, and when it takes back none.
@Suite struct FloatWriteUndoOrderTests {
  typealias Scenario = FloatWriteUndoScenario

  /// The value the float holds when the host writes it again or clears it.
  fileprivate static let held: Float = 100

  /// Shorter than the pause between the last frame of a history and the refused write.
  private static let secondsHeld = 0.1
  /// Within the first frame after the refused write.
  private static let secondsToAnotherFrame = 0.01

  /// Scenarios in which the host holds the float at `held` when the refused change comes.
  private static let heldScenarios: [Scenario] = (Scenario.values + Scenario.animations)
    .filter { !$0.history.isEmpty }
    .map { scenario in
      var heldScenario = scenario
      heldScenario.history += [.write(held, at: scenario.writeSeconds - secondsHeld)]
      return heldScenario
    }

  @Test(arguments: heldScenarios)
  func anUndoOfAWriteOfTheHeldValueLeavesNoTrace(scenario: Scenario) throws {
    let expected = try FloatWriteUndoSession(scenario).viewsAfterTheWrite()
    let undone = try FloatWriteUndoSession(scenario)

    try undone.write(Self.held)
    try undone.resolveWrite()
    _ = undone.undo()
    expectSameViews([undone.held], as: [try FloatWriteUndoSession(scenario).held])

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  @Test(arguments: heldScenarios)
  func anUndoOfAClearLeavesNoTrace(scenario: Scenario) throws {
    func clear(_ player: FloatWriteUndoSession) throws {
      try #require(
        player.session.clearNamedValue(FloatWriteUndoDocument.floatName, undoably: true))
      try player.resolveWrite()
    }
    let expected = try FloatWriteUndoSession(scenario).viewsAfterTheWrite()
    let cleared = try FloatWriteUndoSession(scenario)
    try clear(cleared)
    try #require(
      try cleared.viewsAfterTheWrite().map(\.snapshot) != expected.map(\.snapshot))
    let undone = try FloatWriteUndoSession(scenario)

    try clear(undone)
    #expect(undone.undo())
    expectSameViews([undone.held], as: [try FloatWriteUndoSession(scenario).held])

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  /// The first of two writes stays: only the last one was refused.
  @Test(arguments: Scenario.all)
  func anUndoTakesBackOnlyTheLastWrite(scenario: Scenario) throws {
    let accepted = FloatWriteUndoStep.write(scenario.accepted, at: scenario.writeSeconds)
    let twin = try FloatWriteUndoSession(scenario)
    try twin.play([accepted])
    let undone = try FloatWriteUndoSession(scenario)
    try undone.play([accepted])

    try undone.write(scenario.refused)
    try undone.resolveWrite()
    #expect(undone.undo())
    expectSameViews([undone.held], as: [twin.held])

    expectSameViews(try undone.viewsAfterTheWrite(), as: try twin.viewsAfterTheWrite())
  }

  @Test(arguments: Scenario.all)
  func aSecondUndoChangesNothing(scenario: Scenario) throws {
    let expected = try FloatWriteUndoSession(scenario).viewsAfterTheWrite()
    let undone = try FloatWriteUndoSession(scenario)
    try undone.write(scenario.refused)
    try undone.resolveWrite()
    try #require(undone.undo())

    #expect(!undone.undo())
    expectSameViews([undone.held], as: [try FloatWriteUndoSession(scenario).held])

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  @Test(arguments: Scenario.all)
  func anUndoAfterAnotherSnapshotChangesNothing(scenario: Scenario) throws {
    func writeAndShowAFrame() throws -> FloatWriteUndoSession {
      let player = try FloatWriteUndoSession(scenario)
      try player.write(scenario.refused)
      try player.resolveWrite()
      try player.snapshot(at: scenario.writeSeconds + Self.secondsToAnotherFrame)
      return player
    }
    let expected = try writeAndShowAFrame().viewsAfterTheWrite()
    let kept = try writeAndShowAFrame()

    let before = kept.held
    #expect(!kept.undo())
    expectSameViews([kept.held], as: [before])

    expectSameViews(try kept.viewsAfterTheWrite(), as: expected)
  }

  /// A write that an undo cannot take back, made after a refused one.
  enum LaterWrite: CaseIterable, Sendable {
    case text, floatNotUndoable

    func make(in player: FloatWriteUndoSession) throws {
      switch self {
      case .text:
        try #require(
          player.session.setNamedValue(
            .text("host"), for: FloatWriteUndoDocument.textName, undoably: true))
      case .floatNotUndoable:
        try #require(
          player.session.setNamedValue(
            .float(FloatWriteUndoOrderTests.held), for: FloatWriteUndoDocument.floatName))
      }
    }
  }

  @Test(arguments: LaterWrite.allCases, [false, true])
  func anUndoAfterAWriteItCannotTakeBackChangesNothing(
    laterWrite: LaterWrite, isResolved: Bool
  ) throws {
    let scenario = Scenario(testDescription: "a text", reader: .text)
    func writeTwice() throws -> FloatWriteUndoSession {
      let player = try FloatWriteUndoSession(scenario)
      try player.write(scenario.refused)
      try player.resolveWrite()
      try laterWrite.make(in: player)
      if isResolved { try player.resolveWrite() }
      return player
    }
    let expected = try writeTwice().viewsAfterTheWrite()
    let kept = try writeTwice()

    let before = kept.held
    #expect(!kept.undo())
    expectSameViews([kept.held], as: [before])

    expectSameViews(try kept.viewsAfterTheWrite(), as: expected)
  }

  @Test func anUndoWithoutAWriteChangesNothing() throws {
    let scenario = Scenario(testDescription: "a tween in flight", reader: .tween)
    let expected = try FloatWriteUndoSession(scenario).viewsAfterTheWrite()
    let untouched = try FloatWriteUndoSession(scenario)

    let before = untouched.held
    #expect(!untouched.undo())
    expectSameViews([untouched.held], as: [before])

    expectSameViews(try untouched.viewsAfterTheWrite(), as: expected)
  }
}
