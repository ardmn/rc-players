import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Every frame-state field, read by reflection: a refused snapshot leaves it as it was, and a
/// repeat of the accepted instant leaves it as the accepted frame left it.
@Suite struct NativeSwiftFrameStateContractTests {
  typealias Matrix = FrameBoundaryMatrix
  typealias Boundary = NativeSwiftFrameBoundaryTests
  typealias FrameState = NativeSwiftDocumentSession.FrameState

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

  /// A repeat of the accepted instant with nothing changed leaves every field of the frame state
  /// as the accepted frame left it.
  @Test(arguments: Matrix.State.allCases)
  func aRepeatLeavesEveryFieldAsTheAcceptedFrameDid(_ state: Matrix.State) throws {
    let session = try Self.acceptedSession(state)
    let accepted = Self.frameFields(of: session)

    Self.reportAChange(to: session)
    _ = try Matrix.frame(session, Matrix.acceptedSeconds, Matrix.acceptedWallClock)

    let repeated = Self.frameFields(of: session)
    let changed = Self.changedFields(accepted, repeated)
    #expect(changed.isEmpty, "\(Self.differences(changed, accepted, repeated))")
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
      timeSeconds: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock,
      measuredComponents: session.history.frame?.measuredComponents ?? [:],
      bindings: session.document.componentValues, stillAt: { false })
  }

  /// A repeat starts from the accepted frame's start only at its time with its wall clock.
  @Test func aRepeatStartsOnlyAtTheAcceptedTimeAndWallClock() throws {
    let session = try Self.acceptedSession(.counter)

    let atTheInstant = session.repeatStart(
      at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock)
    let atANewWallClock = session.repeatStart(
      at: Matrix.acceptedSeconds, wallClock: Matrix.laterWallClock)
    let atALaterTime = session.repeatStart(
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
      session.repeatStart(
        at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
    #expect(session.setFloat(Boundary.refusingFontSize, forID: Boundary.fontSizeID))
    let repeatStartBeforeTheFrame = Self.fieldDescriptions(
      of: try #require(
        session.repeatStart(
          at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock)))

    #expect(throws: (any Error).self) {
      try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    }

    let repeatStartAfterTheFrame = try #require(
      session.repeatStart(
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
      session.repeatStart(at: Matrix.laterSeconds, wallClock: Matrix.laterWallClock))
    #expect(!session.history.changed)
    #expect(Self.fieldDescriptions(of: repeatStart) == Self.fieldDescriptions(of: frame.start))
  }

  /// A host write made before the accepted frame is not replayed on its repeat: a particle
  /// register the host wrote is where the frame's particle step left it.
  @Test func aRepeatReplaysNoHostWriteFromBeforeTheAcceptedFrame() throws {
    let session = try Self.acceptedSession(.particle)
    #expect(session.setFloat(Boundary.hostParticleWrite, forID: Boundary.particlePositionID))
    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)
    let frame = try #require(session.history.frame)

    let repeatStart = try #require(
      session.repeatStart(at: Matrix.laterSeconds, wallClock: Matrix.laterWallClock))

    #expect(
      repeatStart.walk.tables.floats[Boundary.particlePositionID]
        == frame.start.walk.tables.floats[Boundary.particlePositionID])
  }

  /// A float the host's integer register carries before it is written back to its load value.
  static let carriedFloat: Float = 3.5

  /// A host text other than the action's `writtenText`.
  static let hostText = "host"

  /// A host text write after an action's write of the same text replays after it: the repeat
  /// shows the host's text, as the live state does.
  @Test func aHostTextWriteAfterAnActionTextWriteReplaysAfterIt() throws {
    let session = try Self.acceptedSession(.counter)

    #expect(session.setString(Self.hostText, for: Matrix.hostTextName))
    #expect(session.writeAsHost(.actionText(Self.writtenText, at: Matrix.hostTextID)))
    #expect(session.setString(Self.hostText, for: Matrix.hostTextName))

    let repeatStart = try #require(
      session.repeatStart(at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
    #expect(session.liveState.walk.tables.texts[Matrix.hostTextID] == Self.hostText)
    #expect(repeatStart.walk.tables.texts[Matrix.hostTextID] == Self.hostText)
  }

  /// An integer written away from its value and back drops the float it carried on a repeat as
  /// on the live state, though its last write equals the value the repeat starts from.
  @Test func anIntegerWrittenBackToItsValueDropsItsCarriedFloatOnARepeat() throws {
    let session = try Self.acceptedSession(.counter)
    #expect(
      session.restoreNamedValue(
        .integer(Matrix.hostIntegerAtLoad, float: Self.carriedFloat),
        forDeclaredName: Matrix.hostIntegerName))
    _ = try Matrix.frame(session, Matrix.laterSeconds, Matrix.laterWallClock)

    #expect(session.setInteger(Matrix.hostIntegerWritten, for: Matrix.hostIntegerName))
    #expect(session.setInteger(Matrix.hostIntegerAtLoad, for: Matrix.hostIntegerName))

    let repeatStart = try #require(
      session.repeatStart(at: Matrix.laterSeconds, wallClock: Matrix.laterWallClock))
    #expect(!session.liveState.walk.writtenFloatIDs.contains(Matrix.hostIntegerID))
    #expect(!repeatStart.walk.writtenFloatIDs.contains(Matrix.hostIntegerID))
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

  /// The repeat start of `session`'s accepted frame, described field by field.
  static func repeatStartFields(_ session: NativeSwiftDocumentSession) throws -> [String: String] {
    fieldDescriptions(
      of: try #require(
        session.repeatStart(
          at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock)))
  }

  /// A host write changes the same fields of the repeat start as of the live state, so a repeat
  /// of the accepted instant shows it as the next frame would.
  @Test(arguments: ValueWriteKind.allCases)
  func aHostWriteChangesTheRepeatStartAsItChangesTheLiveState(_ kind: ValueWriteKind) throws {
    let session = try Self.acceptedSession(.counter)
    if kind == .clear {
      #expect(session.setFloat(Matrix.hostFloatWritten, for: Matrix.hostFloatName))
    }
    let liveBefore = Self.fieldDescriptions(of: session.liveState)
    let repeatStartBefore = try Self.repeatStartFields(session)

    #expect(session.writeAsHost(try kind.write(on: session)))

    let liveChanges = Self.changedFields(liveBefore, Self.fieldDescriptions(of: session.liveState))
    let repeatStartChanges = Self.changedFields(
      repeatStartBefore, try Self.repeatStartFields(session))
    #expect(!liveChanges.isEmpty)
    #expect(repeatStartChanges == liveChanges)
  }

  // MARK: The host-write log

  /// Named values the document recomputes every frame from the animation time, so the live value
  /// after a frame differs from the value its walk started from, and a host array it never writes.
  enum ComputedNamedValues {
    static let floatID = 820
    static let integerID = 821
    static let textID = 822
    static let arrayID = 823
    static let floatName = "USER:computedFloat"
    static let integerName = "USER:computedInteger"
    static let textName = "USER:computedText"
    static let arrayName = "USER:hostArray"
    /// A float the host writes to the integer before the frame, so the integer carries a float.
    static let carriedFloat: Float = 0.5
    /// The instants of the frame before the accepted one and of the accepted one; the document's
    /// values are the animation time, so 0 and 1.
    static let firstSeconds = 0.0
    static let acceptedSeconds = 1.0
    /// What the document computes at `acceptedSeconds`: the time, as a float, an integer and text.
    static let acceptedFloat: Float = 1
    static let acceptedInteger = 1
    static let acceptedText = "1"
    static let hostArray: [Float] = [1, 2]
    /// An integer the host writes before writing the accepted one back.
    static let otherInteger = 7

    /// A session over the document, at its frame at `firstSeconds`.
    static func session() throws -> NativeSwiftDocumentSession {
      let time = FloatWord.variable(NativeSwiftSystemVariables.animationTime)
      let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
        document.floatConstant(floatID, 0)
        document.namedVariable(
          id: floatID, type: NativeSwiftNamedVariableType.float, name: floatName)
        document.floatExpression(floatID, [time, .literal(0), .add])
        document.integerConstant(integerID, 0)
        document.namedVariable(
          id: integerID, type: NativeSwiftNamedVariableType.int, name: integerName)
        document.integerExpression(
          integerID, [.variable(NativeSwiftSystemVariables.animationTime), .literal(0), .add])
        document.text(id: textID, "")
        document.namedVariable(
          id: textID, type: NativeSwiftNamedVariableType.string, name: textName)
        document.textFromFloat(textID, time)
        document.namedVariable(
          id: arrayID, type: NativeSwiftNamedVariableType.floatArray, name: arrayName)
      }
      _ = try session.snapshot(timeSeconds: firstSeconds)
      return session
    }

    /// The named values `session` reports written now, and after a repeat of its accepted frame.
    static func writtenValuesAroundARepeat(_ session: NativeSwiftDocumentSession) throws
      -> (live: String, repeated: String)
    {
      let live = "\(session.writtenNamedValues())"
      _ = try session.snapshot(timeSeconds: acceptedSeconds)
      return (live, "\(session.writtenNamedValues())")
    }
  }

  /// A host integer write of the value the frame computed changes no override, so its repeat keeps
  /// the float the integer carries, as the live state does (AndroidX `overrideInteger` marks an
  /// override only when the value changes, RemoteComposeState.java:366-377 at eea249910d72).
  @Test func aRepeatKeepsTheCarriedFloatOfAnIntegerWrittenToItsLiveValue() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    #expect(session.setFloat(Values.carriedFloat, forID: Values.integerID))
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)

    #expect(session.setInteger(Values.acceptedInteger, for: Values.integerName))

    let (live, repeated) = try Values.writtenValuesAroundARepeat(session)
    #expect(repeated == live)
  }

  /// A host float write of the value the frame computed repeats as the live state shows it.
  @Test func aRepeatShowsAFloatWrittenToItsLiveValueAsTheLiveStateDoes() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)

    #expect(session.setFloat(Values.acceptedFloat, for: Values.floatName))

    let (live, repeated) = try Values.writtenValuesAroundARepeat(session)
    #expect(repeated == live)
  }

  /// A host text write of the text the frame computed repeats as the live state shows it.
  @Test func aRepeatShowsATextWrittenToItsLiveValueAsTheLiveStateDoes() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)

    #expect(session.setString(Values.acceptedText, for: Values.textName))

    let (live, repeated) = try Values.writtenValuesAroundARepeat(session)
    #expect(repeated == live)
  }

  /// A host array written again with the value it holds live repeats as the live state shows it.
  @Test func aRepeatShowsAnArrayWrittenAgainAsTheLiveStateDoes() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)

    #expect(session.setFloatArray(Values.hostArray, for: Values.arrayName))
    #expect(session.setFloatArray(Values.hostArray, for: Values.arrayName))

    let (live, repeated) = try Values.writtenValuesAroundARepeat(session)
    #expect(repeated == live)
  }

  /// Two host writes to one id repeat as the live state shows the second.
  @Test func aRepeatShowsTheSecondOfTwoWritesToOneIDAsTheLiveStateDoes() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    #expect(session.setFloat(Values.carriedFloat, forID: Values.integerID))
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)

    #expect(session.setInteger(Values.otherInteger, for: Values.integerName))
    #expect(session.setInteger(Values.acceptedInteger, for: Values.integerName))

    let (live, repeated) = try Values.writtenValuesAroundARepeat(session)
    #expect(repeated == live)
  }

  /// A float the host writes over the one the document computes, which a probe's walk then
  /// computes again.
  static let hostWrittenFloat: Float = 5

  /// A walk outside a frame after a host write leaves the repeat start holding what the write
  /// left, not what the walk computed since.
  @Test func aRepeatStartsFromWhatAHostWriteLeftThoughAWalkMovedItSince() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)
    #expect(session.setFloat(Self.hostWrittenFloat, for: Values.floatName))

    _ = try session.probeValues(timeSeconds: Values.acceptedSeconds)

    let repeatStart = try #require(
      session.repeatStart(at: Values.acceptedSeconds, wallClock: nil))
    #expect(session.liveState.walk.tables.floats[Values.floatID] == Values.acceptedFloat)
    #expect(repeatStart.walk.tables.floats[Values.floatID] == Self.hostWrittenFloat)
  }

  /// A host write before the accepted frame is part of its start: a repeat starts from the value
  /// the frame started with there, not the one the frame computed since.
  @Test func aRepeatStartsFromTheFramesStartAtAnIDWrittenBeforeIt() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    #expect(session.setFloat(Self.hostWrittenFloat, for: Values.floatName))
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)
    let frame = try #require(session.history.frame)

    let repeatStart = try #require(
      session.repeatStart(at: Values.acceptedSeconds, wallClock: nil))

    #expect(frame.start.walk.tables.floats[Values.floatID] == Self.hostWrittenFloat)
    #expect(repeatStart.walk.tables.floats[Values.floatID] == Self.hostWrittenFloat)
  }

  /// A write that changes nothing a frame reads leaves the repeat start as the frame started: a
  /// layout float equal to the value the frame computed.
  @Test func aWriteThatChangesNothingLeavesTheRepeatStartAlone() throws {
    typealias Values = ComputedNamedValues
    let session = try Values.session()
    _ = try session.snapshot(timeSeconds: Values.acceptedSeconds)
    let frame = try #require(session.history.frame)

    #expect(!session.writeAsHost(.layoutFloats([Values.floatID: Values.acceptedFloat])))

    let repeatStart = try #require(
      session.repeatStart(at: Values.acceptedSeconds, wallClock: nil))
    #expect(
      repeatStart.walk.tables.floats[Values.floatID]
        == frame.start.walk.tables.floats[Values.floatID])
  }

  /// How many texts the memory test writes to one id between frames.
  static let textWritesToOneID = 64

  /// The log keeps one entry per written id, the last write's: superseded host strings are not
  /// retained.
  @Test func theLogHoldsOneEntryPerWrittenID() throws {
    let session = try Self.acceptedSession(.counter)

    for index in 0..<Self.textWritesToOneID {
      #expect(session.setString("\(Self.hostText)\(index)", for: Matrix.hostTextName))
    }

    let lastText = "\(Self.hostText)\(Self.textWritesToOneID - 1)"
    let repeatStart = try #require(
      session.repeatStart(at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
    #expect(
      session.history.hostWriteResults.count + session.history.idsHostWritesLeftLive.count == 1)
    #expect(repeatStart.walk.tables.texts[Matrix.hostTextID] == lastText)
  }

  /// How many random write sequences the log's property test replays.
  static let logSequenceCount = 400
  /// The longest sequence: several writes of each kind, so writes repeat, undo and alternate.
  static let longestWriteSequence = 3 * ValueWriteKind.allCases.count

  /// A random write of any `ValueWriteKind`, with a value from a few, so writes repeat, undo and
  /// alternate values.
  static func randomWrite(
    on session: NativeSwiftDocumentSession, using generator: inout SplitMix64
  ) throws -> NativeSwiftDocumentSession.ValueWrite {
    let kind = try #require(ValueWriteKind.allCases.randomElement(using: &generator))
    let written = try #require(
      [Matrix.hostFloatAtLoad, writtenValue].randomElement(using: &generator))
    let integer = try #require(
      [Matrix.hostIntegerAtLoad, Matrix.hostIntegerWritten].randomElement(using: &generator))
    let text = try #require([writtenText, hostText].randomElement(using: &generator))
    switch kind {
    case .float: return .hostValue(.float(written), at: Matrix.hostFloatID)
    case .integer: return .hostValue(.integer(integer), at: Matrix.hostIntegerID)
    case .text: return .hostValue(.text(text), at: Matrix.hostTextID)
    case .actionFloat: return .actionFloat(written, at: Matrix.hostFloatID)
    case .actionInteger: return .actionInteger(integer, at: Matrix.hostIntegerID)
    case .actionText: return .actionText(text, at: Matrix.hostTextID)
    case .clear:
      let name = try #require(
        [Matrix.hostFloatName, Matrix.hostIntegerName, Matrix.hostTextName, Matrix.hostColorName]
          .randomElement(using: &generator))
      return .clear(try #require(session.namedVariable(for: name)))
    case .layoutFloats: return .layoutFloats([Matrix.hostFloatID: written])
    case .scroll:
      return .scroll(
        settles: NativeSwiftSettlingScrolls(), positions: [Matrix.hostFloatID: written])
    case .color, .long, .floatArray, .theme, .density, .firstPaint, .visibilityAnimations:
      return try kind.write(on: session)
    }
  }

  /// The ids the random writes reach: the host registers, the undeclared id, the density ids.
  static let randomlyWrittenIDs = [
    Matrix.hostFloatID, Matrix.hostIntegerID, Matrix.hostTextID, Matrix.hostColorID,
    undeclaredValueID, NativeSwiftSystemVariables.density, NativeSwiftSystemVariables.fontSize,
  ]

  /// What a repeat start must hold as the live state does after host writes: each written id's
  /// slice and settle, and the host's document-wide settings.
  static func hostWrittenFields(of state: FrameState) -> [String] {
    let walk = state.walk
    return randomlyWrittenIDs.map { valueID in
      stableDescription(of: (walk.slice(at: valueID), walk.scrollSettles[valueID]))
    } + [
      stableDescription(of: (walk.requestedTheme, walk.hostDensity, walk.hostFontScale)),
      stableDescription(of: (state.firstPaintSeconds, state.visibilityTracker)),
    ]
  }

  /// Any sequence of host writes since the accepted frame leaves the repeat start holding what the
  /// live state holds at every id and setting the writes reach, as the design's rule asks: a
  /// repeat equals the live state.
  @Test func aRepeatStartHoldsWhatTheLiveStateHoldsAfterAnyWrites() throws {
    for seed in 1...Self.logSequenceCount {
      var generator = SplitMix64(seed: UInt64(seed))
      let session = try Self.acceptedSession(.counter)
      let writeCount = Int.random(in: 1...Self.longestWriteSequence, using: &generator)

      for _ in 0..<writeCount {
        session.writeAsHost(try Self.randomWrite(on: session, using: &generator))
      }

      let repeatStart = try #require(
        session.repeatStart(at: Matrix.acceptedSeconds, wallClock: Matrix.acceptedWallClock))
      #expect(
        Self.hostWrittenFields(of: repeatStart) == Self.hostWrittenFields(of: session.liveState),
        "seed \(seed)")
    }
  }

  /// An instant after the accepted one at which the flung scroll still settles.
  static let refusedMidSettleSeconds = 1.02

  /// A frame refused while a scroll settles leaves the history as it was: the settle's move
  /// before the walk is no host write for a repeat of the accepted instant to replay.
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
    let changedBefore = session.history.changed
    let repeatStartBefore = Self.fieldDescriptions(
      of: try #require(session.repeatStart(at: Scroll.acceptedSeconds, wallClock: nil)))

    #expect(throws: (any Error).self) {
      try session.snapshot(timeSeconds: Self.refusedMidSettleSeconds, measuredComponents: box)
    }

    let repeatStartAfter = Self.fieldDescriptions(
      of: try #require(session.repeatStart(at: Scroll.acceptedSeconds, wallClock: nil)))
    #expect(session.history.changed == changedBefore)
    #expect(repeatStartAfter == repeatStartBefore)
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
