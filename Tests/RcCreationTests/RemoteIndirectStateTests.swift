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
  let inspectOutsideOwner = {
    try RemoteDocument(width: 100, height: 100) {
      RemoteText("Outside: \(source.state.wrappedValue)")
    }.encode()
  }
  #expect(throws: RemoteEncodingError.self) { try inspectOutsideOwner() }
  _ = try RemoteDocument(width: 100, height: 100) { source }.encode()
  #expect(throws: RemoteEncodingError.self) { try inspectOutsideOwner() }
}

private final class ConcurrentGate: @unchecked Sendable {
  private let lock = NSLock()
  private var armed = false
  let firstBody = DispatchSemaphore(value: 0)
  let releaseFirst = DispatchSemaphore(value: 0)

  func arm() {
    lock.lock()
    armed = true
    lock.unlock()
  }

  func waitForFirstCaller() -> Bool {
    firstBody.wait(timeout: .now() + 10) == .success
  }

  func pauseFirstCaller() {
    lock.lock()
    let shouldPause = armed
    armed = false
    lock.unlock()
    if shouldPause {
      firstBody.signal()
      _ = releaseFirst.wait(timeout: .now() + 10)
    }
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
  let a = Task.detached { try docA.encode() }
  let bodyPaused = gate.waitForFirstCaller()
  if !bodyPaused { gate.releaseFirst.signal() }
  try #require(bodyPaused)
  do {
    defer { gate.releaseFirst.signal() }
    _ = try docB.encode()
  }
  let actualA = try await a.value
  #expect(actualA.elementsEqual(expectedA))
}
