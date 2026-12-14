import Dispatch
import Foundation
import RcCreation
import Testing

private indirect enum CounterProbe: RemoteView {
  case counter(RemoteState<RemoteInt>)

  var body: some RemoteView { RemoteText("Counter: \(state.wrappedValue)") }

  var state: RemoteState<RemoteInt> {
    switch self {
    case .counter(let state): state
    }
  }
}

@Test func encodingIndirectStateLeavesTheCallersStateUninstalled() throws {
  let source = CounterProbe.counter(RemoteState<RemoteInt>(wrappedValue: 42))
  func refusesStateOutsideOwner() -> Bool {
    do {
      _ = try RemoteDocument(width: 100, height: 100) {
        RemoteText("Outside: \(source.state.wrappedValue)")
      }.encode()
      return false
    } catch {
      // An external client can still switch exhaustively over the released error cases.
      switch error {
      case .unsupportedContent:
        return true
      case .conflictingVariable, .expressionTooLong, .invalidDisplayScale, .invalidDocumentSize,
        .invalidFontWeight, .invalidFlexWeight, .invalidScrollOffset, .invalidPageCount,
        .scrollPositionReused, .invalidNumberFormat, .nonFiniteValue, .integerOutOfRange,
        .invalidImageSize, .canvasSizeOutsideCanvas, .wire:
        return false
      }
    }
  }
  #expect(refusesStateOutsideOwner())
  _ = try RemoteDocument(width: 100, height: 100) { source }.encode()
  #expect(refusesStateOutsideOwner())
}

private final class ConcurrentGate: @unchecked Sendable {
  private static let waitSeconds: Double = 10

  private let lock = NSLock()
  private var armed = false
  private var wasReleased = false
  let firstBody = DispatchSemaphore(value: 0)
  let releaseFirst = DispatchSemaphore(value: 0)

  func arm() {
    lock.lock()
    armed = true
    lock.unlock()
  }

  func waitForFirstCaller() -> Bool {
    firstBody.wait(timeout: .now() + Self.waitSeconds) == .success
  }

  func pauseFirstCaller() {
    lock.lock()
    let shouldPause = armed
    armed = false
    lock.unlock()
    if shouldPause {
      firstBody.signal()
      let released = releaseFirst.wait(timeout: .now() + Self.waitSeconds) == .success
      lock.lock()
      wasReleased = released
      lock.unlock()
    }
  }

  var finishedWithoutTimingOut: Bool {
    lock.lock()
    defer { lock.unlock() }
    return wasReleased
  }
}

private indirect enum ConcurrentCounterProbe: RemoteView {
  case counter(RemoteState<RemoteInt>, ConcurrentGate)

  var body: some RemoteView {
    let _ = gate.pauseFirstCaller()
    RemoteText("Counter: \(state.wrappedValue)")
  }

  var state: RemoteState<RemoteInt> {
    switch self {
    case .counter(let state, _): state
    }
  }

  var gate: ConcurrentGate {
    switch self {
    case .counter(_, let gate): gate
    }
  }
}

@Test func concurrentEncodingsKeepIndirectStateSlotsIsolated() async throws {
  let gate = ConcurrentGate()
  let source = ConcurrentCounterProbe.counter(RemoteState<RemoteInt>(wrappedValue: 42), gate)
  let docA = RemoteDocument(width: 100, height: 100) { source }
  let docB = RemoteDocument(width: 100, height: 100) {
    RemoteVStack(spacing: 0) {
      RemoteText("A preceding child allocates additional IDs")
      source
    }
  }
  let expectedA = try docA.encode()
  gate.arm()
  // The two encodes block on worker threads. Start A outside the cooperative executor so a
  // single-worker executor can still drive the overlap.
  let a = AsyncStream<Result<[UInt8], RemoteEncodingError>> { continuation in
    DispatchQueue.global().async {
      defer { continuation.finish() }
      do throws(RemoteEncodingError) {
        continuation.yield(.success(try docA.encode()))
      } catch {
        continuation.yield(.failure(error))
      }
    }
  }
  let bodyPaused = gate.waitForFirstCaller()
  if !bodyPaused { gate.releaseFirst.signal() }
  try #require(bodyPaused)
  do {
    defer { gate.releaseFirst.signal() }
    _ = try docB.encode()
  }
  var results = a.makeAsyncIterator()
  let actualA = try #require(await results.next()).get()
  #expect(gate.finishedWithoutTimingOut)
  #expect(actualA.elementsEqual(expectedA))
}
