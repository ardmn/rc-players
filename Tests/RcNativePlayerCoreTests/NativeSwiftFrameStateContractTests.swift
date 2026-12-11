import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame state's contract, over every field it has, read by reflection so a field added later
/// is covered too: a refused snapshot leaves each field as it was, and a repeat of the accepted
/// instant with nothing changed leaves each field as the accepted frame left it.
@Suite struct NativeSwiftFrameStateContractTests {
  typealias Matrix = FrameBoundaryMatrix
  typealias Boundary = NativeSwiftFrameBoundaryTests
  typealias FrameState = NativeSwiftDocumentSession.FrameState

  /// The nested values whose fields are listed one by one rather than as a whole.
  static let expandedFieldTypes: [Any.Type] = [
    NativeSwiftDocumentSession.WalkState.self, NativeSwiftDocumentSession.ValueTables.self,
  ]

  /// Each field of `state` by its path (`walk.tables.floats`), described with every dictionary
  /// and set in a stable order.
  static func fieldDescriptions(of state: FrameState) -> [String: String] {
    var fields: [String: String] = [:]
    func add(_ value: Any, at path: String) {
      let mirror = Mirror(reflecting: value)
      guard expandedFieldTypes.contains(where: { $0 == mirror.subjectType }) || path.isEmpty else {
        fields[path] = stableDescription(of: value)
        return
      }
      for child in mirror.children {
        let label = child.label ?? "?"
        add(child.value, at: path.isEmpty ? label : "\(path).\(label)")
      }
    }
    add(state, at: "")
    return fields
  }

  /// `value` described through its reflection, a dictionary's entries and a set's members sorted.
  static func stableDescription(of value: Any) -> String {
    let mirror = Mirror(reflecting: value)
    let children = mirror.children.map { child in
      "\(child.label.map { "\($0): " } ?? "")\(stableDescription(of: child.value))"
    }
    switch mirror.displayStyle {
    case .dictionary, .set: return "[\(children.sorted().joined(separator: ", "))]"
    case .struct, .class, .tuple, .enum, .optional, .collection:
      return children.isEmpty
        ? String(describing: value) : "\(mirror.subjectType)(\(children.joined(separator: ", ")))"
    default: return String(describing: value)
    }
  }

  /// The fields whose descriptions differ between `before` and `after`.
  static func changedFields(_ before: [String: String], _ after: [String: String]) -> [String] {
    Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }.sorted()
  }

  /// Each of `fields` with its description before and after, for a failure message.
  static func differences(
    _ fields: [String], _ before: [String: String], _ after: [String: String]
  ) -> [String] {
    fields.map { "\($0): \(before[$0] ?? "absent") -> \(after[$0] ?? "absent")" }
  }

  /// A session of `state`'s document, refusable, at its accepted frame, which it walked.
  static func acceptedSession(_ state: Matrix.State) throws -> NativeSwiftDocumentSession {
    let session = try NativeSwiftDocumentSession.open(
      data: Matrix.document(state, .hostFloatWrite, refusable: true))
    state.prepare(session)
    _ = try Matrix.frame(session, Matrix.firstSeconds, Matrix.firstWallClock)
    reportAChange(to: session)
    _ = try Matrix.frame(session, Matrix.acceptedSeconds, Matrix.acceptedWallClock)
    #expect(session.history.frame?.frameTimeSeconds == Matrix.acceptedSeconds)
    return session
  }

  /// A host call that changes nothing a frame reads but makes the next snapshot walk: it pins the
  /// first paint where the first frame latched it.
  static func reportAChange(to session: NativeSwiftDocumentSession) {
    session.setFirstPaintTime(Matrix.firstSeconds)
  }

  /// A snapshot that throws leaves every field of the frame state as it was before it.
  @Test(arguments: Matrix.State.allCases)
  func aRefusedSnapshotLeavesEveryFieldAsItWas(_ state: Matrix.State) throws {
    let session = try Self.acceptedSession(state)
    #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))
    let before = Self.fieldDescriptions(of: session.state)

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    let after = Self.fieldDescriptions(of: session.state)
    let changed = Self.changedFields(before, after)
    #expect(changed.isEmpty, "\(Self.differences(changed, before, after))")
  }

  /// A repeat of the accepted instant with nothing changed leaves every field of the frame state
  /// as the accepted frame left it.
  @Test(arguments: Matrix.State.allCases)
  func aRepeatLeavesEveryFieldAsTheAcceptedFrameDid(_ state: Matrix.State) throws {
    let session = try Self.acceptedSession(state)
    let accepted = Self.fieldDescriptions(of: session.state)

    Self.reportAChange(to: session)
    _ = try Matrix.frame(session, Matrix.acceptedSeconds, Matrix.acceptedWallClock)

    let repeated = Self.fieldDescriptions(of: session.state)
    let changed = Self.changedFields(accepted, repeated)
    #expect(changed.isEmpty, "\(Self.differences(changed, accepted, repeated))")
  }

  // MARK: The accepted-frame history

  /// The accepted frame's snapshot, if `session`'s history would reuse it for a frame at the
  /// accepted instant with the frame's own measurements.
  static func reusedSnapshot(_ session: NativeSwiftDocumentSession) -> NativeSwiftDocumentSnapshot? {
    session.history.reusableSnapshot(
      timeSeconds: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock,
      measuredComponents: session.history.frame?.measuredComponents ?? [:],
      bindings: session.document.componentValues, stillAt: { false })
  }

  /// A repeat starts from the accepted frame's start only at its time with its wall clock.
  @Test func aRepeatStartsOnlyAtTheAcceptedTimeAndWallClock() throws {
    let history = try Self.acceptedSession(.counter).history

    let atTheInstant = history.startForRepeat(
      at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock)
    let atANewWallClock = history.startForRepeat(
      at: Matrix.acceptedSeconds, wallClock: Matrix.laterWallClock)
    let atALaterTime = history.startForRepeat(
      at: Matrix.laterSeconds, wallClock: Matrix.acceptedWallClock)

    #expect(atTheInstant != nil)
    #expect(atANewWallClock == nil)
    #expect(atALaterTime == nil)
  }

  /// The accepted snapshot is reused at its instant until something a frame reads changes.
  @Test func aChangeStopsTheReuseOfTheAcceptedSnapshot() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(Self.reusedSnapshot(session) != nil)

    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    #expect(Self.reusedSnapshot(session) == nil)
  }

  /// A frame that throws leaves the history as it was: the accepted frame, the repeat start with
  /// the host's writes since, and the changed flag.
  @Test func aRefusedFrameLeavesTheHistoryAsItWas() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
    let frame = session.history.frame
    let repeatStart = try #require(
      session.history.startForRepeat(
        at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
    #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))
    let repeatStartBeforeTheFrame = Self.fieldDescriptions(
      of: try #require(
        session.history.startForRepeat(
          at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock)))

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    let repeatStartAfterTheFrame = try #require(
      session.history.startForRepeat(
        at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
    #expect(session.history.frame === frame)
    #expect(session.history.changed)
    #expect(Self.fieldDescriptions(of: repeatStartAfterTheFrame) == repeatStartBeforeTheFrame)
    #expect(Self.fieldDescriptions(of: repeatStart) != repeatStartBeforeTheFrame)
  }

  /// Accepting a frame makes its start the repeat start, dropping host writes made before it,
  /// and clears the changed flag.
  @Test func publishingAFrameStartsTheHistoryAfresh() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)

    let frame = try #require(session.history.frame)
    let repeatStart = try #require(
      session.history.startForRepeat(at: Matrix.laterSeconds, wallClock: Matrix.laterWallClock))
    #expect(!session.history.changed)
    #expect(Self.fieldDescriptions(of: repeatStart) == Self.fieldDescriptions(of: frame.start))
  }

  /// The particle's value its second step reaches, where `probeRefusedOnTheSecondStepDocument`
  /// divides by zero: the first frame steps it to 1, a probe's step to 2.
  static let particleAfterTwoSteps: Float = 2
  static let refusedReciprocalID = 790

  /// A moving particle and `1 / (particle - particleAfterTwoSteps)`, which refuses the walk that
  /// steps the particle a second time.
  static let probeRefusedOnTheSecondStepDocument = ResolutionTestDocument.data { document in
    Matrix.declareMovingParticle(document)
    document.floatExpression(
      refusedReciprocalID,
      [
        .literal(1), .variable(Boundary.particlePositionID), .literal(particleAfterTwoSteps),
        .subtract, .divide,
      ])
    document.root { _ in }
  }

  /// A probe that throws changes nothing, the accepted frame's standing included: a snapshot after
  /// it may reuse the frame.
  @Test func aRefusedProbeLeavesTheAcceptedFrameCurrent() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.probeRefusedOnTheSecondStepDocument)
    _ = try session.snapshot(timeSeconds: Matrix.acceptedSeconds)
    #expect(!session.history.changed)

    #expect(throws: (any Error).self) { try session.probeValues(timeSeconds: Matrix.laterSeconds) }

    #expect(!session.history.changed)
  }
}
