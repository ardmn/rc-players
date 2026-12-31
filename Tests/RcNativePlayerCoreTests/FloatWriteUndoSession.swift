import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// What a host or a frame does to a session before or after the refused write.
enum FloatWriteUndoStep: Sendable {
  case frame(Double)
  /// A write of the scenario's float that the player accepts.
  case write(Float, at: Double)
  case clear(at: Double)
  /// A host's own text at the id of the document's text.
  case overrideText(String)
  case clearText
  /// A frame laid out with this width of the measured box and of the content of the scroll.
  case measuredFrame(width: Float, at: Double)
  /// A drag to a position, and its release.
  case releaseScroll(from: Float, at: Double)
}

/// Everything a host sees of a session after one resolution, or what the session holds without one.
struct FloatWriteUndoView: Equatable {
  /// The stored fields of the snapshot, by their paths.
  let snapshot: [String: String]
  let floatBits: [Int: UInt32]
  let integers: [Int: Int]
  let texts: [Int: String]
  let colors: [Int: UInt32]
  let written: [String: NativeSwiftNamedValue]
  /// The stored fields of the session, by their paths; empty after a resolution.
  let state: [String: String]

  /// What `session` holds, without resolving it, and the `snapshot` it has just given.
  init(of session: NativeSwiftDocumentSession, snapshot: NativeSwiftDocumentSnapshot? = nil) {
    let held = session.currentValues()
    self.snapshot = snapshot.map(storedFields(of:)) ?? [:]
    floatBits = held.floats.mapValues(\.bitPattern)
    (integers, texts, colors) = (held.integers, held.texts, held.colors)
    written = Dictionary(
      uniqueKeysWithValues: session.writtenNamedValues().map { ($0.name, $0.value) })
    state = snapshot == nil ? storedState(of: session) : [:]
  }
}

/// All that `session` keeps for later but the undo itself, which is empty once used.
private func storedState(of session: NativeSwiftDocumentSession) -> [String: String] {
  let left = ["document", "namedVariableDeclarations", "stateLock", "writeUndo"]
  var state: [String: String] = [:]
  for child in Mirror(reflecting: session).children {
    guard let field = child.label, !left.contains(field) else { continue }
    for (path, text) in storedFields(of: child.value) { state[field + path] = text }
  }
  return state
}

/// A session of a scenario's document and what is done to it.
struct FloatWriteUndoSession {
  /// The wall clock at second 0 of every scenario.
  private static let startMillis: Int64 = 1_700_000_000_000
  private static let millisPerSecond = 1000.0

  let scenario: FloatWriteUndoScenario
  let session: NativeSwiftDocumentSession

  /// A session that has played the scenario's history.
  init(
    _ scenario: FloatWriteUndoScenario, limit: FloatWriteUndoScenario.Limit = .none
  ) throws {
    self.scenario = scenario
    session = try NativeSwiftDocumentSession.open(data: scenario.document(limit: limit))
    try play(scenario.history)
  }

  /// The wall clock `seconds` after the start, as `clock` tells it.
  static func wallClock(
    at seconds: Double, _ clock: FloatWriteUndoScenario.ClockOfWrite = .right
  ) -> NativeSwiftWallClock? {
    let secondsAhead: Double
    switch clock {
    case .right: secondsAhead = 0
    case .ahead: secondsAhead = 4000
    case .missing: return nil
    }
    let millis = Int64((seconds + secondsAhead) * millisPerSecond)
    return NativeSwiftWallClock(epochMillis: startMillis + millis)
  }

  @discardableResult
  func snapshot(
    at seconds: Double, measuredWidth: Float? = nil, isFrame: Bool = true,
    clock: FloatWriteUndoScenario.ClockOfWrite = .right
  ) throws -> NativeSwiftDocumentSnapshot {
    let measured = measuredWidth.map {
      [
        FloatWriteUndoDocument.measuredBoxID: NativeSwiftMeasuredSize(
          width: $0, height: FloatWriteUndoDocument.boxSide),
        FloatWriteUndoDocument.scrolledRowID: NativeSwiftMeasuredSize(
          width: $0, height: FloatWriteUndoDocument.boxSide,
          scroll: FloatWriteUndoDocument.scrollMeasurement(contentWidth: $0)),
      ]
    }
    return try session.snapshot(
      timeSeconds: seconds, wallClock: Self.wallClock(at: seconds, clock),
      measuredComponents: measured ?? [:], isFrame: isFrame)
  }

  /// Writes a value the player is about to refuse, without resolving it.
  func write(_ refused: Float) throws {
    try #require(
      session.setNamedValue(.float(refused), for: FloatWriteUndoDocument.floatName, undoably: true))
  }

  /// Resolves the document for the written value, as the player does before it refuses it.
  func resolveWrite() throws {
    try snapshot(
      at: scenario.writeSeconds, measuredWidth: scenario.measuredWidthOfWrite, isFrame: false,
      clock: scenario.clockOfWrite)
  }

  func undo() -> Bool { session.undoNamedFloatWrite() }

  /// Does `steps` and returns what the host sees after each that resolves the document.
  @discardableResult
  func play(_ steps: [FloatWriteUndoStep]) throws -> [FloatWriteUndoView] {
    try steps.compactMap { step in
      try play(step).map { FloatWriteUndoView(of: session, snapshot: $0) }
    }
  }

  /// What the host sees in the frames after the write.
  func viewsAfterTheWrite() throws -> [FloatWriteUndoView] { try play(scenario.later) }

  private func play(_ step: FloatWriteUndoStep) throws -> NativeSwiftDocumentSnapshot? {
    switch step {
    case .frame(let seconds):
      return try snapshot(at: seconds)
    case .write(let value, let seconds):
      try #require(
        session.setNamedValue(.float(value), for: FloatWriteUndoDocument.floatName))
      return try snapshot(at: seconds, isFrame: false)
    case .clear(let seconds):
      try #require(session.clearNamedValue(FloatWriteUndoDocument.floatName))
      return try snapshot(at: seconds, isFrame: false)
    case .overrideText(let text):
      try #require(session.setString(text, for: FloatWriteUndoDocument.textName))
      return nil
    case .clearText:
      try #require(session.clearNamedValue(FloatWriteUndoDocument.textName))
      return nil
    case .measuredFrame(let width, let seconds):
      return try snapshot(at: seconds, measuredWidth: width)
    case .releaseScroll(let position, let seconds):
      try release(from: position, at: seconds)
      return nil
    }
  }

  private func release(from position: Float, at seconds: Double) throws {
    try #require(session.setFloat(position, forID: FloatWriteUndoDocument.floatID))
    let settles = try session.releaseScroll(
      componentID: FloatWriteUndoDocument.scrolledRowID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
      measurement: FloatWriteUndoDocument.scrollMeasurement, timeSeconds: seconds)
    try #require(settles)
  }

  /// What the session holds now, without resolving it.
  var held: FloatWriteUndoView { FloatWriteUndoView(of: session) }
}

/// `views` are those of `expected`, frame by frame.
func expectSameViews(
  _ views: [FloatWriteUndoView], as expected: [FloatWriteUndoView],
  sourceLocation: SourceLocation = #_sourceLocation
) {
  #expect(views.count == expected.count, sourceLocation: sourceLocation)
  let differing = zip(views, expected).enumerated().filter { $0.element.0 != $0.element.1 }
  let first = differing.first.map { index, pair in
    "view \(index): \(differences(pair.0, pair.1))"
  }
  #expect(
    differing.isEmpty, "\(differing.map(\.offset)): \(first ?? "")",
    sourceLocation: sourceLocation)
}

/// Enough of the changed fields to find the first ones.
private let longestFieldReport = 600

private func differences(_ view: FloatWriteUndoView, _ expected: FloatWriteUndoView) -> String {
  func changed<Key: Comparable, Value: Equatable>(
    _ actual: [Key: Value], _ wanted: [Key: Value]
  ) -> String {
    Set(actual.keys).union(wanted.keys).sorted().filter { actual[$0] != wanted[$0] }
      .map { "\($0): \(actual[$0] as Any) for \(wanted[$0] as Any)" }.joined(separator: ", ")
  }
  return """
    snapshot [\(changed(view.snapshot, expected.snapshot).prefix(longestFieldReport))], \
    float bits [\(changed(view.floatBits, expected.floatBits))], \
    integers [\(changed(view.integers, expected.integers))], \
    texts [\(changed(view.texts, expected.texts))], \
    colours [\(changed(view.colors, expected.colors))], \
    written \(view.written) for \(expected.written), \
    state [\(changed(view.state, expected.state).prefix(longestFieldReport))]
    """
}
