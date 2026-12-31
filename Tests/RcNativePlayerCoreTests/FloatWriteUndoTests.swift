import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// After a refused write of a named float is taken back, the document is as if nobody had written
/// it: every later view equals that of a twin that never saw the write.
///
/// What a write changes: `RemoteComposeState.overrideFloat` (the float, its integer view, the
/// listeners) and `FloatExpression.updateVariables` (the start and the target of an animation).
@Suite struct FloatWriteUndoTests {
  typealias Scenario = FloatWriteUndoScenario

  /// The views of a twin that never saw the refused write. Fails if keeping the write shows the
  /// same, as then the scenario proves nothing.
  private static func viewsOfTheTwin(_ scenario: Scenario) throws -> [FloatWriteUndoView] {
    let twin = try FloatWriteUndoSession(scenario).viewsAfterTheWrite()
    if scenario.isMoving {
      try #require(twin.first?.snapshot != twin.last?.snapshot, "nothing moves without the write")
    }
    let written = try FloatWriteUndoSession(scenario)
    try written.write(scenario.refused)
    try written.resolveWrite()
    try #require(
      try written.viewsAfterTheWrite().map(\.snapshot) != twin.map(\.snapshot),
      "the write changed nothing the document shows")
    return twin
  }

  @Test(arguments: Scenario.all)
  func anUndoAfterASnapshotLeavesNoTrace(scenario: Scenario) throws {
    let expected = try Self.viewsOfTheTwin(scenario)
    let writtenBefore = try FloatWriteUndoSession(scenario).written
    let undone = try FloatWriteUndoSession(scenario)

    try undone.write(scenario.refused)
    try undone.resolveWrite()
    #expect(undone.undo())

    #expect(undone.written == writtenBefore)
    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  @Test(arguments: Scenario.all, [Scenario.Limit.beforeTheReaders, .afterTheReaders])
  func anUndoAfterASnapshotThatThrewLeavesNoTrace(
    scenario: Scenario, limit: Scenario.Limit
  ) throws {
    let expected = try FloatWriteUndoSession(scenario, limit: limit).viewsAfterTheWrite()
    let undone = try FloatWriteUndoSession(scenario, limit: limit)

    try undone.write(scenario.refused)
    #expect(throws: NativeSwiftCoreError.self) { try undone.resolveWrite() }
    #expect(undone.undo())

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  @Test(arguments: Scenario.all)
  func anUndoWithoutASnapshotLeavesNoTrace(scenario: Scenario) throws {
    let expected = try Self.viewsOfTheTwin(scenario)
    let undone = try FloatWriteUndoSession(scenario)

    try undone.write(scenario.refused)
    #expect(undone.undo())

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }

  @Test(arguments: Scenario.all, [false, true])
  func anAcceptedWriteAfterAnUndoFindsNoTrace(
    scenario: Scenario, hasFramesBetween: Bool
  ) throws {
    let twin = try FloatWriteUndoSession(scenario)
    let undone = try FloatWriteUndoSession(scenario)
    try undone.write(scenario.refused)
    try undone.resolveWrite()
    try #require(undone.undo())
    let acceptedAtOnce = FloatWriteUndoStep.write(scenario.accepted, at: scenario.writeSeconds)

    let steps =
      hasFramesBetween
      ? scenario.later + scenario.acceptedWriteAndItsFrames : [acceptedAtOnce] + scenario.later

    expectSameViews(try undone.play(steps), as: try twin.play(steps))
  }

  @Test(arguments: Scenario.all)
  func twoRefusedWritesInARowLeaveNoTrace(scenario: Scenario) throws {
    let expected = try Self.viewsOfTheTwin(scenario)
    let undone = try FloatWriteUndoSession(scenario)

    for refused in [scenario.refused, scenario.accepted] {
      try undone.write(refused)
      try undone.resolveWrite()
      #expect(undone.undo())
    }

    expectSameViews(try undone.viewsAfterTheWrite(), as: expected)
  }
}
