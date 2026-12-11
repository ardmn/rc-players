import Foundation

/// A frame's state: the frame a host shows, what a walk reads and writes, and its `RUN_ACTION` state.
extension NativeSwiftDocumentSession {
  /// The frame a host shows: everything a paint of it reads, its effects, and what tells a repeat
  /// of its instant. Built on a candidate copy and published once its snapshot succeeded. A class:
  /// every frame copies the session twice, and a reused snapshot reads it, without copying it.
  final class AcceptedFrame {
    let timeSeconds: TimeInterval
    let wallClock: NativeSwiftWallClock?
    /// The walk state the frame's walk started from, which its paint passes start from.
    let start: WalkState
    /// The walk state the frame left; a repeat of its instant replays the changes since.
    let end: WalkState
    /// The host's measurements the frame resolved with, which probes and releases reuse.
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    /// What the frame's `publishComponentValues` gave each of `document.componentValues`.
    let publishedComponentValues: [Float?]
    /// The particle variables as the frame's particles left them.
    let particleValues: [(variableID: Int, values: TableValues)]
    /// Each impulse's phase in the frame.
    let impulsePhases: [Int: NativeSwiftImpulsePhase]
    /// The frame's run action and frame effects; nil for a repeat of the instant before it.
    let effects: [NativeSwiftEvent]?
    let snapshot: NativeSwiftDocumentSnapshot
    /// Whether nothing in the frame moves with the clock, so a snapshot at another instant at the
    /// same measurements shows it again.
    let isStill: Bool

    init(
      timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?, start: WalkState, end: WalkState,
      measuredComponents: [Int: NativeSwiftMeasuredSize], publishedComponentValues: [Float?],
      particleValues: [(variableID: Int, values: TableValues)],
      impulsePhases: [Int: NativeSwiftImpulsePhase], effects: [NativeSwiftEvent]?,
      snapshot: NativeSwiftDocumentSnapshot, isStill: Bool
    ) {
      (self.timeSeconds, self.wallClock, self.start, self.end) = (
        timeSeconds, wallClock, start, end
      )
      self.measuredComponents = measuredComponents
      self.publishedComponentValues = publishedComponentValues
      (self.particleValues, self.impulsePhases) = (particleValues, impulsePhases)
      (self.effects, self.snapshot, self.isStill) = (effects, snapshot, isStill)
    }

    /// This frame's snapshot when nothing a frame reads `changed` since it: at its instant and
    /// clock with every one of `bindings` at its size, or, while `stillAt`, at its measurements.
    func reusableSnapshot(
      changed: ChangesSinceFrame, timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
      measuredComponents: [Int: NativeSwiftMeasuredSize], bindings: [ParsedComponentValue],
      stillAt: () -> Bool
    ) -> NativeSwiftDocumentSnapshot? {
      guard changed.isEmpty else { return nil }

      let showsItAgain =
        if self.timeSeconds == timeSeconds, self.wallClock == wallClock {
          bindings.allSatisfy { binding in
            NativeSwiftDocumentSession.measuredSize(of: binding, in: measuredComponents)?.bitPattern
              == NativeSwiftDocumentSession.measuredSize(of: binding, in: self.measuredComponents)?
              .bitPattern
          }
        } else {
          isStill && measuredComponents == self.measuredComponents && stillAt()
        }
      return showsItAgain ? snapshot : nil
    }

  }

  /// What changed since a frame: whether anything a frame reads, and the ids a host wrote,
  /// whatever the values, which a repeat of the frame's instant replays onto its start.
  struct ChangesSinceFrame {
    private(set) var isEmpty = true
    private(set) var valueIDs: Set<Int> = []

    /// Records a change that wrote `valueIDs`.
    mutating func record(writing valueIDs: some Sequence<Int> = EmptyCollection()) {
      isEmpty = false
      self.valueIDs.formUnion(valueIDs)
    }
  }

  /// A frame `resolveFrame` walked.
  struct ResolvedFrame {
    /// The walk state the frame's walk started from.
    let start: WalkState
    /// The effects of its run actions; nil for a repeat of the accepted frame's instant.
    let runActionEffects: [NativeSwiftEvent]?
  }

  /// One frame walk's or paint pass's `RUN_ACTION` state: what each action's runs change, before
  /// its first run, and the effects of its run at its document position.
  struct FrameActions {
    /// For each of `document.runActions`, nil until a run of it finishes.
    var writesBeforeFirstRun: [RunActionWrites?]
    /// The effects of the runs in the wire-order walk, in document order.
    var effects: [NativeSwiftEvent] = []

    /// Nil for a document without `RUN_ACTION`.
    init?(of document: ParsedDocument) {
      guard !document.runActions.isEmpty else { return nil }

      writesBeforeFirstRun = Array(repeating: nil, count: document.runActions.count)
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
    /// Written only through `overrideText(textID:text:)`.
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

    /// What this state holds at `valueID`.
    func slice(at valueID: Int) -> Slice {
      var state = self
      var records: [Bool] = []
      state.forEachRecord { records.append($0.contains(valueID)) }
      return Slice(
        values: TableValues(of: valueID, in: tables), textOverride: textOverrides[valueID],
        longOverride: longOverrides[valueID], floatArrayOverride: floatArrayOverrides[valueID],
        records: records)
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

    /// Each id set a `Slice` records membership of, in one order.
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
      let values: TableValues
      let textOverride: String?
      let longOverride: Int64?
      let floatArrayOverride: [Float]?
      /// Whether the id is in each id set `forEachRecord` visits, in its order.
      let records: [Bool]
    }

    /// `start` with what this state holds at `valueIDs` and in the host's settings: a frame's
    /// start with the host's writes since the frame, an equal value counting like any other.
    func replaying(_ valueIDs: Set<Int>, onto start: WalkState) -> WalkState {
      var state = start
      for valueID in valueIDs { state.store(slice(at: valueID), at: valueID) }
      state.hostDensity = hostDensity
      state.hostFontScale = hostFontScale
      state.requestedTheme = requestedTheme
      state.scrollSettles = scrollSettles
      return state
    }
  }

  /// What a `RUN_ACTION` run can write (`run`'s value actions through `ValueWrites`): its targets'
  /// slices of the walk state, and the settling scrolls a float write ends.
  struct RunActionWrites {
    private let targets: [(valueID: Int, slice: WalkState.Slice)]
    private let scrollSettles: NativeSwiftSettlingScrolls

    /// What `step`'s targets in `state` hold now.
    init(of step: ParsedResolutionStep, in state: WalkState) {
      var targets: [(valueID: Int, slice: WalkState.Slice)] = []
      step.forEachOutputID { valueID, _ in targets.append((valueID, state.slice(at: valueID))) }
      self.targets = targets
      scrollSettles = state.scrollSettles
    }

    /// Gives `state` back the captured slices.
    func restore(into state: inout WalkState) {
      for target in targets { state.store(target.slice, at: target.valueID) }
      state.scrollSettles = scrollSettles
    }
  }

  /// The session's value tables, to tell whether a walk moved a value. A NaN counts as moved.
  struct ValueTables: Equatable {
    /// Current float value by id (`RcPlayerState.floats`).
    var floats: [Int: Float]
    /// Current integer value by id (`RcPlayerState.integers`).
    var integers: [Int: Int]
    /// Current colour by id (`RcPlayerState.colors`).
    var colors: [Int: UInt32]
    /// Current text by id; each resolution resets it to the document's plus `textOverrides`
    /// (`RcPlayerState.beginFrame`).
    var texts: [Int: String]
    /// Each `MatrixExpression` step's 4x4 value, as the last walk evaluated it (Kotlin
    /// `matrixValues`).
    var matrices: [Int: [Float]]
  }

  /// What one id holds in each of the session's value tables.
  struct TableValues {
    let float: Float?
    let integer: Int?
    let color: UInt32?
    let text: String?
    let matrix: [Float]?

    init(of valueID: Int, in tables: ValueTables) {
      float = tables.floats[valueID]
      integer = tables.integers[valueID]
      color = tables.colors[valueID]
      text = tables.texts[valueID]
      // Most documents have no matrix: skip hashing the id for an empty table.
      matrix = tables.matrices.isEmpty ? nil : tables.matrices[valueID]
    }

    /// Puts these values back at `valueID`, unset where they were unset.
    func store(at valueID: Int, in tables: inout ValueTables) {
      tables.floats[valueID] = float
      tables.integers[valueID] = integer
      tables.colors[valueID] = color
      tables.texts[valueID] = text
      if matrix != nil || !tables.matrices.isEmpty { tables.matrices[valueID] = matrix }
    }
  }
}

// The walk state's fields by name, as the session's code reads and writes them.
extension NativeSwiftDocumentSession {
  var floats: [Int: Float] {
    get { walk.tables.floats }
    _modify { yield &walk.tables.floats }
  }
  var integers: [Int: Int] {
    get { walk.tables.integers }
    _modify { yield &walk.tables.integers }
  }
  var colors: [Int: UInt32] {
    get { walk.tables.colors }
    _modify { yield &walk.tables.colors }
  }
  var texts: [Int: String] {
    get { walk.tables.texts }
    _modify { yield &walk.tables.texts }
  }
  var matrixValues: [Int: [Float]] {
    get { walk.tables.matrices }
    _modify { yield &walk.tables.matrices }
  }
  var textOverrides: [Int: String] {
    get { walk.textOverrides }
    _modify { yield &walk.textOverrides }
  }
  var textIDsWrittenSinceFrameStart: Set<Int> {
    get { walk.textIDsWrittenSinceFrameStart }
    _modify { yield &walk.textIDsWrittenSinceFrameStart }
  }
  var overriddenFloats: Set<Int> {
    get { walk.overriddenFloats }
    _modify { yield &walk.overriddenFloats }
  }
  var overriddenIntegers: Set<Int> {
    get { walk.overriddenIntegers }
    _modify { yield &walk.overriddenIntegers }
  }
  var claimedSystemIDs: Set<Int> {
    get { walk.claimedSystemIDs }
    _modify { yield &walk.claimedSystemIDs }
  }
  var writtenFloatIDs: Set<Int> {
    get { walk.writtenFloatIDs }
    _modify { yield &walk.writtenFloatIDs }
  }
  var writtenIntegerAndTextIDs: Set<Int> {
    get { walk.writtenIntegerAndTextIDs }
    _modify { yield &walk.writtenIntegerAndTextIDs }
  }
  var hostTextIDs: Set<Int> {
    get { walk.hostTextIDs }
    _modify { yield &walk.hostTextIDs }
  }
  var hostSetColors: Set<Int> {
    get { walk.hostSetColors }
    _modify { yield &walk.hostSetColors }
  }
  var longOverrides: [Int: Int64] {
    get { walk.longOverrides }
    _modify { yield &walk.longOverrides }
  }
  var floatArrayOverrides: [Int: [Float]] {
    get { walk.floatArrayOverrides }
    _modify { yield &walk.floatArrayOverrides }
  }
  var hostDensity: Float {
    get { walk.hostDensity }
    _modify { yield &walk.hostDensity }
  }
  var hostFontScale: Float {
    get { walk.hostFontScale }
    _modify { yield &walk.hostFontScale }
  }
  var requestedTheme: Int {
    get { walk.requestedTheme }
    _modify { yield &walk.requestedTheme }
  }
  var scrollSettles: NativeSwiftSettlingScrolls {
    get { walk.scrollSettles }
    _modify { yield &walk.scrollSettles }
  }
}
