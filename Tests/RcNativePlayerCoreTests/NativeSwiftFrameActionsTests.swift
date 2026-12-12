import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// `FrameActions`' rule: a `RUN_ACTION` acts once a walk, each later run starting from what its
/// first finished run found, and the walk keeps each finished run's effects in order.
@Suite struct NativeSwiftFrameActionsTests {
  typealias FrameActions = NativeSwiftDocumentSession.FrameActions

  /// The float the run writes, its value before the run, and the value the run writes.
  static let targetID = 940
  static let valueBeforeTheRun: Float = 4
  static let valueTheRunWrites: Float = 5
  /// A run action writing `targetID`.
  static let actions: [ParsedAction] = [
    .floatValue(targetID: targetID, value: valueTheRunWrites.bitPattern)
  ]
  /// The haptic types two runs play, so their order shows.
  static let firstRunHaptic = 1
  static let secondRunHaptic = 2

  /// The walk state of a document holding `targetID` at `valueBeforeTheRun`.
  static func walk() throws -> NativeSwiftDocumentSession.WalkState {
    try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, valueBeforeTheRun)
      document.root { _ in }
    }.liveState.walk
  }

  /// The walk's frame actions for one `RUN_ACTION`.
  static func frameActions() throws -> FrameActions {
    try #require(FrameActions(runActionCount: 1, walking: .frame))
  }

  /// A run after a finished one starts from what the first run found.
  @Test func aRunAfterAFinishedOneStartsFromWhatTheFirstFound() throws {
    var walk = try Self.walk()
    var frameActions = try Self.frameActions()
    let firstRunStart = frameActions.startRun(0, writing: Self.actions, in: &walk)
    walk.overrideFloat(Self.targetID, Self.valueTheRunWrites)
    frameActions.finishRun(0, firstRunStart: firstRunStart, effects: [])

    let secondRunStart = frameActions.startRun(0, writing: Self.actions, in: &walk)

    #expect(secondRunStart == nil)
    #expect(walk.tables.floats[Self.targetID] == Self.valueBeforeTheRun)
    #expect(!walk.overriddenFloats.contains(Self.targetID))
  }

  /// A run that did not finish keeps nothing: the next run starts from the walk as it is.
  @Test func aRunThatDidNotFinishKeepsNoStart() throws {
    var walk = try Self.walk()
    let frameActions = try Self.frameActions()
    _ = frameActions.startRun(0, writing: Self.actions, in: &walk)
    walk.overrideFloat(Self.targetID, Self.valueTheRunWrites)

    let nextRunStart = frameActions.startRun(0, writing: Self.actions, in: &walk)

    #expect(nextRunStart != nil)
    #expect(walk.tables.floats[Self.targetID] == Self.valueTheRunWrites)
  }

  /// A run that throws after a finished one gives the walk back what the first run found.
  @Test func anAbandonedRunAfterAFinishedOneGivesBackWhatTheFirstFound() throws {
    var walk = try Self.walk()
    var frameActions = try Self.frameActions()
    let firstRunStart = frameActions.startRun(0, writing: Self.actions, in: &walk)
    walk.overrideFloat(Self.targetID, Self.valueTheRunWrites)
    frameActions.finishRun(0, firstRunStart: firstRunStart, effects: [])
    let secondRunStart = frameActions.startRun(0, writing: Self.actions, in: &walk)
    walk.overrideFloat(Self.targetID, Self.valueTheRunWrites)

    frameActions.abandonRun(0, firstRunStart: secondRunStart, in: &walk)

    #expect(walk.tables.floats[Self.targetID] == Self.valueBeforeTheRun)
    #expect(!walk.overriddenFloats.contains(Self.targetID))
  }

  /// The walk keeps each finished run's effects after those of the runs before it.
  @Test func finishedRunsKeepTheirEffectsInOrder() throws {
    var frameActions = try Self.frameActions()

    frameActions.finishRun(
      0, firstRunStart: nil, effects: [.event(.haptic(type: Self.firstRunHaptic))])
    frameActions.finishRun(
      0, firstRunStart: nil, effects: [.event(.haptic(type: Self.secondRunHaptic))])

    let events = frameActions.effects.compactMap { effect -> NativeSwiftEvent? in
      if case .event(let event) = effect { event } else { nil }
    }
    #expect(events == [.haptic(type: Self.firstRunHaptic), .haptic(type: Self.secondRunHaptic)])
  }
}
