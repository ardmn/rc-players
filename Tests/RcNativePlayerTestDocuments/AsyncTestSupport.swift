import Foundation
import Testing

/// The one wait every test suite of the package uses (the UIKit and the SwiftUI overlay suites both
/// depend on this target).
///
/// Returns once `condition` holds, yielding the main actor to the tasks it waits on; fails the test
/// once it has waited `seconds` without the condition holding, and stops when the test is
/// cancelled. Tests wait on observable state this way (a waiter count, a recorded call), never on a
/// number of turns or a sleep. A timeout is reported at the caller's `sourceLocation`.
///
/// The budget counts only time this wait could run. Main-actor tests share one thread, and another
/// suite can block it: on a freshly booted simulator, UIKit's first `UIScreen` use waited 65 s on
/// SpringBoard (yschimke/rc-players#979 CI). A gap between two turns longer than `maxCountedGap`
/// is that kind of stall, not this wait's, so it counts as `maxCountedGap`. A hard cap of
/// `hardCapFactor` times `seconds` of real time still ends a wait that stalls again and again, so a
/// regression that blocks every turn fails instead of stretching the budget without end. One stall
/// takes all of it but `seconds`, however long it was: what this wait is for may need the main actor
/// after the tests that held it. The clock is the monotonic
/// uptime, so a wall-clock change cannot end it early either; `now` is injectable so tests can pin
/// the budget without sleeping.
@MainActor
public func waitUntil(
  _ what: @autoclosure () -> String, within seconds: TimeInterval = 30,
  now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
  sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) async throws {
  var waited: TimeInterval = 0
  var last = now()
  var realTime: TimeInterval = 0
  while !condition() {
    try Task.checkCancellation()
    let current = now()
    waited += min(current - last, maxCountedGap)
    realTime += min(current - last, seconds * (hardCapFactor - 1))
    last = current
    try #require(
      waited < seconds, "timed out waiting until \(what())", sourceLocation: sourceLocation)
    try #require(
      realTime < seconds * hardCapFactor, "still waiting until \(what()) after the hard cap",
      sourceLocation: sourceLocation)
    await Task.yield()
  }
}

/// The most one gap between two turns of `waitUntil` counts toward its budget. A longer gap means
/// the main actor was blocked by other work; far above a turn on a loaded runner (milliseconds).
public let maxCountedGap: TimeInterval = 1

/// How many times its budget of real time a `waitUntil` may take, stalls included; one stall counts
/// as no more than all of it but the budget.
public let hardCapFactor: TimeInterval = 10
