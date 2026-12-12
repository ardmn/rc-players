import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Every frame-state field, read by reflection: a refused snapshot leaves it as it was, and an
/// unchanged refinement of the accepted instant leaves it as the accepted frame left it.
@Suite struct NativeSwiftFrameStateContractTests {
  typealias Matrix = FrameBoundaryMatrix
  typealias Boundary = NativeSwiftFrameBoundaryTests

  /// The nested values whose fields are listed one by one rather than as a whole.
  static let expandedFieldTypes: [Any.Type] = [
    NativeSwiftDocumentSession.WalkState.self, NativeSwiftDocumentSession.ValueTables.self,
    NativeSwiftDocumentSession.FrameFreshness.self,
  ]

  /// Each field of `state`, a frame state or a freshness, by its path (`walk.tables.floats`),
  /// described with every dictionary and set in a stable order.
  static func fieldDescriptions(of state: Any) -> [String: String] {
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

  /// Each field of `session`'s frame state and of its history's freshness (`history.freshness.…`),
  /// which holds whether the resolution is stale.
  static func frameFields(of session: NativeSwiftDocumentSession) -> [String: String] {
    let freshness = fieldDescriptions(of: session.history.freshness)
    return fieldDescriptions(of: session.liveState).merging(
      freshness.map { ("history.freshness.\($0.key)", $0.value) }, uniquingKeysWith: { $1 })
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
    #expect(session.history.frame?.start.frameTimeSeconds == Matrix.acceptedSeconds)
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
    let before = Self.frameFields(of: session)

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    let after = Self.frameFields(of: session)
    let changed = Self.changedFields(before, after)
    #expect(changed.isEmpty, "\(Self.differences(changed, before, after))")
  }

  /// The fields a measurement and the values and draws reading it live in.
  static let measuredFields: Set = [
    "publishedComponentValues", "walk.tables.floats", "walk.tables.integers", "frameDraws",
  ]

  /// An unchanged request at the accepted instant at other measurements, a paint of the accepted
  /// frame, loads the new measurement, as AndroidX's measure does, and leaves every other field of
  /// the frame state as the accepted frame left it.
  @Test(arguments: Matrix.State.allCases)
  func anUnchangedRefinementChangesOnlyTheMeasuredFields(_ state: Matrix.State) throws {
    let session = try Self.acceptedSession(state)
    let accepted = Self.frameFields(of: session)

    _ = try Matrix.frame(
      session, Matrix.acceptedSeconds, Matrix.acceptedWallClock, boxWidth: Matrix.Spec.shownWidth)

    let refined = Self.frameFields(of: session)
    let changed = Self.changedFields(accepted, refined)
    #expect(
      Set(changed).isSubset(of: Self.measuredFields),
      "\(Self.differences(changed, accepted, refined))")
    #expect(session.liveState.publishedComponentValues == [Matrix.Spec.shownWidth])
  }


  // MARK: A walk state's slice

  /// The names of `value`'s fields whose type is `fieldType`.
  static func fieldNames(of value: Any, ofType fieldType: Any.Type) -> [String] {
    Mirror(reflecting: value).children.compactMap { child in
      type(of: child.value) == fieldType ? child.label : nil
    }
  }

  /// A slice records every id set of the walk state and every per-id override, so a field added
  /// to `WalkState` without being added to `Slice` fails here rather than escaping a restore.
  @Test func aSliceRecordsEveryIDSetAndOverrideOfTheWalkState() throws {
    let walk = try Self.acceptedSession(.counter).liveState.walk
    let slice = walk.slice(at: Self.undeclaredValueID)

    let idSets = Self.fieldNames(of: walk, ofType: Set<Int>.self)
    let overrides =
      Self.fieldNames(of: walk, ofType: [Int: String].self)
      + Self.fieldNames(of: walk, ofType: [Int: Int64].self)
      + Self.fieldNames(of: walk, ofType: [Int: [Float]].self)
    let sliceOverrides =
      Self.fieldNames(of: slice, ofType: String?.self)
      + Self.fieldNames(of: slice, ofType: Int64?.self)
      + Self.fieldNames(of: slice, ofType: [Float]?.self)

    #expect(slice.records.count == idSets.count, "\(idSets)")
    #expect(sliceOverrides.count == overrides.count, "\(overrides) vs \(sliceOverrides)")
  }

  // MARK: The accepted-frame history

  /// The accepted frame's snapshot, if `session`'s history would reuse it for a frame at the
  /// accepted instant with the frame's own measurements.
  static func reusedSnapshot(_ session: NativeSwiftDocumentSession) -> NativeSwiftDocumentSnapshot?
  {
    session.history.unchangedFrame?.reusableSnapshot(
      timeSeconds: Matrix.acceptedSeconds,
      wallClockReading: session.wallClockReading(Matrix.acceptedWallClock),
      measuredComponents: session.history.frame?.measuredComponents ?? [:],
      bindings: session.document.componentValues, stillAt: { false })
  }

  /// A request is at the accepted frame's instant only at its time with the wall-clock fields the
  /// document reads.
  @Test func aRequestIsAtTheAcceptedInstantOnlyAtItsTimeAndReadWallClock() throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.history.frame)

    let atTheInstant = frame.isAt(
      timeSeconds: Matrix.acceptedSeconds,
      wallClockReading: session.wallClockReading(Matrix.acceptedWallClock))
    let atALaterTime = frame.isAt(
      timeSeconds: Matrix.laterSeconds,
      wallClockReading: session.wallClockReading(Matrix.acceptedWallClock))

    #expect(atTheInstant)
    #expect(!atALaterTime)
  }


  /// The accepted snapshot is reused at its instant until something a frame reads changes.
  @Test func aChangeStopsTheReuseOfTheAcceptedSnapshot() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(Self.reusedSnapshot(session) != nil)

    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    #expect(Self.reusedSnapshot(session) == nil)
  }

  /// A frame that throws leaves the history as it was: the accepted frame and the changed flag.
  @Test func aRefusedFrameLeavesTheHistoryAsItWas() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
    let frame = session.history.frame
    #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    #expect(session.history.frame === frame)
    #expect(session.history.changed)
  }

  /// Accepting a frame makes it the accepted frame and clears the changed flag.
  @Test func publishingAFrameStartsTheHistoryAfresh() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)

    let frame = try #require(session.history.frame)
    #expect(!session.history.changed)
    #expect(frame.start.frameTimeSeconds == Matrix.laterSeconds)
  }


  // MARK: Host writes

  /// An id no document here declares, for the writes that take any id.
  static let undeclaredValueID = 791
  static let writtenValue: Float = 5
  static let writtenText = "written"
  static let writtenLong: Int64 = 5
  static let writtenFloatArray: [Float] = [1, 2]
  static let writtenDensity: Float = 2
  static let writtenFontScale: Float = 1.5
  /// A first paint other than `reportAChange`'s.
  static let writtenFirstPaintSeconds = 0.25

  /// One of each kind of `ValueWrite`.
  enum ValueWriteKind: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case float, integer, text, color, long, floatArray
    case actionFloat, actionInteger, actionText
    case clear, theme, density, firstPaint, visibilityAnimations, layoutFloats, scroll

    var testDescription: String { rawValue }

    /// The write, on `session`'s document with `Matrix.declareHostRegisters`.
    func write(on session: NativeSwiftDocumentSession) throws
      -> NativeSwiftDocumentSession.ValueWrite
    {
      let spec = NativeSwiftFrameStateContractTests.self
      let valueID = spec.undeclaredValueID
      switch self {
      case .float: return .hostValue(.float(spec.writtenValue), at: Matrix.hostFloatID)
      case .integer:
        return .hostValue(.integer(Matrix.hostIntegerWritten), at: Matrix.hostIntegerID)
      case .text: return .hostValue(.text(spec.writtenText), at: Matrix.hostTextID)
      case .color: return .hostValue(.color(Matrix.hostColorWritten), at: Matrix.hostColorID)
      case .long: return .hostValue(.long(spec.writtenLong), at: valueID)
      case .floatArray: return .hostValue(.floatArray(spec.writtenFloatArray), at: valueID)
      case .actionFloat: return .actionFloat(spec.writtenValue, at: valueID)
      case .actionInteger: return .actionInteger(Matrix.hostIntegerWritten, at: valueID)
      case .actionText: return .actionText(spec.writtenText, at: Matrix.hostTextID)
      case .clear: return .clear(try #require(session.namedVariable(for: Matrix.hostFloatName)))
      case .theme: return .theme(NativeSwiftTheme.dark)
      case .density: return .density(spec.writtenDensity, fontScale: spec.writtenFontScale)
      case .firstPaint: return .firstPaint(spec.writtenFirstPaintSeconds)
      case .visibilityAnimations: return .visibilityAnimations(enabled: false)
      case .layoutFloats: return .layoutFloats([valueID: spec.writtenValue])
      case .scroll:
        return .scroll(
          settles: NativeSwiftSettlingScrolls(), positions: [valueID: spec.writtenValue])
      }
    }
  }

  /// Every host write that changes the live state marks the accepted frame changed, so the next
  /// request at its instant is a new frame that shows the write.
  @Test(arguments: ValueWriteKind.allCases)
  func aHostWriteMarksTheAcceptedFrameChanged(_ kind: ValueWriteKind) throws {
    let session = try Self.acceptedSession(.counter)
    if kind == .clear {
      #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
      _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    #expect(session.writeAsHost(try kind.write(on: session)))

    #expect(session.history.changed)
  }

  /// A write that changes nothing a frame reads leaves the accepted frame unchanged: a layout
  /// float equal to the value the live state holds.
  @Test func aWriteThatChangesNothingLeavesTheAcceptedFrameUnchanged() throws {
    let session = try Self.acceptedSession(.counter)
    let liveValue = try #require(session.liveState.walk.tables.floats[Matrix.hostFloatID])

    #expect(!session.writeAsHost(.layoutFloats([Matrix.hostFloatID: liveValue])))

    #expect(!session.history.changed)
  }

  /// An instant after the accepted one at which the flung scroll still settles.
  static let refusedMidSettleSeconds = 1.02

  /// A frame refused while a scroll settles leaves the history as it was: the accepted frame and
  /// the changed flag.
  @Test func aRefusedFrameDuringASettleLeavesTheHistoryAsItWas() throws {
    typealias Scroll = NativeSwiftFrameBoundaryTests
    let session = try NativeSwiftDocumentSession.open(
      data: Scroll.refusableSettlingScrollDocument)
    let box = Scroll.scrollBox(height: Scroll.firstScrollBoxHeight)
    _ = try session.snapshot(timeSeconds: Scroll.firstScrollFrameSeconds, measuredComponents: box)
    _ = try session.releaseScroll(
      componentID: Scroll.settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: Scroll.flingVelocity),
      measurement: Scroll.settlingScrollMeasurement,
      timeSeconds: Scroll.earlierAcceptedScrollSeconds)
    _ = try session.snapshot(timeSeconds: Scroll.acceptedSeconds, measuredComponents: box)
    #expect(session.setFloat(Scroll.refusingFontSize, forID: Scroll.fontSizeID))
    let (frameBefore, changedBefore) = (session.history.frame, session.history.changed)

    #expect(throws: (any Error).self) {
      try session.snapshot(timeSeconds: Self.refusedMidSettleSeconds, measuredComponents: box)
    }

    #expect(session.history.frame === frameBefore)
    #expect(session.history.changed == changedBefore)
  }


  // MARK: Table copies

  /// Whether `lhs` and `rhs` share one storage. A dictionary is one reference to its storage, so
  /// a copy nothing wrote to still holds the original's.
  static func sharesStorage<Key, Value>(_ lhs: [Key: Value], _ rhs: [Key: Value]) -> Bool {
    unsafeBitCast(lhs, to: UnsafeRawPointer.self) == unsafeBitCast(rhs, to: UnsafeRawPointer.self)
  }

  /// The tables of `walk` that share no storage with those of `original`, by name.
  static func copiedTables(
    _ walk: NativeSwiftDocumentSession.WalkState,
    from original: NativeSwiftDocumentSession.WalkState
  ) -> [String] {
    let (copy, tables) = (walk.tables, original.tables)
    let tablesByName: [(name: String, shared: Bool)] = [
      ("floats", sharesStorage(copy.floats, tables.floats)),
      ("integers", sharesStorage(copy.integers, tables.integers)),
      ("colors", sharesStorage(copy.colors, tables.colors)),
      ("matrices", sharesStorage(copy.matrices, tables.matrices)),
    ]
    return tablesByName.filter { !$0.shared }.map(\.name)
  }

  /// Storing the particle values a walk state already holds writes no table, so it copies none.
  @Test func storingUnchangedParticleValuesCopiesNoTable() throws {
    let session = try Self.acceptedSession(.particle)
    let start = try #require(session.history.frame).start.walk

    let withParticles = start.withParticles([Boundary.particlePositionID], from: start.tables)

    #expect(Self.copiedTables(withParticles, from: start).isEmpty)
  }

  /// Storing a moved particle value writes, and so copies, the float table alone.
  @Test func storingAMovedParticleValueCopiesOnlyTheFloatTable() throws {
    let session = try Self.acceptedSession(.particle)
    let start = try #require(session.history.frame).start.walk
    var moved = start.tables
    moved.floats[Boundary.particlePositionID] = Boundary.hostParticleWrite

    let withParticles = start.withParticles([Boundary.particlePositionID], from: moved)

    #expect(Self.copiedTables(withParticles, from: start) == ["floats"])
  }
}
