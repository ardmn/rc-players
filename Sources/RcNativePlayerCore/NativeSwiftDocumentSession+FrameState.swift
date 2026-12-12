import Foundation

/// A frame's state: the frame a host shows, what a walk reads and writes, and its `RUN_ACTION` state.
extension NativeSwiftDocumentSession {
  /// What a change outside any frame leaves stale.
  enum Staleness {
    /// Nothing a frame reads changed.
    case nothing
    /// What a frame reads changed, so the accepted frame is stale.
    case acceptedFrame
    /// What a walk reads changed, so the last resolution is stale too.
    case acceptedFrameAndResolution
  }

  /// The one way to change what frames read outside a frame (host write, event walk, gesture,
  /// particle query, probe): runs `change` and marks stale what it returns. A throw marks nothing;
  /// every `change` rolls itself back but an event's walk and a gesture's actions, which keep
  /// what they wrote.
  @discardableResult
  func changingOutsideAFrame(byAHostWrite: Bool = false, _ change: () throws -> Staleness) rethrows
    -> Staleness
  {
    // Any other change may move an id a host write left, so the history takes those ids first.
    if !byAHostWrite { history.takeHostWrites(from: liveState.walk) }
    let staleness = try change()
    history.invalidate(staleness)
    return staleness
  }

  /// The frame a host shows: the state it started from, its instant and its snapshot.
  /// Built from a frame that resolved and published once its snapshot succeeded. A class: a reused
  /// snapshot and every paint read it without copying its state.
  final class AcceptedFrame {
    /// The state a replay of the frame (a paint, a repeat of its instant) starts from: the state
    /// the frame left, with the walk state its walk started from and the particles it left.
    let start: FrameState
    /// The host's measurements the frame resolved with, which probes and releases reuse.
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    let snapshot: NativeSwiftDocumentSnapshot
    /// Whether nothing in the frame moved with the clock at its own instant; a snapshot at another
    /// instant also needs nothing to move at that one (`reusableSnapshot`'s `stillAt`).
    let isStill: Bool

    /// - Parameters:
    ///   - startWalk: the walk state the frame's walk started from.
    ///   - end: the state the frame left.
    init(
      startWalk: WalkState, end: FrameState, particleVariableIDs: [Int],
      measuredComponents: [Int: NativeSwiftMeasuredSize], snapshot: NativeSwiftDocumentSnapshot,
      isStill: Bool
    ) {
      var start = end
      start.walk = startWalk.withParticles(particleVariableIDs, from: end.walk.tables)
      (self.start, self.measuredComponents) = (start, measuredComponents)
      (self.snapshot, self.isStill) = (snapshot, isStill)
    }

    /// Whether a frame at `timeSeconds` and `wallClock` is at this frame's instant: the same time
    /// and the same wall clock, as a new wall clock makes a new frame.
    func isAt(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) -> Bool {
      start.frameTimeSeconds == timeSeconds && start.frameWallClock == wallClock
    }

    /// This frame's snapshot, for a session where nothing a frame reads changed since it: at its
    /// instant and clock with every one of `bindings` at its size, or, while `stillAt`, at its
    /// measurements.
    func reusableSnapshot(
      timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
      measuredComponents: [Int: NativeSwiftMeasuredSize], bindings: [ParsedComponentValue],
      stillAt: () -> Bool
    ) -> NativeSwiftDocumentSnapshot? {
      let showsItAgain =
        if isAt(timeSeconds: timeSeconds, wallClock: wallClock) {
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

  /// When the particle systems step: once per new frame, and once per instant for a probe or a
  /// particle query, whose step a frame at that instant takes as its own.
  struct ParticleClock {
    /// The instant the systems last stepped to, and whether a frame took that step.
    private var lastStep: (timeSeconds: TimeInterval, byAFrame: Bool)?

    /// Whether the systems step for an advance to `timeSeconds`, by a frame or not; records it.
    mutating func steps(to timeSeconds: TimeInterval, byAFrame: Bool) -> Bool {
      guard let lastStep, lastStep.timeSeconds == timeSeconds, !(byAFrame && lastStep.byAFrame)
      else {
        lastStep = (timeSeconds, byAFrame)
        return true
      }

      if byAFrame { self.lastStep = (timeSeconds, true) }
      return false
    }
  }

  /// The accepted frame and what a repeat of its instant starts from. A value: a frame that throws
  /// rolls the history back by assigning the copy saved before it.
  struct AcceptedFrameHistory {
    /// The frame the host shows; only `publish` sets it.
    private(set) var frame: AcceptedFrame?
    /// What the host's writes since `frame` left at ids another change has reached since: a repeat
    /// of its instant starts from its start with these, as the next frame would.
    private(set) var hostWriteResults: [Int: IDState] = [:]
    /// Ids a host write changed since `frame` whose state the live state still holds as the writes
    /// left it, until `takeHostWrites` copies it into `hostWriteResults`.
    private(set) var idsHostWritesLeftLive: Set<Int> = []
    /// The host's document-wide settings as the live state got them; nil while no write since
    /// `frame` changed one.
    private var hostSettings: HostSettings?
    /// Whether `frame` and the last resolution are still current; `publish` makes `frame` current
    /// and only `changingOutsideAFrame` makes it stale.
    private(set) var freshness = FrameFreshness()

    /// Whether anything a frame reads changed since `frame`.
    var changed: Bool { freshness.changedSinceTheAcceptedFrame }

    /// Marks stale what a change outside any frame left stale.
    fileprivate mutating func invalidate(_ staleness: Staleness) {
      freshness.invalidate(staleness)
    }

    /// Marks a resolution as running; only a finished one counts for `resolveUnlessResolved`.
    mutating func beginResolution() {
      freshness.beginResolution()
    }

    /// Marks the resolution at `timeSeconds` as finished.
    mutating func finishResolution(at timeSeconds: TimeInterval) {
      freshness.finishResolution(at: timeSeconds)
    }

    /// Records that a host's write changed `valueID`, which the live state now holds.
    mutating func recordHostWrite(at valueID: Int) {
      idsHostWritesLeftLive.insert(valueID)
    }

    /// Copies what `live` holds at each of `idsHostWritesLeftLive` into `hostWriteResults`, before
    /// a change other than a host write moves it.
    mutating func takeHostWrites(from live: WalkState) {
      guard !idsHostWritesLeftLive.isEmpty else { return }

      for valueID in idsHostWritesLeftLive {
        hostWriteResults[valueID] = IDState(valueID, in: live)
      }
      idsHostWritesLeftLive.removeAll(keepingCapacity: true)
    }

    /// Records the host's settings as a write left them.
    mutating func recordHostWrite(_ settings: HostSettings) {
      hostSettings = settings
    }

    /// The state a frame at `timeSeconds` and `wallClock` starts from when it repeats the accepted
    /// frame's instant: the frame's start with what the host's writes since left, `live` holding
    /// those of `idsHostWritesLeftLive`; nil for a new frame.
    func startForRepeat(
      at timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?, live: WalkState
    ) -> FrameState? {
      guard let frame, frame.isAt(timeSeconds: timeSeconds, wallClock: wallClock) else {
        return nil
      }

      var start = frame.start
      for (valueID, state) in hostWriteResults { state.restore(at: valueID, into: &start.walk) }
      for valueID in idsHostWritesLeftLive {
        IDState(valueID, in: live).restore(at: valueID, into: &start.walk)
      }
      hostSettings?.store(into: &start)
      return start
    }

    /// `frame`, when nothing a frame reads changed since it: its snapshot may be shown again.
    var unchangedFrame: AcceptedFrame? { changed ? nil : frame }

    /// Makes `frame` the accepted frame, which repeats start from, with nothing changed since.
    mutating func publish(_ frame: AcceptedFrame) {
      self.frame = frame
      hostWriteResults.removeAll(keepingCapacity: true)
      idsHostWritesLeftLive.removeAll(keepingCapacity: true)
      hostSettings = nil
      freshness.acceptFrame()
    }
  }

  /// Whether the accepted frame and the last resolution are still current: a change outside any
  /// frame makes the frame stale, and the resolution too when a walk reads what it changed.
  struct FrameFreshness {
    /// Whether anything a frame reads changed since the accepted frame.
    private(set) var changedSinceTheAcceptedFrame = false
    /// The instant of the last finished resolution; nil before the first, while one runs and once
    /// a change a walk reads makes it stale.
    private(set) var resolvedTime: TimeInterval?

    /// Records what a change outside any frame left stale.
    fileprivate mutating func invalidate(_ staleness: Staleness) {
      switch staleness {
      case .nothing: break
      case .acceptedFrame: changedSinceTheAcceptedFrame = true
      case .acceptedFrameAndResolution: (changedSinceTheAcceptedFrame, resolvedTime) = (true, nil)
      }
    }

    mutating func beginResolution() {
      resolvedTime = nil
    }

    mutating func finishResolution(at timeSeconds: TimeInterval) {
      resolvedTime = timeSeconds
    }

    fileprivate mutating func acceptFrame() {
      changedSinceTheAcceptedFrame = false
    }
  }

  /// A frame `resolveFrame` walked.
  struct ResolvedFrame {
    /// The walk state the frame's walk started from.
    let start: WalkState
    /// The effects of its run actions; none unless the walk produces effects.
    let runActionEffects: [FrameEffect]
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
    /// Whether the last frame's walk left one of `idsReadFromAWalksStart` other than it found it:
    /// the next walk may then move a value, so the snapshot is reused only once it did not.
    var lastWalkMovedAValue = false
    /// The custom visibility animations playing, by component.
    var visibilityTracker = NativeSwiftVisibilityTracker()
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
        values: ValuesAtID(valueID, in: tables), textOverride: textOverrides[valueID],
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
      let values: ValuesAtID
      let textOverride: String?
      let longOverride: Int64?
      let floatArrayOverride: [Float]?
      /// Whether the id is in each id set `forEachRecord` visits, in its order.
      let records: [Bool]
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

    /// Gives `walk` back this state at `valueID`; another id's settle stays as it is.
    func restore(at valueID: Int, into walk: inout WalkState) {
      walk.store(slice, at: valueID)
      if walk.scrollSettles[valueID] != scrollSettle { walk.scrollSettles[valueID] = scrollSettle }
    }
  }

  /// What a host sets for the whole document rather than at an id.
  struct HostSettings {
    let requestedTheme: Int
    let hostDensity: Float
    let hostFontScale: Float
    let firstPaintSeconds: TimeInterval?
    let visibilityAnimationsEnabled: Bool

    /// The settings `state` holds.
    init(of state: FrameState) {
      (requestedTheme, hostDensity, hostFontScale) = (
        state.walk.requestedTheme, state.walk.hostDensity, state.walk.hostFontScale
      )
      firstPaintSeconds = state.firstPaintSeconds
      visibilityAnimationsEnabled = state.visibilityTracker.animationsEnabled
    }

    /// Gives `state` these settings.
    func store(into state: inout FrameState) {
      (state.walk.requestedTheme, state.walk.hostDensity, state.walk.hostFontScale) = (
        requestedTheme, hostDensity, hostFontScale
      )
      state.firstPaintSeconds = firstPaintSeconds
      if state.visibilityTracker.animationsEnabled != visibilityAnimationsEnabled {
        state.visibilityTracker.animationsEnabled = visibilityAnimationsEnabled
      }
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

    init(_ valueID: Int, in tables: ValueTables) {
      float = tables.floats[valueID]
      integer = tables.integers[valueID]
      color = tables.colors[valueID]
      text = tables.texts[valueID]
      // Most documents have no matrix: skip hashing the id for an empty table.
      matrix = tables.matrices.isEmpty ? nil : tables.matrices[valueID]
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

  /// Every text, as one dictionary. O(constants + written)
  var allTexts: [Int: String] {
    written.reduce(into: constants) { texts, write in texts[write.key] = write.value }
  }
}
