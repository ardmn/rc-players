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
  ]

  /// Each field of `state`, a frame state, by its path (`walk.tables.floats`),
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

  /// Each field of `session`'s live frame state.
  static func frameFields(of session: NativeSwiftDocumentSession) -> [String: String] {
    fieldDescriptions(of: session.liveState)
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
    #expect(session.accepted?.start.frameTimeSeconds == Matrix.acceptedSeconds)
    return session
  }

  /// A host call that changes nothing a frame reads but makes the next snapshot walk: it turns
  /// the visibility animations, which no matrix document plays, the other way.
  static func reportAChange(to session: NativeSwiftDocumentSession) {
    session.setVisibilityAnimationsEnabled(!session.liveState.visibilityTracker.animationsEnabled)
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
    let sliceOptionals =
      Self.fieldNames(of: slice, ofType: String?.self)
      + Self.fieldNames(of: slice, ofType: Int64?.self)
      + Self.fieldNames(of: slice, ofType: [Float]?.self)
    let sliceOverrides = sliceOptionals.filter { $0.hasSuffix("Override") }

    #expect(slice.records.count == idSets.count, "\(idSets)")
    #expect(sliceOverrides.count == overrides.count, "\(overrides) vs \(sliceOverrides)")
  }

  /// A slice that differs from another in any one field a frame reads does not read as the same,
  /// so a field added to `Slice` without its comparison fails here. The first record only says
  /// what `beginFrame` restores, so it is not compared.
  @Test func aSliceThatDiffersInAnyFieldDoesNotReadAsTheSame() throws {
    typealias Slice = NativeSwiftDocumentSession.WalkState.Slice
    let anyText = "moved"
    let anyLong: Int64 = 7
    let anyFloats: [Float] = [1]
    let anyFloat: Float = 3
    let walk = try Self.acceptedSession(.counter).liveState.walk
    let slice = walk.slice(at: Self.undeclaredValueID)
    var walkWithAValue = walk
    walkWithAValue.tables.floats[Self.undeclaredValueID] = anyFloat
    var movedRecords = slice.records  // lint-ok: R22 mutated through its subscript
    movedRecords[1].toggle()
    let differingIn: [String: Slice] = [
      "values": walkWithAValue.slice(at: Self.undeclaredValueID),
      "frameStartText": Slice(
        values: slice.values, frameStartText: anyText, textOverride: slice.textOverride,
        longOverride: slice.longOverride, floatArrayOverride: slice.floatArrayOverride,
        records: slice.records),
      "textOverride": Slice(
        values: slice.values, frameStartText: slice.frameStartText, textOverride: anyText,
        longOverride: slice.longOverride, floatArrayOverride: slice.floatArrayOverride,
        records: slice.records),
      "longOverride": Slice(
        values: slice.values, frameStartText: slice.frameStartText,
        textOverride: slice.textOverride, longOverride: anyLong,
        floatArrayOverride: slice.floatArrayOverride, records: slice.records),
      "floatArrayOverride": Slice(
        values: slice.values, frameStartText: slice.frameStartText,
        textOverride: slice.textOverride, longOverride: slice.longOverride,
        floatArrayOverride: anyFloats, records: slice.records),
      "records": Slice(
        values: slice.values, frameStartText: slice.frameStartText,
        textOverride: slice.textOverride, longOverride: slice.longOverride,
        floatArrayOverride: slice.floatArrayOverride, records: movedRecords),
    ]

    let fields = Set(Mirror(reflecting: slice).children.compactMap(\.label))
    #expect(Set(differingIn.keys) == fields)
    for (field, differing) in differingIn {
      #expect(!differing.readsAsTheSame(as: slice), "\(field)")
      #expect(!slice.readsAsTheSame(as: differing), "\(field)")
    }
  }

  // MARK: The accepted frame's inputs

  /// The inputs of a request at the accepted frame's instant, or at `timeSeconds`, with its
  /// wall clock and measurements.
  static func inputsAtTheAcceptedInstant(
    _ session: NativeSwiftDocumentSession, timeSeconds: TimeInterval? = nil
  ) -> NativeSwiftDocumentSession.FrameInputs {
    let start = session.accepted?.start
    return session.frameInputs(
      timeSeconds: timeSeconds ?? start?.frameTimeSeconds ?? 0, wallClock: start?.frameWallClock,
      measuredComponents: session.accepted?.measuredComponents ?? [:])
  }

  /// A request is the accepted frame only at its time with the wall-clock fields the document
  /// reads.
  @Test func aRequestIsTheAcceptedFrameOnlyAtItsTimeAndReadWallClock() throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.accepted)

    let atTheInstant = Self.inputsAtTheAcceptedInstant(session)
    let atALaterTime = Self.inputsAtTheAcceptedInstant(session, timeSeconds: Matrix.laterSeconds)

    #expect(frame.inputs == atTheInstant)
    #expect(frame.inputs != atALaterTime)
  }

  /// A still frame is reused at a later time when only the time differs (design: static reuse),
  /// so a measurement the document binds no value to, even a NaN one, does not defeat it.
  @Test func aStillFrameIsReusedWhateverItsUnboundMeasurementHolds() throws {
    let unboundComponentID = 42
    let unboundNaNMeasurement = [
      unboundComponentID: NativeSwiftMeasuredSize(width: .nan, height: .nan)
    ]
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { _ in }
    _ = try session.snapshot(timeSeconds: 0, measuredComponents: unboundNaNMeasurement)
    let frame = try #require(session.accepted)

    _ = try session.snapshot(
      timeSeconds: Matrix.laterSeconds, measuredComponents: unboundNaNMeasurement)

    #expect(!frame.dependsOnTime)
    #expect(session.accepted === frame)
  }

  /// A request at the accepted instant is the accepted frame until something a frame reads
  /// changes.
  @Test func aChangeMakesTheNextRequestANewFrame() throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.accepted)

    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    #expect(frame.inputs != Self.inputsAtTheAcceptedInstant(session))
  }

  /// A frame that throws leaves the accepted frame and the live state's revision as they were.
  @Test func aRefusedFrameLeavesTheAcceptedFrameAndTheRevision() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
    #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))
    let (frame, revision) = (session.accepted, session.liveState.revision)

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    #expect(session.accepted === frame)
    #expect(session.liveState.revision == revision)
  }

  /// An accepted frame's inputs hold the revision it was computed at.
  @Test func anAcceptedFrameHoldsTheRevisionItWasComputedAt() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)

    let frame = try #require(session.accepted)
    #expect(frame.inputs.revision == session.liveState.revision)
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
  /// A first paint other than the one the first frame latched.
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

  /// Every host write that changes the live state makes the next request at the accepted instant
  /// a new frame, which shows the write. The first paint counts only where a marquee reads it:
  /// `NativeSwiftFrameBoundaryTests` pins it under a marquee.
  @Test(arguments: ValueWriteKind.allCases.filter { $0 != .firstPaint })
  func aHostWriteThatChangesTheStateMakesTheNextRequestANewFrame(_ kind: ValueWriteKind) throws {
    let session = try Self.acceptedSession(.counter)
    if kind == .clear {
      #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
      _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    let frame = try #require(session.accepted)

    #expect(session.writeAsHost(try kind.write(on: session)))

    #expect(frame.inputs != Self.inputsAtTheAcceptedInstant(session))
  }

  /// A host write of the value an id already holds, after a write of another value, leaves the
  /// next request at the accepted instant the accepted frame: the result counts, not the writes.
  @Test func aWriteBackToTheFramesValueLeavesTheAcceptedFrame() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    let frame = try #require(session.accepted)

    #expect(session.setFloat(Self.writtenValue, for: Matrix.hostFloatName))
    #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))

    #expect(frame.inputs == Self.inputsAtTheAcceptedInstant(session))
  }

  /// A host setting written again with the value it holds, or refused, leaves the next request at
  /// the accepted instant the accepted frame (design invariant 7).
  @Test(arguments: UnchangedSetting.allCases)
  func aHostSettingThatChangesNothingLeavesTheAcceptedFrame(_ setting: UnchangedSetting) throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.accepted)

    setting.write(on: session)

    #expect(frame.inputs == Self.inputsAtTheAcceptedInstant(session))
  }

  /// A conformance read after a host setting that changed nothing resolves nothing again, so the
  /// next request at the accepted instant is still the accepted frame.
  @Test(arguments: UnchangedSetting.allCases)
  func aConformanceReadAfterAnUnchangedSettingKeepsTheAcceptedFrame(
    _ setting: UnchangedSetting
  ) throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.accepted)
    let anyMatrixID = 1

    setting.write(on: session)
    _ = try session.probeMatrix(id: anyMatrixID, timeSeconds: Matrix.acceptedSeconds)

    #expect(frame.inputs == Self.inputsAtTheAcceptedInstant(session))
  }

  /// A host write of the text an id already holds still makes the text the host's (AndroidX
  /// `RemoteComposeState.overrideData` marks the override for a new text object): a change.
  @Test func aHostTextWriteOfTheTextItHoldsIsAChange() throws {
    let session = try Self.acceptedSession(.counter)
    let frame = try #require(session.accepted)

    #expect(session.setString(Boundary.composedEAcute, for: Matrix.hostTextName))

    #expect(frame.inputs != Self.inputsAtTheAcceptedInstant(session))
  }

  /// A host-named text that a text-from-float step rewrites each frame, and a merge that reads it
  /// before the rewrite: the merge shows the host's override.
  enum OverriddenText {
    static let boxID = 5
    static let widthID = 90
    static let canvasID = 16
    static let captionID = 300
    static let emptyID = 301
    static let mergedID = 302
    static let numberID = 303
    static let captionName = "caption"
    /// The host's first caption, and the number the document converts into the caption.
    static let hostCaption = "A"
    static let documentNumber: Float = 12
    /// Any two box widths: the refinement only has to differ from the first frame.
    static let firstBoxWidth: Float = 40
    static let refinedBoxWidth: Float = 60
    static let boxHeight: Float = 40
    static let firstSeconds: TimeInterval = 0
    static let nextSeconds: TimeInterval = 1
    static let documentData = ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) {
      document in
      document.text(id: captionID, "seed")
      document.namedVariable(
        id: captionID, type: NativeSwiftNamedVariableType.string, name: captionName)
      document.text(id: emptyID, "")
      document.componentWidth(of: boxID, into: widthID)
      document.textMerge(into: mergedID, captionID, emptyID)
      document.floatConstant(numberID, documentNumber)
      document.textFromFloat(captionID, .variable(numberID))
      document.root { root in
        root.box(componentID: boxID)
        root.canvas(componentID: canvasID) { $0.drawRect(widthFrom: widthID) }
      }
    }
    static func box(width: Float) -> [Int: NativeSwiftMeasuredSize] {
      [boxID: NativeSwiftMeasuredSize(width: width, height: boxHeight)]
    }
  }

  /// A host text write equal to the text the document wrote still replaces the host's earlier
  /// override, through a refinement of the accepted frame (Kotlin RcPlayerState.kt:2263, :758).
  @Test func aHostTextWriteThatOnlyMovesTheOverrideSurvivesARefinement() throws {
    typealias Text = OverriddenText
    let session = try NativeSwiftDocumentSession.open(data: Text.documentData)
    #expect(session.setString(Text.hostCaption, for: Text.captionName))
    _ = try session.snapshot(
      timeSeconds: Text.firstSeconds, measuredComponents: Text.box(width: Text.firstBoxWidth))
    let shownCaption = try #require(session.currentValues().texts[Text.captionID])

    #expect(session.setString(shownCaption, for: Text.captionName))
    let refined = Text.box(width: Text.refinedBoxWidth)
    _ = try session.snapshot(timeSeconds: Text.firstSeconds, measuredComponents: refined)
    _ = try session.snapshot(timeSeconds: Text.nextSeconds, measuredComponents: refined)

    #expect(session.currentValues().texts[Text.mergedID] == shownCaption)
  }

  /// A RUN_ACTION counter drawn by a canvas, in a document that reads no first-paint time.
  enum CounterWithoutAMarquee {
    static let counterID = 400
    static let plusOneID = 401
    static let canvasID = 16
    static let documentData = ResolutionTestDocument.data { document in
      document.floatConstant(counterID, 0)
      document.floatExpression(plusOneID, [.variable(counterID), .literal(1), .add])
      document.root { root in
        root.canvas(componentID: canvasID) { canvas in
          canvas.runAction { $0.setFloat(counterID, toExpression: plusOneID) }
          canvas.drawRect(widthFrom: counterID)
        }
      }
    }
  }

  /// A first-paint time only a marquee reads: moving it in a document without one is no change,
  /// so the counter does not step again at the accepted instant.
  @Test func aFirstPaintWriteInADocumentWithoutAMarqueeIsNoChange() throws {
    let anyMovedFirstPaintSeconds: TimeInterval = -5
    let session = try NativeSwiftDocumentSession.open(data: CounterWithoutAMarquee.documentData)
    let shown = try session.snapshot(timeSeconds: 0).drawnWidths

    session.setFirstPaintTime(anyMovedFirstPaintSeconds)

    #expect(try session.snapshot(timeSeconds: 0).drawnWidths == shown)
  }

  /// A write that changes nothing a frame reads is no revision: a layout float equal to the value
  /// the live state holds.
  @Test func aWriteThatChangesNothingIsNoRevision() throws {
    let session = try Self.acceptedSession(.counter)
    let liveValue = try #require(session.liveState.walk.tables.floats[Matrix.hostFloatID])
    let revision = session.liveState.revision

    #expect(!session.writeAsHost(.layoutFloats([Matrix.hostFloatID: liveValue])))

    #expect(session.liveState.revision == revision)
  }

  /// An instant after the accepted one at which the flung scroll still settles.
  static let refusedMidSettleSeconds = 1.02

  /// A frame refused while a scroll settles leaves the accepted frame and the revision as they
  /// were.
  @Test func aRefusedFrameDuringASettleLeavesTheAcceptedFrameAndTheRevision() throws {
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
    let (frameBefore, revisionBefore) = (session.accepted, session.liveState.revision)

    #expect(throws: (any Error).self) {
      try session.snapshot(timeSeconds: Self.refusedMidSettleSeconds, measuredComponents: box)
    }

    #expect(session.accepted === frameBefore)
    #expect(session.liveState.revision == revisionBefore)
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
    let start = try #require(session.accepted).start.walk

    let withParticles = start.withParticles([Boundary.particlePositionID], from: start.tables)

    #expect(Self.copiedTables(withParticles, from: start).isEmpty)
  }

  /// Storing a moved particle value writes, and so copies, the float table alone.
  @Test func storingAMovedParticleValueCopiesOnlyTheFloatTable() throws {
    let session = try Self.acceptedSession(.particle)
    let start = try #require(session.accepted).start.walk
    var moved = start.tables
    moved.floats[Boundary.particlePositionID] = Boundary.hostParticleWrite

    let withParticles = start.withParticles([Boundary.particlePositionID], from: moved)

    #expect(Self.copiedTables(withParticles, from: start) == ["floats"])
  }
}

/// A host setting call that leaves the setting as it was.
enum UnchangedSetting: String, CaseIterable, Sendable, CustomTestStringConvertible {
  case sameTheme
  case sameDensity
  /// A density and font scale that are not positive, which the session ignores.
  case refusedDensity
  case sameFirstPaintTime

  var testDescription: String { rawValue }

  func write(on session: NativeSwiftDocumentSession) {
    let walk = session.liveState.walk
    switch self {
    case .sameTheme: session.setRequestedTheme(walk.requestedTheme)
    case .sameDensity: session.setHostDensity(walk.hostDensity, fontScale: walk.hostFontScale)
    case .refusedDensity: session.setHostDensity(0, fontScale: 0)
    case .sameFirstPaintTime:
      session.setFirstPaintTime(session.liveState.firstPaintSeconds ?? 0)
    }
  }
}
