import Foundation

/// A frame's state: the frame a host shows, what a walk reads and writes, and its `RUN_ACTION` state.
extension NativeSwiftDocumentSession {
  /// The frame a host shows: everything a paint of it reads, its effects, and what tells a repeat
  /// of its instant. Built on a candidate copy and published once its snapshot succeeded.
  struct AcceptedFrame {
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
    /// Whether runs build effects: only in the first walk of an instant, never in a paint pass.
    let producesEffects: Bool
    /// Whether the settle walk runs the actions now, for their values only.
    var isSettling = false

    /// Nil for a document without `RUN_ACTION`.
    init?(of document: ParsedDocument, producesEffects: Bool) {
      guard !document.runActions.isEmpty else { return nil }

      writesBeforeFirstRun = Array(repeating: nil, count: document.runActions.count)
      self.producesEffects = producesEffects
    }
  }
}

extension NativeSwiftDocumentSession {
  /// What a walk reads and writes besides the clock and the measured sizes: the value tables, who
  /// owns each value, the host's inputs and the settling scrolls. Copy-on-write tables, so keeping
  /// it costs a table copy only once the session writes.
  struct WalkState: Equatable {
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

    /// Whether this state holds what `other` holds, texts code unit for code unit. O(1) for
    /// tables sharing storage, O(n) for texts.
    func holdsTheSame(as other: WalkState) -> Bool {
      // Swift's `==` equates canonically equivalent texts; a host's write keeps its code units.
      self == other
        && Self.sameTables(
          tables.texts, other.tables.texts, same: NativeSwiftKotlinEquality.sameCodeUnits)
        && Self.sameTables(
          textOverrides, other.textOverrides, same: NativeSwiftKotlinEquality.sameCodeUnits)
    }

    /// Whether `table` and `other` hold the same ids with values `same` equates.
    static func sameTables<Value>(
      _ table: [Int: Value], _ other: [Int: Value], same: (Value?, Value?) -> Bool
    ) -> Bool {
      table.count == other.count && table.allSatisfy { same($0.value, other[$0.key]) }
    }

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

    /// This state with what changed from `end` to `current`: a frame's start with the host's
    /// changes since the frame ended, per id in the tables and sets.
    func replaying(changesFrom end: WalkState, to current: WalkState) -> WalkState {
      // Nothing changed since the frame ended, as for most refinements: no per-field replay.
      guard !current.holdsTheSame(as: end) else { return self }
      func replayed<T: Equatable>(_ path: KeyPath<WalkState, T>) -> T {
        current[keyPath: path] == end[keyPath: path] ? self[keyPath: path] : current[keyPath: path]
      }
      func replayed<Value>(
        _ path: KeyPath<WalkState, [Int: Value]>, same: (Value?, Value?) -> Bool
      ) -> [Int: Value] {
        let (endValues, currentValues) = (end[keyPath: path], current[keyPath: path])
        guard !Self.sameTables(currentValues, endValues, same: same) else {
          return self[keyPath: path]
        }
        var values = self[keyPath: path]
        for (valueID, value) in currentValues where !same(endValues[valueID], value) {
          values[valueID] = value
        }
        for valueID in endValues.keys where currentValues[valueID] == nil {
          values.removeValue(forKey: valueID)
        }
        return values
      }
      func replayed<Value: Equatable>(_ path: KeyPath<WalkState, [Int: Value]>) -> [Int: Value] {
        // Equal tables sharing storage compare in O(1).
        guard current[keyPath: path] != end[keyPath: path] else { return self[keyPath: path] }
        return replayed(path, same: ==)
      }
      // Swift's `==` equates canonically equivalent texts; a host's write keeps its code units.
      func replayedTexts(_ path: KeyPath<WalkState, [Int: String]>) -> [Int: String] {
        replayed(path, same: NativeSwiftKotlinEquality.sameCodeUnits)
      }
      func replayed(_ path: KeyPath<WalkState, Set<Int>>) -> Set<Int> {
        let (endIDs, currentIDs) = (end[keyPath: path], current[keyPath: path])
        guard currentIDs != endIDs else { return self[keyPath: path] }
        return self[keyPath: path].subtracting(endIDs.subtracting(currentIDs))
          .union(currentIDs.subtracting(endIDs))
      }
      var state = self
      state.tables.floats = replayed(\.tables.floats)
      state.tables.integers = replayed(\.tables.integers)
      state.tables.colors = replayed(\.tables.colors)
      state.tables.texts = replayedTexts(\.tables.texts)
      state.tables.matrices = replayed(\.tables.matrices)
      state.textOverrides = replayedTexts(\.textOverrides)
      state.textIDsWrittenSinceFrameStart = replayed(\.textIDsWrittenSinceFrameStart)
      state.overriddenFloats = replayed(\.overriddenFloats)
      state.overriddenIntegers = replayed(\.overriddenIntegers)
      state.claimedSystemIDs = replayed(\.claimedSystemIDs)
      state.writtenFloatIDs = replayed(\.writtenFloatIDs)
      state.writtenIntegerAndTextIDs = replayed(\.writtenIntegerAndTextIDs)
      state.hostTextIDs = replayed(\.hostTextIDs)
      state.hostSetColors = replayed(\.hostSetColors)
      state.longOverrides = replayed(\.longOverrides)
      state.floatArrayOverrides = replayed(\.floatArrayOverrides)
      state.hostDensity = replayed(\.hostDensity)
      state.hostFontScale = replayed(\.hostFontScale)
      state.requestedTheme = replayed(\.requestedTheme)
      state.scrollSettles = replayed(\.scrollSettles)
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
