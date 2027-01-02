import Foundation
import RcNativePlayerTestDocuments
import Testing

/// `waitUntil` fails a wait that makes no progress, but not one whose main actor was blocked by
/// other work (CI on #979: UIKit's first use blocked the main thread for 65 s). A scripted clock
/// stands in for time, so no test sleeps.
@MainActor
@Suite struct AsyncTestSupportTests {
  /// A clock that moves by the next step on each read, and by the last step once they run out, so
  /// a wait that never ends still sees time pass.
  private final class ScriptedClock {
    private var time: TimeInterval = 0
    private var steps: [TimeInterval]
    private var lastStep: TimeInterval = 0
    init(steps: [TimeInterval]) { self.steps = steps }
    func read() -> TimeInterval {
      if !steps.isEmpty { lastStep = steps.removeFirst() }
      time += lastStep
      return time
    }
  }

  /// A stall far longer than the budget, followed by the condition holding, passes.
  @Test func aStallOfTheMainActorDoesNotUseUpTheBudget() async throws {
    let clock = ScriptedClock(steps: [0, 120, 120, 0.001])
    var turns = 0
    try await waitUntil("three turns", within: 30, now: clock.read) {
      turns += 1
      return turns == 4
    }
  }

  /// One stall past the hard cap, whenever it comes, counts as one second of the budget, and turns of
  /// half a second use up the rest. Of the hard cap it leaves the budget too: one more stall of that
  /// length ends the wait there.
  @Test(arguments: [
    (budget: 30, nextSteps: 0.5, lastTurn: 59), (budget: 10, nextSteps: 0.5, lastTurn: 19),
    (budget: 30, nextSteps: 30, lastTurn: 3),
  ])
  func aStallPastTheHardCapLeavesTheBudget(
    budget: TimeInterval, nextSteps: TimeInterval, lastTurn: Int
  ) async {
    let pastTheHardCap: TimeInterval = 400
    let clock = ScriptedClock(steps: [0, 0.5, pastTheHardCap, nextSteps])
    var turns = 0
    await withKnownIssue("the wait ends without the condition") {
      try await waitUntil("never", within: budget, now: clock.read) {
        turns += 1
        return false
      }
    }
    #expect(turns == lastTurn)
  }

  /// Stalls on every turn still end at the hard cap: ten times the budget.
  @Test(arguments: [(stall: 60, lastTurn: 5), (stall: 150, lastTurn: 2), (stall: 400, lastTurn: 2)])
  func stallsOnEveryTurnEndAtTheHardCap(stall: TimeInterval, lastTurn: Int) async {
    let clock = ScriptedClock(steps: [0, stall])
    var turns = 0
    await withKnownIssue("the wait reaches the hard cap") {
      try await waitUntil("never", within: 30, now: clock.read) {
        turns += 1
        return false
      }
    }
    // Each stall counts 1 s toward the budget, and at most 270 s of the 300 of the hard cap.
    #expect(turns == lastTurn)
  }

  /// Steady turns with no progress fail once they add up to the budget.
  @Test func aWaitWithNoProgressFailsAtItsBudget() async {
    let clock = ScriptedClock(steps: [0] + Array(repeating: 0.5, count: 100))
    var turns = 0
    await withKnownIssue("the wait times out") {
      try await waitUntil("never", within: 10, now: clock.read) {
        turns += 1
        return false
      }
    }
    // 10 s of 0.5 s turns: the 20th turn reaches the budget.
    #expect(turns == 20)
  }
}
