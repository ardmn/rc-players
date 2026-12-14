import Foundation

/// A frame's state: the frame a host shows, what a walk reads and writes, and its `RUN_ACTION` state.
extension NativeSwiftDocumentSession {
  /// What a frame is computed from besides the state it starts from; two requests with equal
  /// inputs are one frame.
  struct FrameInputs: Equatable {
    let timeSeconds: TimeInterval
    let wallClockReading: WallClockReading
    /// Each of `document.componentValues`' measured size, as bits; nil where unmeasured.
    let componentSizes: [UInt32?]
    /// Each of `document.scrollsWithExtents`' latest measured extents
    /// (`FrameState.measuredScrollExtents`); nil where unmeasured.
    let scrollExtents: [NativeSwiftScrollMeasurement?]
    /// The live state's `revision`.
    let revision: UInt64
    /// Whether a host write since the accepted frame left an id other than that frame did.
    let hostWritesChangedTheState: Bool

    /// Whether `other` is at this frame's instant with nothing changed since: only the
    /// measurements (sizes and scroll extents) may differ.
    func isAtTheInstant(of other: Self) -> Bool {
      timeSeconds == other.timeSeconds && wallClockReading == other.wallClockReading
        && startsFromTheSameState(as: other)
    }

    /// Whether `other` comes after no change to the state outside a frame.
    func startsFromTheSameState(as other: Self) -> Bool {
      revision == other.revision && hostWritesChangedTheState == other.hostWritesChangedTheState
    }
  }

  /// Whether two requests measured every component at the same size. Their scroll extents compare
  /// in `FrameInputs.scrollExtents`, which holds only finite ones.
  static func haveTheSameSizes(
    _ measured: [Int: NativeSwiftMeasuredSize], _ other: [Int: NativeSwiftMeasuredSize]
  ) -> Bool {
    measured.count == other.count
      && measured.allSatisfy { componentID, size in
        guard let otherSize = other[componentID] else { return false }

        return size.width == otherSize.width && size.height == otherSize.height
      }
  }

  /// The inputs of a request at `timeSeconds` with `wallClock` and `measuredComponents`; those of
  /// a frame being accepted (`ofAFrameBeingAccepted`) have no host write since that frame.
  func frameInputs(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize], ofAFrameBeingAccepted: Bool = false
  ) -> FrameInputs {
    FrameInputs(
      timeSeconds: timeSeconds,
      wallClockReading: wallClockReading(wallClock, timeSeconds: timeSeconds),
      componentSizes: document.componentValues.map {
        Self.measuredSize(of: $0, in: measuredComponents)?.bitPattern
      },
      scrollExtents: document.scrollsWithExtents.map {
        liveState.measuredScrollExtents[$0.componentID]
      },
      revision: liveState.revision,
      hostWritesChangedTheState: !ofAFrameBeingAccepted && hostWritesChangedTheState())
  }

  /// Whether a host write since the accepted frame left an id or a host setting other than the
  /// frame did: the result counts, not the writes. Only a marquee reads the first-paint time.
  func hostWritesChangedTheState() -> Bool {
    guard let accepted else { return false }

    let firstPaintMoved =
      document.hasMarquee && liveState.firstPaintSeconds != accepted.start.firstPaintSeconds
    return liveState.hostWritesMovedTheWalk(from: accepted.endWalk) || firstPaintMoved
  }

  /// The frame a host shows: the state it started from, its instant and its snapshot.
  /// Built from a frame that resolved and published once its snapshot succeeded. A class: a reused
  /// snapshot and every paint read it without copying its state.
  final class AcceptedFrame {
    /// The state a paint of the frame starts from: the state
    /// the frame left, with the walk state its walk started from and the particles it left.
    let start: FrameState
    let inputs: FrameInputs
    /// The host's measurements the frame resolved with, which probes and releases reuse.
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    let snapshot: NativeSwiftDocumentSnapshot
    /// The walk state the frame left, which later host writes are compared with.
    let endWalk: WalkState
    /// Whether the frame moves with the clock: at another instant it is a new frame. When false,
    /// a request at another instant reuses it if nothing moves at that one either.
    let dependsOnTime: Bool

    /// - Parameters:
    ///   - startWalk: the walk state the frame's walk started from.
    ///   - end: the state the frame left.
    init(
      startWalk: WalkState, end: FrameState, particleVariableIDs: [Int], inputs: FrameInputs,
      measuredComponents: [Int: NativeSwiftMeasuredSize], snapshot: NativeSwiftDocumentSnapshot,
      dependsOnTime: Bool
    ) {
      var start = end
      start.walk = startWalk.withParticles(particleVariableIDs, from: end.walk.tables)
      // The frame is the reference of later host writes: none came since it.
      start.idsTheHostWrote = []
      (self.start, self.inputs, self.measuredComponents) = (start, inputs, measuredComponents)
      (self.snapshot, self.endWalk, self.dependsOnTime) = (snapshot, end.walk, dependsOnTime)
    }
  }

  /// When the particle systems step: once per new frame, and once per instant for a probe or a
  /// particle query, whose step a frame at that instant takes as its own.
  struct ParticleClock {
    /// The instant the systems last stepped to, and whether a frame took that step.
    private var lastStep: (timeSeconds: TimeInterval, byAFrame: Bool)?

    /// Records an advance to `timeSeconds`, by a frame or not; returns whether the systems step.
    mutating func recordStep(to timeSeconds: TimeInterval, byAFrame: Bool) -> Bool {
      // A new instant steps, and so does a second frame at the same one.
      let isANewInstant = lastStep?.timeSeconds != timeSeconds
      let isASecondFrame = byAFrame && lastStep?.byAFrame == true
      let steps = isANewInstant || isASecondFrame
      if steps || byAFrame { lastStep = (timeSeconds, byAFrame) }
      return steps
    }
  }

  /// A frame `resolveFrame` walked.
  struct ResolvedFrame {
    /// The walk state the frame's walk started from.
    let start: WalkState
    /// The effects of its run actions; none unless the walk produces effects.
    let runActionEffects: [FrameEffect]
    /// Whether the walk left a value it reads from its start other than it found it: the next
    /// walk reads another start.
    let walkMovedAValue: Bool
  }

  /// An effect an action produced: an event, or a tone whose synthesis waits until the frame that
  /// produced it is accepted, so a walk that runs again synthesises nothing.
  enum FrameEffect {
    case event(NativeSwiftEvent)
    /// A tone's sound id and its parameters where its action ran.
    case tone(soundID: Int, NativeSwiftTone)
  }

  /// One frame walk's or paint pass's `RUN_ACTION` state: what each action's runs change, before
  /// its first run, and the effects of its run at its document position.
  struct FrameActions {
    /// For each of `document.runActions`, what its targets held before its first run; nil until a
    /// run of it finishes.
    private var writesBeforeFirstRun: [RunActionWrites?]
    /// The effects of the runs in the wire-order walk, in document order.
    private(set) var effects: [FrameEffect] = []

    /// The state of a walk of `kind` in a document with `runActionCount` `RUN_ACTION`s; nil for a
    /// walk that runs none and for a document without one.
    init?(runActionCount: Int, walking kind: WalkKind) {
      guard kind.runsActions, runActionCount > 0 else { return nil }

      writesBeforeFirstRun = Array(repeating: nil, count: runActionCount)
    }

    /// Starts run `index`, writing `actions`' targets in `walk`: once a run of it finished, `walk`
    /// gets back what that first run found, so the action acts once a walk.
    /// - Returns: what the targets hold now, for `finishRun`, when no run of `index` finished.
    func startRun(_ index: Int, writing actions: [ParsedAction], in walk: inout WalkState)
      -> RunActionWrites?
    {
      if let firstRunStart = writesBeforeFirstRun[index] {
        firstRunStart.restore(into: &walk)
        return nil
      }
      return RunActionWrites(of: actions, in: walk)
    }

    /// Ends run `index` that threw part-way: `walk` gets back what its targets held when it
    /// started, `firstRunStart` (`startRun`'s result) or what the first finished run found.
    func abandonRun(_ index: Int, firstRunStart: RunActionWrites?, in walk: inout WalkState) {
      (firstRunStart ?? writesBeforeFirstRun[index])?.restore(into: &walk)
    }

    /// Ends run `index`: keeps `firstRunStart`, `startRun`'s result, for the runs after it, and
    /// `effects` after those of the runs before.
    mutating func finishRun(
      _ index: Int, firstRunStart: RunActionWrites?, effects runEffects: [FrameEffect]
    ) {
      if let firstRunStart { writesBeforeFirstRun[index] = firstRunStart }
      effects += runEffects
    }
  }
}

extension NativeSwiftDocumentSession {
  /// Everything a frame reads and writes and the session keeps between frames: the walk state,
  /// the clock, the animations, impulses and particles, and what the frame drew. A value, so a
  /// candidate frame is a saved copy and accepting it is an assignment.
  struct FrameState {
    var walk: WalkState
    /// Wall clock of the last resolution, read by animations and time attributes.
    var frameWallClock: NativeSwiftWallClock?
    /// Time of the last resolution, read by animations and time attributes.
    var frameTimeSeconds: TimeInterval = 0
    /// What the last `publishComponentValues` gave each of `document.componentValues`, by index;
    /// nil before the first.
    var publishedComponentValues: [Float?]
    /// Each `PaintData` step's paint as the frame's paint walk fixed it (AndroidX `mOutArray`).
    var framePaints: [Result<ParsedPaint, any Error>?]
    /// Each draw step's command as the frame's paint walk resolved it at its wire position.
    var frameDraws: [Result<NativeSwiftDrawCommandSnapshot, any Error>?]
    /// Each animated float's animation, by id.
    var floatAnimationRuntimes: [Int: NativeSwiftFloatAnimationRuntime] = [:]
    /// Each particle system, by id.
    var particleSystems: [Int: NativeSwiftParticleSystemRuntime] = [:]
    /// AndroidX's per-impulse "first frame in the window" bit.
    var impulseInitialPass: [Int: Bool] = [:]
    /// Each impulse's phase at the frame last advanced to.
    var impulsePhases: [Int: NativeSwiftImpulsePhase] = [:]
    /// When the particle systems step next.
    var particleClock = ParticleClock()
    /// Whether a particle comparison's condition passed on the frame last advanced to: the
    /// reference asks for another frame then, and only then, where a loop always asks.
    var particleCompareFired = false
    /// The instant this session was first painted at, on the clock its frames are resolved
    /// against; what a marquee times itself from. Latched by the first snapshot unless a host
    /// pinned it.
    var firstPaintSeconds: TimeInterval?
    /// The extents the host's latest layout measured of each scroll it laid out, by component id,
    /// from a request's measurements or `publishScrollLayout`: frame inputs, like sizes
    /// (`FrameInputs.scrollExtents`), kept here so a refused request leaves them as they were.
    var measuredScrollExtents: [Int: NativeSwiftScrollMeasurement] = [:]
    /// How many changes the session made to this state that no comparison with the accepted frame
    /// covers (events, gestures, every particle step, scroll settles, visibility animations);
    /// reading values is none. A frame records it after its own step.
    var revision: UInt64 = 0
    /// The time, revision and walk of the last resolution that eased the animations; a
    /// conformance read at that time and revision, with no host write that moved the walk,
    /// resolves nothing.
    var resolvedAt: (timeSeconds: TimeInterval, revision: UInt64, walk: WalkState)?
    /// The ids a host write touched since the accepted frame, which a request compares with it.
    var idsTheHostWrote: Set<Int> = []
    /// The custom visibility animations playing, by component.
    var visibilityTracker = NativeSwiftVisibilityTracker()

    /// Whether the last resolution that eased the animations was at `timeSeconds`, at this
    /// revision, and no host write moved its walk since.
    func isResolved(at timeSeconds: TimeInterval) -> Bool {
      guard let resolvedAt, resolvedAt.timeSeconds == timeSeconds, resolvedAt.revision == revision
      else { return false }

      return !hostWritesMovedTheWalk(from: resolvedAt.walk)
    }

    /// Whether a host write since the accepted frame left a host setting a walk reads, or an id,
    /// other than `reference` has it: the result counts, not the writes
    /// (AndroidX RemoteComposeState.java:366-377).
    func hostWritesMovedTheWalk(from reference: WalkState) -> Bool {
      walk.requestedTheme != reference.requestedTheme
        || walk.publishesTheDensity(differentlyFrom: reference)
        || idsTheHostWrote.contains {
          !IDState($0, in: walk).readsAsTheSame(as: IDState($0, in: reference))
        }
    }

    /// Records that the walk now in this state resolved the instant `timeSeconds`.
    mutating func recordResolution(at timeSeconds: TimeInterval) {
      resolvedAt = (timeSeconds, revision, walk)
    }

    /// A change the accepted frame does not cover: a revision. A frame's own particle step is one
    /// too; the frame records its inputs after it. A change no walk reads keeps a current
    /// resolution.
    mutating func markChanged(keepingTheResolution: Bool = false) {
      let wasResolved = resolvedAt?.revision == revision
      revision += 1
      if wasResolved, keepingTheResolution { resolvedAt?.revision = revision }
    }
  }
}

extension NativeSwiftDocumentSession {
  /// What a walk reads and writes besides the clock and the measured sizes: the value tables, who
  /// owns each value, the host's inputs and the settling scrolls. Copy-on-write tables, so keeping
  /// it costs a table copy only once the session writes.
  struct WalkState {
    var tables: ValueTables
    /// Texts set by a write, re-applied on every resolution (`RcPlayerState.textOverrides`).
    /// Written only through `overrideText(textID:text:documentText:)`.
    var textOverrides: [Int: String] = [:]
    /// Ids `writeText` changed since the last `beginFrame`, the only ones it must restore.
    var textIDsWrittenSinceFrameStart: Set<Int> = []
    /// Ids whose float expression stops running after an action write (`overriddenFloats`).
    var overriddenFloats: Set<Int> = []
    /// Ids whose integer expression stops running after an action write (`overriddenIntegers`).
    var overriddenIntegers: Set<Int> = []
    /// System ids the player no longer loads (`RcPlayerState.claimedSystemIds`).
    var claimedSystemIDs: Set<Int>
    /// Ids whose float a host or an action wrote, reported by `writtenNamedValues`.
    var writtenFloatIDs: Set<Int> = []
    /// Integer and text ids a host or action wrote, as opposed to ones only computations fill.
    var writtenIntegerAndTextIDs: Set<Int> = []
    /// The text ids holding a host's string (set by name or by a custom component) and not since
    /// overwritten by a document action or cleared; their values are the snapshot's `hostStrings`.
    var hostTextIDs: Set<Int> = []
    /// Colour ids a host set by name; document writes skip them (`RcPlayerState.colorOverrides`).
    var hostSetColors: Set<Int> = []
    /// The longs a host has set by name, over the document's `LongConstant`s.
    var longOverrides: [Int: Int64] = [:]
    /// The float arrays a host has set by name, over the lists the document keeps at those ids.
    var floatArrayOverrides: [Int: [Float]] = [:]
    var hostDensity: Float = 1
    var hostFontScale: Float = 1
    var requestedTheme = NativeSwiftTheme.unspecified
    /// The scrolls settling after a release.
    var scrollSettles = NativeSwiftSettlingScrolls()

    /// This walk state with the particle variables `particleVariableIDs` as `tables` holds them:
    /// the particle runtimes advance once an instant, outside the walk.
    func withParticles(_ particleVariableIDs: [Int], from tables: ValueTables) -> Self {
      var walk = self
      for variableID in particleVariableIDs {
        ValuesAtID(variableID, in: tables).store(at: variableID, in: &walk.tables)
      }
      return walk
    }

    /// What this state holds at `valueID`.
    func slice(at valueID: Int) -> Slice {
      var state = self
      var records: [Bool] = []
      state.forEachRecord { records.append($0.contains(valueID)) }
      return Slice(
        values: ValuesAtID(valueID, in: tables), frameStartText: frameStartText(at: valueID),
        textOverride: textOverrides[valueID], longOverride: longOverrides[valueID],
        floatArrayOverride: floatArrayOverrides[valueID], records: records)
    }

    /// The text `beginFrame` leaves at `textID`, which every walk starts from.
    func frameStartText(at textID: Int) -> String? {
      guard textIDsWrittenSinceFrameStart.contains(textID) else { return tables.texts[textID] }

      return textOverrides[textID] ?? tables.texts.documentText(at: textID)
    }

    /// Puts `slice` back at `valueID`, unset where it was unset.
    mutating func store(_ slice: Slice, at valueID: Int) {
      slice.values.store(at: valueID, in: &tables)
      textOverrides[valueID] = slice.textOverride
      longOverrides[valueID] = slice.longOverride
      floatArrayOverrides[valueID] = slice.floatArrayOverride
      var isMember = slice.records.makeIterator()
      forEachRecord { record in
        guard let isMember = isMember.next(), record.contains(valueID) != isMember else { return }

        if isMember { record.insert(valueID) } else { record.remove(valueID) }
      }
    }

    /// Each id set a `Slice` records membership of, in one order; a contract test fails when a
    /// `Set<Int>` field of `WalkState` is missing here.
    private mutating func forEachRecord(_ body: (inout Set<Int>) -> Void) {
      body(&textIDsWrittenSinceFrameStart)
      body(&overriddenFloats)
      body(&overriddenIntegers)
      body(&claimedSystemIDs)
      body(&writtenFloatIDs)
      body(&writtenIntegerAndTextIDs)
      body(&hostTextIDs)
      body(&hostSetColors)
    }

    /// What a walk state holds at one id: its values, overrides and membership of each record.
    struct Slice {
      /// What the tables hold at the id, as the last walk or write left them.
      let values: ValuesAtID
      /// The text a walk starts from at the id, which `values.text` need not be.
      let frameStartText: String?
      let textOverride: String?
      let longOverride: Int64?
      let floatArrayOverride: [Float]?
      /// Whether the id is in each id set `forEachRecord` visits, in its order.
      let records: [Bool]

      /// Whether a frame reads the same from both: every field, with the text a walk starts from
      /// in place of `values.text`, but the first record, `textIDsWrittenSinceFrameStart`, which
      /// only says what `beginFrame` restores.
      func readsAsTheSame(as other: Self) -> Bool {
        typealias Same = NativeSwiftKotlinEquality
        let sameFloatArray =
          switch (floatArrayOverride, other.floatArrayOverride) {
          case (.some(let lhs), .some(let rhs)): Same.sameBitsOrBothNaN(lhs, rhs)
          case (.none, .none): true
          default: false
          }
        return values.replacingText(with: frameStartText)
          == other.values.replacingText(with: other.frameStartText)
          && Same.sameCodeUnits(textOverride, other.textOverride)
          && longOverride == other.longOverride && sameFloatArray
          && records.dropFirst() == other.records.dropFirst()
      }
    }
  }

  /// What a write to one id can change in a walk state: the id's slice, and its settle, which a
  /// float write to it ends.
  struct IDState {
    let slice: WalkState.Slice
    let scrollSettle: NativeSwiftScrollSettle?

    /// What `walk` holds at `valueID`.
    init(_ valueID: Int, in walk: WalkState) {
      (slice, scrollSettle) = (walk.slice(at: valueID), walk.scrollSettles[valueID])
    }

    /// Whether a frame reads the same from `other` at this id.
    func readsAsTheSame(as other: Self) -> Bool {
      slice.readsAsTheSame(as: other.slice) && scrollSettle == other.scrollSettle
    }

    /// Gives `walk` back this state at `valueID`; another id's settle stays as it is.
    func restore(at valueID: Int, into walk: inout WalkState) {
      walk.store(slice, at: valueID)
      if walk.scrollSettles[valueID] != scrollSettle { walk.scrollSettles[valueID] = scrollSettle }
    }
  }

  /// What a `RUN_ACTION` run can write (`run`'s value actions through `ValueWrites`): the state of
  /// each of its targets.
  struct RunActionWrites {
    private let targets: [(valueID: Int, state: IDState)]

    /// What the targets of `actions` in `walk` hold now.
    init(of actions: [ParsedAction], in walk: WalkState) {
      targets = actions.compactMap(\.output).map { output in
        (output.valueID, IDState(output.valueID, in: walk))
      }
    }

    /// Gives `walk` back the targets' captured states.
    func restore(into walk: inout WalkState) {
      for target in targets { target.state.restore(at: target.valueID, into: &walk) }
    }
  }

  /// The session's value tables.
  struct ValueTables {
    /// Current float value by id (`RcPlayerState.floats`).
    var floats: [Int: Float]
    /// Current integer value by id (`RcPlayerState.integers`).
    var integers: [Int: Int]
    /// Current colour by id (`RcPlayerState.colors`).
    var colors: [Int: UInt32]
    /// Current text by id; each resolution resets it to the document's plus `textOverrides`
    /// (`RcPlayerState.beginFrame`).
    var texts: NativeSwiftTextTable
    /// Each `MatrixExpression` step's 4x4 value, as the last walk evaluated it (Kotlin
    /// `matrixValues`).
    var matrices: [Int: [Float]]
  }

  /// What one id holds in each of the session's value tables.
  struct ValuesAtID: Equatable {
    let float: Float?
    let integer: Int?
    let color: UInt32?
    let text: String?
    let matrix: [Float]?

    private init(float: Float?, integer: Int?, color: UInt32?, text: String?, matrix: [Float]?) {
      (self.float, self.integer, self.color, self.text, self.matrix) =
        (float, integer, color, text, matrix)
    }

    init(_ valueID: Int, in tables: ValueTables) {
      float = tables.floats[valueID]
      integer = tables.integers[valueID]
      color = tables.colors[valueID]
      text = tables.texts[valueID]
      // Most documents have no matrix: skip hashing the id for an empty table.
      matrix = tables.matrices.isEmpty ? nil : tables.matrices[valueID]
    }

    /// These values with `text` in place of the one read from the tables.
    func replacingText(with text: String?) -> Self {
      Self(float: float, integer: integer, color: color, text: text, matrix: matrix)
    }

    /// Puts these values back at `valueID`, unset where they were unset. Writes only a table whose
    /// value differs, as a write copies a table another state shares.
    func store(at valueID: Int, in tables: inout ValueTables) {
      typealias Same = NativeSwiftKotlinEquality
      if !Same.sameBitsOrBothNaN(tables.floats[valueID], float) { tables.floats[valueID] = float }
      if tables.integers[valueID] != integer { tables.integers[valueID] = integer }
      if tables.colors[valueID] != color { tables.colors[valueID] = color }
      if !Same.sameCodeUnits(tables.texts[valueID], text) { tables.texts[valueID] = text }
      if matrix != nil || !tables.matrices.isEmpty,
        !Self.sameMatrix(tables.matrices[valueID], matrix)
      {
        tables.matrices[valueID] = matrix
      }
    }

    /// Whether `lhs` and `rhs` hold what `store` leaves alone: a NaN that stays put has not moved.
    static func == (lhs: Self, rhs: Self) -> Bool {
      NativeSwiftKotlinEquality.sameBitsOrBothNaN(lhs.float, rhs.float)
        && lhs.integer == rhs.integer && lhs.color == rhs.color
        && NativeSwiftKotlinEquality.sameCodeUnits(lhs.text, rhs.text)
        && sameMatrix(lhs.matrix, rhs.matrix)
    }

    /// `sameBitsOrBothNaN` for matrices, with nil equal only to nil.
    private static func sameMatrix(_ lhs: [Float]?, _ rhs: [Float]?) -> Bool {
      guard let lhs, let rhs else { return lhs == nil && rhs == nil }

      return NativeSwiftKotlinEquality.sameBitsOrBothNaN(lhs, rhs)
    }
  }
}

/// Texts by id: the document's constants under the texts written since. A copy of the state
/// copies only the written texts, so a frame costs nothing per constant.
struct NativeSwiftTextTable: Sendable {
  /// The document's text constants, never written.
  private let constants: [Int: String]
  /// Each written text that differs from its constant; nil where a write removed the text.
  private var written: [Int: String?] = [:]

  init(constants: [Int: String]) {
    self.constants = constants
  }

  /// The text at `textID`; writing its constant back, code unit for code unit, drops the write.
  subscript(textID: Int) -> String? {
    get {
      switch written[textID] {
      case .some(let text): text
      case .none: constants[textID]
      }
    }
    set {
      let isTheConstant =
        switch (newValue, constants[textID]) {
        case (.none, .none): true
        case (.some(let text), .some(let constant)):
          NativeSwiftKotlinEquality.sameCodeUnits(text, constant)
        default: false
        }
      if isTheConstant {
        written.removeValue(forKey: textID)
      } else {
        written.updateValue(newValue, forKey: textID)
      }
    }
  }

  /// The document's text at `textID`, whatever a write left there since.
  func documentText(at textID: Int) -> String? {
    constants[textID]
  }

  /// Every text, as one dictionary. O(constants + written)
  var allTexts: [Int: String] {
    written.reduce(into: constants) { texts, write in texts[write.key] = write.value }
  }
}
