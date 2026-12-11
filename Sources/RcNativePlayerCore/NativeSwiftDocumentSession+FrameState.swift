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
  struct WalkState {
    private var tables: ValueTables
    private var textOverrides: [Int: String]
    private var textIDsWrittenSinceFrameStart: Set<Int>
    private var overriddenFloats: Set<Int>
    private var overriddenIntegers: Set<Int>
    private var claimedSystemIDs: Set<Int>
    private var writtenFloatIDs: Set<Int>
    private var writtenIntegerAndTextIDs: Set<Int>
    private var hostTextIDs: Set<Int>
    private var hostSetColors: Set<Int>
    private var longOverrides: [Int: Int64]
    private var floatArrayOverrides: [Int: [Float]]
    private var hostDensity: Float
    private var hostFontScale: Float
    private var requestedTheme: Int
    private var scrollSettles: NativeSwiftSettlingScrolls

    /// What `session` holds now.
    init(of session: NativeSwiftDocumentSession) {
      tables = ValueTables(of: session)
      textOverrides = session.textOverrides
      textIDsWrittenSinceFrameStart = session.textIDsWrittenSinceFrameStart
      overriddenFloats = session.overriddenFloats
      overriddenIntegers = session.overriddenIntegers
      claimedSystemIDs = session.claimedSystemIDs
      writtenFloatIDs = session.writtenFloatIDs
      writtenIntegerAndTextIDs = session.writtenIntegerAndTextIDs
      hostTextIDs = session.hostTextIDs
      hostSetColors = session.hostSetColors
      longOverrides = session.longOverrides
      floatArrayOverrides = session.floatArrayOverrides
      hostDensity = session.hostDensity
      hostFontScale = session.hostFontScale
      requestedTheme = session.requestedTheme
      scrollSettles = session.scrollSettles
    }

    /// Whether this state holds what `other` holds, texts code unit for code unit. O(1) for
    /// tables sharing storage, O(n) for texts.
    func holdsTheSame(as other: WalkState) -> Bool {
      let sameTexts = { (texts: [Int: String], otherTexts: [Int: String]) in
        Self.sameTables(texts, otherTexts, same: NativeSwiftKotlinEquality.sameCodeUnits)
      }
      return tables.floats == other.tables.floats && tables.integers == other.tables.integers
        && tables.colors == other.tables.colors && tables.matrices == other.tables.matrices
        && sameTexts(tables.texts, other.tables.texts)
        && sameTexts(textOverrides, other.textOverrides)
        && textIDsWrittenSinceFrameStart == other.textIDsWrittenSinceFrameStart
        && overriddenFloats == other.overriddenFloats
        && overriddenIntegers == other.overriddenIntegers
        && claimedSystemIDs == other.claimedSystemIDs && writtenFloatIDs == other.writtenFloatIDs
        && writtenIntegerAndTextIDs == other.writtenIntegerAndTextIDs
        && hostTextIDs == other.hostTextIDs && hostSetColors == other.hostSetColors
        && longOverrides == other.longOverrides && floatArrayOverrides == other.floatArrayOverrides
        && hostDensity == other.hostDensity && hostFontScale == other.hostFontScale
        && requestedTheme == other.requestedTheme && scrollSettles == other.scrollSettles
    }

    /// Whether `table` and `other` hold the same ids with values `same` equates.
    static func sameTables<Value>(
      _ table: [Int: Value], _ other: [Int: Value], same: (Value?, Value?) -> Bool
    ) -> Bool {
      table.count == other.count && table.allSatisfy { same($0.value, other[$0.key]) }
    }

    /// The float this state holds at `valueID`.
    func float(at valueID: Int) -> Float? { tables.floats[valueID] }

    /// Whether an action's write holds `valueID`'s float in this state.
    func isOverriddenFloat(_ valueID: Int) -> Bool { overriddenFloats.contains(valueID) }

    /// Gives `session` this state.
    func restore(into session: NativeSwiftDocumentSession) {
      tables.restore(into: session)
      session.textOverrides = textOverrides
      session.textIDsWrittenSinceFrameStart = textIDsWrittenSinceFrameStart
      session.overriddenFloats = overriddenFloats
      session.overriddenIntegers = overriddenIntegers
      session.claimedSystemIDs = claimedSystemIDs
      session.writtenFloatIDs = writtenFloatIDs
      session.writtenIntegerAndTextIDs = writtenIntegerAndTextIDs
      session.hostTextIDs = hostTextIDs
      session.hostSetColors = hostSetColors
      session.longOverrides = longOverrides
      session.floatArrayOverrides = floatArrayOverrides
      session.hostDensity = hostDensity
      session.hostFontScale = hostFontScale
      session.requestedTheme = requestedTheme
      session.scrollSettles = scrollSettles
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
  /// values, override and write records, and the settling scrolls a float write ends.
  struct RunActionWrites {
    private struct Target {
      let valueID: Int
      let values: TableValues
      let textOverride: String?
      let isOverriddenFloat: Bool
      let isOverriddenInteger: Bool
      let isClaimedSystemID: Bool
      let isWrittenFloat: Bool
      let isWrittenIntegerOrText: Bool
      let isHostText: Bool
      let isTextWrittenSinceFrameStart: Bool
    }

    private let targets: [Target]
    private let scrollSettles: NativeSwiftSettlingScrolls

    /// What `step`'s targets in `session` hold now.
    init(of step: ParsedResolutionStep, in session: NativeSwiftDocumentSession) {
      var targets: [Target] = []
      step.forEachOutputID { valueID, _ in
        targets.append(
          Target(
            valueID: valueID, values: TableValues(of: valueID, in: session),
            textOverride: session.textOverrides[valueID],
            isOverriddenFloat: session.overriddenFloats.contains(valueID),
            isOverriddenInteger: session.overriddenIntegers.contains(valueID),
            isClaimedSystemID: session.claimedSystemIDs.contains(valueID),
            isWrittenFloat: session.writtenFloatIDs.contains(valueID),
            isWrittenIntegerOrText: session.writtenIntegerAndTextIDs.contains(valueID),
            isHostText: session.hostTextIDs.contains(valueID),
            isTextWrittenSinceFrameStart: session.textIDsWrittenSinceFrameStart.contains(valueID)))
      }
      self.targets = targets
      scrollSettles = session.scrollSettles
    }

    /// Gives `session` back the captured state.
    func restore(into session: NativeSwiftDocumentSession) {
      func restore(_ isMember: Bool, of valueID: Int, in records: inout Set<Int>) {
        guard records.contains(valueID) != isMember else { return }

        if isMember { records.insert(valueID) } else { records.remove(valueID) }
      }
      for target in targets {
        let valueID = target.valueID
        target.values.store(at: valueID, in: session)
        session.textOverrides[valueID] = target.textOverride
        restore(target.isOverriddenFloat, of: valueID, in: &session.overriddenFloats)
        restore(target.isOverriddenInteger, of: valueID, in: &session.overriddenIntegers)
        restore(target.isClaimedSystemID, of: valueID, in: &session.claimedSystemIDs)
        restore(target.isWrittenFloat, of: valueID, in: &session.writtenFloatIDs)
        restore(target.isWrittenIntegerOrText, of: valueID, in: &session.writtenIntegerAndTextIDs)
        restore(target.isHostText, of: valueID, in: &session.hostTextIDs)
        restore(
          target.isTextWrittenSinceFrameStart, of: valueID,
          in: &session.textIDsWrittenSinceFrameStart)
      }
      session.scrollSettles = scrollSettles
    }
  }

  /// The session's value tables, to tell whether a walk moved a value. A NaN counts as moved.
  struct ValueTables: Equatable {
    var floats: [Int: Float]
    var integers: [Int: Int]
    var colors: [Int: UInt32]
    var texts: [Int: String]
    var matrices: [Int: [Float]]

    init(of session: NativeSwiftDocumentSession) {
      (floats, integers, colors) = (session.floats, session.integers, session.colors)
      (texts, matrices) = (session.texts, session.matrixValues)
    }

    /// Gives `session` these tables.
    func restore(into session: NativeSwiftDocumentSession) {
      (session.floats, session.integers, session.colors) = (floats, integers, colors)
      (session.texts, session.matrixValues) = (texts, matrices)
    }
  }

  /// What one id holds in each of the session's value tables.
  struct TableValues {
    let float: Float?
    let integer: Int?
    let color: UInt32?
    let text: String?
    let matrix: [Float]?

    init(of valueID: Int, in session: NativeSwiftDocumentSession) {
      float = session.floats[valueID]
      integer = session.integers[valueID]
      color = session.colors[valueID]
      text = session.texts[valueID]
      // Most documents have no matrix: skip hashing the id for an empty table.
      matrix = session.matrixValues.isEmpty ? nil : session.matrixValues[valueID]
    }

    /// Puts these values back at `valueID`, unset where they were unset.
    func store(at valueID: Int, in session: NativeSwiftDocumentSession) {
      session.floats[valueID] = float
      session.integers[valueID] = integer
      session.colors[valueID] = color
      session.texts[valueID] = text
      if matrix != nil || !session.matrixValues.isEmpty { session.matrixValues[valueID] = matrix }
    }
  }
}
