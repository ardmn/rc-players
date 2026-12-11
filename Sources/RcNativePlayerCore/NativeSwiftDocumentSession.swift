import Foundation

/// Retained document state with synchronous, internally serialized access across tasks.
///
/// The `NativeSwiftDocumentSession+*.swift` extensions read members that are internal only because
/// `private` stops at the file; every access to them holds `stateLock` (public entry points).
public final class NativeSwiftDocumentSession: @unchecked Sendable {
  // Serializes the synchronous API's access to the session's state and accepted frame. A
  // recursive lock is required because click() forwards to gesture().
  let stateLock = NSRecursiveLock()
  let document: ParsedDocument
  /// What a host may write by name. Immutable, like `document`, so it needs no lock.
  public let namedVariableDeclarations: NativeSwiftNamedVariableDeclarations
  /// Everything a frame reads and writes and the session keeps between frames.
  // Exclusivity checks off (the lock serialises access; they cost ~10%): never pass it `inout`.
  @exclusivity(unchecked) var state: FrameState
  /// System ids the document itself claims; clearing a named value keeps these claimed.
  let documentClaimedSystemIDs: Set<Int>
  /// Ids the document declares as a `FloatConstant`.
  let floatConstantIDs: Set<Int>
  /// Numeric values as the document opened; `clearNamedValue` restores them.
  let recordedFloats: [Int: Float]
  let recordedIntegers: [Int: Int]
  /// The frame the host shows; only `publish` sets it.
  var acceptedFrame: AcceptedFrame?
  /// The state a repeat of the accepted frame's instant starts from: the frame's start with every
  /// host write since (`writeAsHost`); nil while a frame resolves.
  var pendingRepeatStart: FrameState?
  /// Whether anything a frame reads changed since `acceptedFrame`; `publish` clears it.
  var changedSinceAcceptedFrame = false
  /// The `RUN_ACTION` state of the frame walk or paint pass running now; nil outside one, where
  /// `RUN_ACTION` does not run.
  var frameActions: FrameActions?
  /// The effects of the last accepted frame, until `takeFrameEffects`.
  var pendingFrameEffects: [NativeSwiftEvent] = []
  /// How many sound payloads `synthesized` has made from a tone's parameters since the document
  /// opened, in frames this session accepted or actions it ran.
  var synthesizedSounds = 0
  /// How many snapshots this session built while it had `componentSizePaintIDs`.
  private var componentPaintSnapshotVersion: UInt64 = 0

  private init(document: ParsedDocument) {
    self.document = document
    namedVariableDeclarations = NativeSwiftNamedVariableDeclarations(
      variables: document.namedVariables)
    let (floats, integers) = Self.initialNumericViews(of: document)
    (recordedFloats, recordedIntegers) = (floats, integers)
    floatConstantIDs = Set(
      document.numericConstants.compactMap {
        if case .float(let constantID, _) = $0 { constantID } else { nil }
      })
    let claimed = Self.systemIDsClaimed(by: document)
    documentClaimedSystemIDs = claimed
    state = FrameState(
      walk: WalkState(
        tables: ValueTables(
          floats: floats, integers: integers, colors: document.colors, texts: document.texts,
          matrices: document.loadedMatrixValues),
        claimedSystemIDs: claimed),
      publishedComponentValues: Array(repeating: nil, count: document.componentValues.count),
      framePaints: Array(repeating: nil, count: document.paintDataStepCount),
      frameDraws: Array(repeating: nil, count: document.drawStepCount))
    // As `RcPlayerState`'s init: input before the first frame must see the clock and density.
    beginFrame(timeSeconds: 0, wallClock: nil)
    if document.drawsAtRoot { applyDataPass() }
  }

  /// What a component value holds before its first layout: AndroidX loads 1 in DATA mode
  /// (eea249910d72 Component.java:260-262), which a step reading forward on the first frame shows.
  private static let unmeasuredComponentValue = 1

  /// Seeded numeric values plus `unmeasuredComponentValue` for undeclared component values.
  private static func initialNumericViews(of document: ParsedDocument) -> ([Int: Float], [Int: Int])
  {
    var (floats, integers) = seededNumericViews(of: document)
    let capacity =
      floats.count + document.resolutionSteps.count + document.componentValues.count
      + NativeSwiftSystemVariables.allIDs.count
    floats.reserveCapacity(capacity)
    integers.reserveCapacity(capacity)
    for binding in document.componentValues where floats[binding.valueID] == nil {
      floats[binding.valueID] = Float(unmeasuredComponentValue)
      integers[binding.valueID] = unmeasuredComponentValue
    }
    return (floats, integers)
  }

  /// System ids the document declares a value at, so the player never loads them
  /// (`rcClaimedSystemIdsOf`).
  private static func systemIDsClaimed(by document: ParsedDocument) -> Set<Int> {
    let isSystem = NativeSwiftSystemVariables.isSystem
    let constantIDs = document.numericConstants.lazy.map(\.id)
    let componentValueIDs = document.componentValues.lazy.map(\.valueID)
    // The decoder turns a `FloatConstant` that references another value into an expression.
    let referencingConstantIDs = document.expressions.lazy
      .filter { $0.opcode == NativeSwiftWireOpcode.dataFloat }.map(\.id)
    return Set(constantIDs.filter(isSystem))
      .union(componentValueIDs.filter(isSystem))
      .union(referencingConstantIDs.filter(isSystem))
  }

  /// The document's numeric constants in wire order, as `RcSeedValues.load` loads them;
  /// computed values come from the first resolution.
  private static func seededNumericViews(of document: ParsedDocument) -> ([Int: Float], [Int: Int])
  {
    var floats: [Int: Float] = [:]
    var integers: [Int: Int] = [:]
    for constant in document.numericConstants {
      switch constant {
      case .float(let id, let value):
        floats[id] = value
        integers[id] = nativeSwiftIntegerView(value)
      case .integer(let id, let value):
        guard integers[id] != value else { continue }
        integers[id] = value
        floats[id] = Float(value)
      }
    }
    return (floats, integers)
  }

  /// Opens a document.
  ///
  /// - Parameter toleratingRootlessData: decode a *data-only* document — one that declares values
  ///   and nothing to draw — instead of refusing it. The conformance lane asks for this so its value
  ///   probes can be answered; a host that is about to render keeps the default and is told the
  ///   document has nothing to paint.
  public static func open(
    data: Data, toleratingRootlessData: Bool = false
  ) throws -> NativeSwiftDocumentSession {
    open(
      prepared: try NativeSwiftPreparedDocument.decode(
        data: data, toleratingRootlessData: toleratingRootlessData))
  }

  /// Opens a fresh session over an already-decoded ``NativeSwiftPreparedDocument``.
  ///
  /// The returned session shares the immutable parsed AST and owns its own frame state (values,
  /// animations, particles) and accepted frame.
  public static func open(
    prepared: NativeSwiftPreparedDocument
  ) -> NativeSwiftDocumentSession {
    NativeSwiftDocumentSession(document: prepared.parsed)
  }

  /// The operation spans of a document the decoder accepts, for structure-aware mutation.
  ///
  /// Data-only documents remain strict by default. The conformance value lane can deliberately
  /// opt into the same rootless mode as ``open(data:toleratingRootlessData:)``.
  @_spi(Conformance) public static func operationSpans(
    in data: Data, toleratingRootlessData: Bool = false
  ) throws -> [NativeSwiftOperationSpan] {
    var spans: [NativeSwiftOperationSpan] = []
    _ = try NativeSwiftDocumentDecoder.decode(
      data, spans: &spans, toleratingRootlessData: toleratingRootlessData)
    return spans
  }

  /// The linked document's top-level operation census, with the header included. This is the
  /// operation model conformance exposes; it intentionally differs from raw wire spans.
  @_spi(Conformance) public var linkedOperationCount: Int { document.linkedOperationCount }

  /// Every operation the document carries on the wire, by opcode, once each and in wire order,
  /// header excluded — the census the reference takes of `document.operations`. Unlike
  /// ``operationSpans(in:toleratingRootlessData:)`` it counts a branch that does not run, and a
  /// macro body once however often it is called.
  @_spi(Conformance) public var operationCensus: [Int] { document.operationCensus }

  /// A session with `other`'s state and frame, and no frame effects.
  init(copying other: NativeSwiftDocumentSession) {
    document = other.document
    namedVariableDeclarations = other.namedVariableDeclarations
    documentClaimedSystemIDs = other.documentClaimedSystemIDs
    floatConstantIDs = other.floatConstantIDs
    recordedFloats = other.recordedFloats
    recordedIntegers = other.recordedIntegers
    state = other.state
    acceptedFrame = other.acceptedFrame
    pendingRepeatStart = other.pendingRepeatStart
    changedSinceAcceptedFrame = other.changedSinceAcceptedFrame
    synthesizedSounds = other.synthesizedSounds
    componentPaintSnapshotVersion = other.componentPaintSnapshotVersion
  }

  /// `body`'s result on the session's state, which is given back after, thrown or not.
  func onScratchState<Result>(_ body: () throws -> Result) rethrows -> Result {
    let saved = state
    defer { state = saved }
    return try body()
  }

  /// Runs `resolve` on the session and, when it throws, gives the session back its state and
  /// whether it changed since the accepted frame.
  func resolveOrRestore(_ resolve: () throws -> Void) rethrows {
    let saved = (state, changedSinceAcceptedFrame)
    do {
      try resolve()
    } catch {
      (state, changedSinceAcceptedFrame) = saved
      throw error
    }
  }

  /// `synthesizedSounds`, read under the lock that serialises the frames that count them.
  @_spi(Conformance) public var synthesizedSoundCount: Int {
    stateLock.lock()
    defer { stateLock.unlock() }
    return synthesizedSounds
  }

  /// A session with this one's state, sharing nothing mutable.
  ///
  /// It exists so a host can re-resolve a snapshot **synchronously**, from inside its own layout
  /// pass, without reaching into the session its frames come from. That matters because `snapshot`
  /// writes as well as reads -- float-to-text conversions, lookups and merges all populate `texts`
  /// -- so calling it from another isolation domain would race whatever is producing frames.
  ///
  /// The copy holds the parsed document, which is immutable once decoded, and its own copies of
  /// everything else. Its state is therefore frozen at the moment it was taken: a host should take
  /// a fresh one with each frame rather than keeping one across document state changes.
  public func detachedCopy() -> NativeSwiftDocumentSession {
    stateLock.lock()
    defer { stateLock.unlock() }
    return NativeSwiftDocumentSession(copying: self)
  }

  /// Tells the document what density it is being played at.
  ///
  /// A `RemoteDensity.Host` capture defers its density instead of folding it in: it writes
  /// expressions over `ID_DENSITY` (27) and `ID_FONT_SIZE` (33), so the same document resolves at
  /// whatever the player supplies. Left unsaid, the native player plays at 1.0 — which is the
  /// density its default layout mode resolves dp geometry at, so the two agree by construction.
  /// A host reproducing Android geometry supplies its real playback density here.
  ///
  /// Non-finite and non-positive values are ignored rather than stored: both reach a document as a
  /// divisor, and a host that reports a zero density mid-layout should not turn the frame's
  /// geometry into NaN.
  public func setHostDensity(_ density: Float, fontScale: Float = 1) {
    stateLock.lock()
    defer { stateLock.unlock() }
    writeAsHost {
      if density.isFinite, density > 0 { state.walk.hostDensity = density }
      if fontScale.isFinite, fontScale > 0 { state.walk.hostFontScale = fontScale }
      // Published now (`RcPlayerState.setHostDensity`) so input before the next frame sees it.
      loadHostDensity()
    }
    invalidateResolution()
  }

  /// Pins the instant the document was first painted, on the `timeSeconds` clock.
  ///
  /// A host that renders frames from a fresh session each time — the conformance batch — would
  /// otherwise latch every frame as the first, and a marquee would never move. The reference
  /// harness holds its clock one second before a frame sequence's base through the warm-up paints,
  /// so that is the instant it names here.
  public func setFirstPaintTime(_ seconds: TimeInterval) {
    stateLock.lock()
    defer { stateLock.unlock() }
    writeAsHost { state.firstPaintSeconds = seconds }
    changedSinceAcceptedFrame = true
  }

  /// Seconds since the first paint; the first snapshot latches it.
  private func marqueeElapsedSeconds(at timeSeconds: TimeInterval) -> TimeInterval {
    if state.firstPaintSeconds == nil { state.firstPaintSeconds = timeSeconds }
    return max(timeSeconds - (state.firstPaintSeconds ?? timeSeconds), 0)
  }

  /// Whether a component's change of visibility plays its custom visibility animation — the
  /// reference's `isAnimationEnabled`. On by default. A host turns it off when it stops advancing
  /// frames for Reduce Motion, so a change lands at once instead of stalling part-way; turning it
  /// off ends the animations playing.
  public func setVisibilityAnimationsEnabled(_ enabled: Bool) {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard state.visibilityTracker.animationsEnabled != enabled else { return }
    writeAsHost { state.visibilityTracker.animationsEnabled = enabled }
    changedSinceAcceptedFrame = true
  }

  /// The theme the host is showing: `NativeSwiftTheme.dark`, `.light` or `.unspecified`.
  ///
  /// Unspecified resolves `ColorTheme` as light, matching the reference JVM lane. `THEME`-scoped
  /// operations are not filtered yet. Takes effect at the next resolution.
  public func setRequestedTheme(_ theme: Int) {
    stateLock.lock()
    defer { stateLock.unlock() }
    writeAsHost { state.walk.requestedTheme = theme }
    invalidateResolution()
  }

  /// - Parameter measuredComponents: what the host laid each bound component out at, once it knows.
  ///   A component named here resolves its width and height bindings from the measurement; one that
  ///   is absent falls back to this core's own estimate, which is what every caller got before this
  ///   parameter existed. Pass nothing on the first pass -- there is nothing to measure yet. A
  ///   measurement's `scroll` is loaded into the session and stays, as a layout's values do.
  /// - Parameter wallClock: the host's absolute time, for a document that reads a calendar or
  ///   time-of-day variable. Omitted, those variables are left unset and the elapsed clock is the
  ///   only one a document can animate off.
  public func snapshot(
    timeSeconds: TimeInterval = 0, wallClock: NativeSwiftWallClock? = nil,
    measuredComponents: [Int: NativeSwiftMeasuredSize] = [:]
  ) throws -> NativeSwiftDocumentSnapshot {
    stateLock.lock()
    defer { stateLock.unlock() }
    // Taken before the frame's first write: a throw gives back what the session had before it.
    let saved = (state, changedSinceAcceptedFrame, pendingRepeatStart)
    // A measurement is a frame input, as the measured sizes are: only a moved value is a write.
    let layoutWrites = scrollExtentWrites { measuredComponents[$0]?.scroll }
    let layoutMoved = layoutWrites.contains {
      state.walk.tables.floats[$0.key]?.bitPattern != $0.value.bitPattern
    }
    if !layoutWrites.isEmpty { writeAsHost { _ = loadLayoutFloats(layoutWrites) } }
    if layoutMoved { invalidateResolution() }
    if advanceScrollSettles(to: timeSeconds) {
      invalidateResolution()
    }
    if !changedSinceAcceptedFrame,
      let reused = acceptedFrame?.reusableSnapshot(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        bindings: document.componentValues,
        stillAt: { canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock) })
    {
      return reused
    }
    // A frame at the accepted frame's instant and clock (AppKit refining its measurements) replays
    // it from its start with the host's writes since; a new wall clock makes a new frame.
    let repeatsTheAcceptedFrame =
      acceptedFrame?.end.frameTimeSeconds == timeSeconds
      && acceptedFrame?.end.frameWallClock == wallClock
    let repeatStart = repeatsTheAcceptedFrame ? pendingRepeatStart : nil
    pendingRepeatStart = nil
    do {
      if let repeatStart { state = repeatStart }
      let frame = try acceptableFrame(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        kind: repeatStart == nil ? .frame : .repeatedFrame)
      publish(frame)
      return frame.snapshot
    } catch {
      (state, changedSinceAcceptedFrame, pendingRepeatStart) = saved
      throw error
    }
  }

  /// Makes `frame` the frame paints and repeats read, with its effects: the one place a frame is
  /// accepted, once its snapshot succeeded.
  private func publish(_ frame: AcceptedFrame) {
    acceptedFrame = frame
    pendingRepeatStart = frame.start
    changedSinceAcceptedFrame = false
    if let effects = frame.effects { pendingFrameEffects = effects }
  }

  /// This session's frame at `timeSeconds`, resolved as `kind`, with its impulses, its effects
  /// (none for a repeat) and its snapshot.
  private func acceptableFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize], kind: WalkKind
  ) throws -> AcceptedFrame {
    let frame = try resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
      kind: kind)
    if kind == .frame { advanceImpulses(values: state.walk.tables.floats, timeSeconds: timeSeconds) }
    let effects = kind.producesEffects ? try frame.runActionEffects + frameEffects() : nil
    let snapshot = try builtSnapshot(timeSeconds: timeSeconds, wallClock: wallClock)
    // Synthesised last, once nothing can refuse the frame: once per accepted frame.
    return AcceptedFrame(
      startWalk: frame.start, end: state, particleVariableIDs: particleVariableIDs,
      measuredComponents: measuredComponents, effects: effects.map(synthesized), snapshot: snapshot,
      isStill: canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock))
  }

  /// The effects of the document's frame actions whose impulse allows them this frame. They are
  /// sounds and haptics, which write nothing, so the frame stays resolved.
  private func frameEffects() throws -> [FrameEffect] {
    guard !document.frameEffects.isEmpty else { return [] }

    return try run(document.frameEffects.filter { impulseAllows($0.impulseGate) }.map(\.action))
  }

  /// The public snapshot of the frame resolved at `timeSeconds`.
  private func builtSnapshot(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) throws -> NativeSwiftDocumentSnapshot {
    let values = state.walk.tables.floats
    let resolvedColors = state.walk.tables.colors
    // Resolved ahead of the snapshot's other fields: resolving advances the visibility transitions,
    // and whether one is still playing decides `needsContinuousFrames`.
    let root = try resolve(
      document.root, values: values, colors: resolvedColors, timeSeconds: timeSeconds)
    if !componentSizePaintIDs.isEmpty { componentPaintSnapshotVersion &+= 1 }
    return NativeSwiftDocumentSnapshot(
      width: document.width,
      height: document.height,
      density: document.density,
      densityBehavior: document.densityBehavior,
      root: root,
      images: document.imageSnapshots,
      clickAreas: document.clickAreas.map { area in
        NativeSwiftClickAreaSnapshot(
          id: area.id, contentDescription: state.walk.tables.texts[area.contentDescriptionID],
          left: NativeSwiftFloatExpression.resolve(area.left, values: values),
          top: NativeSwiftFloatExpression.resolve(area.top, values: values),
          right: NativeSwiftFloatExpression.resolve(area.right, values: values),
          bottom: NativeSwiftFloatExpression.resolve(area.bottom, values: values),
          metadata: state.walk.tables.texts[area.metadataID])
      },
      needsContinuousFrames: document.needsContinuousFrames || document.hasParticleLoop
        || state.particleCompareFired || state.visibilityTracker.hasActiveTransition
        || state.walk.scrollSettles.isSettling
        || state.floatAnimationRuntimes.contains {
          !state.walk.overriddenFloats.contains($0.key)
            && $0.value.isAnimating(at: Float(timeSeconds))
        },
      needsWallClockRefresh: document.needsWallClockRefresh || measuresFromNowForAMissingArgument,
      boundComponents: document.boundComponentIDs,
      sizeBoundComponents: document.sizeBoundComponentIDs,
      measuredScrolls: document.measuredScrollIDs,
      animationSpecs: document.animationSpecs,
      accessibilityRecords: document.accessibilityRecords.map {
        NativeSwiftAccessibilitySnapshot(
          contentDescriptionID: $0.contentDescriptionID, role: $0.role, textID: $0.textID,
          stateDescriptionID: $0.stateDescriptionID, mode: $0.mode,
          contentDescription: state.walk.tables.texts[$0.contentDescriptionID],
          text: state.walk.tables.texts[$0.textID],
          stateDescription: state.walk.tables.texts[$0.stateDescriptionID], isEnabled: $0.isEnabled,
          isClickable: $0.isClickable)
      },
      impulses: document.impulses.map {
        NativeSwiftImpulseSnapshot(
          duration: NativeSwiftFloatExpression.resolve($0.durationWord, values: values),
          startAt: NativeSwiftFloatExpression.resolve($0.startAtWord, values: values))
      },
      wakeAfter: wakeAfter(values: values, timeSeconds: timeSeconds),
      marqueeElapsedSeconds: marqueeElapsedSeconds(at: timeSeconds),
      conformanceAnimationSpecOrder: document.animationSpecOrder,
      conformancePathIDs: document.pathIDs, conformancePathTweenIDs: document.pathTweenIDs,
      conformanceShaderUniformNames: document.shaderUniformNames,
      conformanceConditionalTraces: document.conditionalTraces,
      hostStrings: state.walk.hostTextIDs.compactMap { state.walk.tables.texts[$0] },
      componentPaintVersion: componentPaintSnapshotVersion)
  }

  /// The canvases `paintCommands` repaints: those whose commands read a value a component's
  /// width or height reaches.
  @_spi(LayoutAnimation) public var componentSizePaintIDs: Set<Int> {
    document.componentPaintPlan.nodeIDs
  }

  /// Each `componentSizePaintIDs` canvas's paint at `shownComponents`' sizes, [:] if none moved,
  /// replaying the frame from its start (AndroidX eea249910d72 CoreDocument.java:2395-2490).
  @_spi(LayoutAnimation) public func paintCommands(
    shownComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> [Int: [NativeSwiftDrawCommandSnapshot]] {
    let plan = document.componentPaintPlan
    guard !shownComponents.isEmpty, !plan.nodes.isEmpty else { return [:] }
    stateLock.lock()
    defer { stateLock.unlock() }

    guard let accepted = acceptedFrame else { return [:] }
    let shownValues = shownComponentValues(shownComponents, of: accepted)
    guard shownValues.contains(where: \.moves) else { return [:] }

    return try withPaintPass(of: accepted, showing: shownValues) {
      var result: [Int: [NativeSwiftDrawCommandSnapshot]] = [:]
      result.reserveCapacity(plan.nodes.count)
      for node in plan.nodes {
        result[node.componentID] = try resolvedPaintCommands(
          of: node, values: state.walk.tables.floats, colors: state.walk.tables.colors,
          movingFrameDraws: true)
      }
      return result
    }
  }

  /// AndroidX `ImpulseOperation`: waiting before the window, initializing on the first frame inside
  /// it, processing on every later frame inside it, idle after it, which re-arms the first frame.
  /// Advanced once per new frame, as AndroidX does once per paint (ImpulseOperation.java:164-178
  /// @eea249910d72); a repeat of the accepted instant replays its phases.
  private func advanceImpulses(values: [Int: Float], timeSeconds: TimeInterval) {
    guard !document.impulses.isEmpty else { return }
    let time = Float(timeSeconds)
    for (index, impulse) in document.impulses.enumerated() {
      let startAt = NativeSwiftFloatExpression.resolve(impulse.startAtWord, values: values)
      let duration = NativeSwiftFloatExpression.resolve(impulse.durationWord, values: values)
      if time < startAt {
        state.impulsePhases[index] = .waiting
      } else if time <= startAt + duration {
        state.impulsePhases[index] =
          state.impulseInitialPass[index, default: true] ? .initialize : .process
        state.impulseInitialPass[index] = false
      } else {
        state.impulsePhases[index] = .idle
        state.impulseInitialPass[index] = true
      }
    }
  }

  /// Whether a command drawn inside an impulse belongs to the impulse's phase at this frame.
  func impulseAllows(_ gate: ParsedImpulseGate?) -> Bool {
    guard let gate else { return true }
    let phase = state.impulsePhases[gate.impulse] ?? .idle
    if gate.segment == document.impulses[gate.impulse].processSegment { return phase == .process }
    return phase == .initialize
  }

  private func wakeAfter(values: [Int: Float], timeSeconds: TimeInterval) -> TimeInterval? {
    var requests = document.wakeWords.compactMap { word -> TimeInterval? in
      let seconds = NativeSwiftFloatExpression.resolve(word, values: values)
      return seconds.isFinite && seconds >= 0 ? TimeInterval(seconds) : nil
    }
    for (index, impulse) in document.impulses.enumerated() {
      switch state.impulsePhases[index] ?? .idle {
      case .waiting:
        let startAt = NativeSwiftFloatExpression.resolve(impulse.startAtWord, values: values)
        requests.append(max(TimeInterval(startAt) - timeSeconds, 0))
      case .initialize, .process: requests.append(0)
      case .idle: break
      }
    }
    return requests.min()
  }

  /// Advances retained particle systems to this frame and returns one system's current state.
  /// Rendering a particle loop uses the same retained state; this accessor additionally makes the
  /// behaviour observable to the native conformance host without exposing decoder internals.
  @_spi(Conformance) public func particleSnapshot(id: Int, timeSeconds: TimeInterval = 0) throws
    -> NativeSwiftParticleSystemSnapshot?
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveUnlessResolved(at: timeSeconds)
    advanceParticles(timeSeconds: timeSeconds, byAFrame: false)
    return state.particleSystems[id]?.snapshot
  }

  /// Advances retained particle systems to this frame and returns every decoded system in stable
  /// wire order. Conformance documents can declare more than one system, so callers that observe
  /// particle state must not depend on dictionary iteration order.
  @_spi(Conformance) public func particleSnapshots(timeSeconds: TimeInterval = 0) throws
    -> [NativeSwiftParticleSystemSnapshot]
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveUnlessResolved(at: timeSeconds)
    advanceParticles(timeSeconds: timeSeconds, byAFrame: false)
    return document.particleDefinitions.compactMap { state.particleSystems[$0.id]?.snapshot }
  }
}

extension NativeSwiftDocumentSession {
  /// Every write to `texts`: records `textID` so `beginFrame` restores it; nil removes the text.
  func writeText(textID: Int, text: String?) {
    state.walk.tables.texts[textID] = text
    state.walk.textIDsWrittenSinceFrameStart.insert(textID)
  }

  /// Every write to `textOverrides`: `text` is re-applied on every resolution; nil drops the
  /// override and gives back the document's text.
  func overrideText(textID: Int, text: String?) {
    state.walk.textOverrides[textID] = text
    writeText(textID: textID, text: text ?? document.texts[textID])
  }

  /// `beginFrame`'s text reset: each id written since the last frame gets back its override, else
  /// the document's text. The first write copies the whole table while a detached copy, retained
  /// probe values or a snapshot's `NativeSwiftVisibilityFunction.texts` still shares it.
  func restoreTextsWrittenSinceFrameStart() {
    for writtenTextID in state.walk.textIDsWrittenSinceFrameStart {
      state.walk.tables.texts[writtenTextID] =
        state.walk.textOverrides[writtenTextID] ?? document.texts[writtenTextID]
    }
    state.walk.textIDsWrittenSinceFrameStart.removeAll(keepingCapacity: true)
  }
}

/// Memo key for `estimatedDimension`: one parsed node's width or height estimate.
struct NativeSwiftEstimateKey: Hashable {
  let node: ObjectIdentifier
  let type: Int
}

extension Comparable {
  /// The value limited to `range`.
  func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}

extension Int {
  /// The nearest index in `indices`; traps when empty, so callers check `isEmpty` first.
  func clamped(to indices: Range<Int>) -> Int {
    precondition(!indices.isEmpty, "no index to clamp to")
    return clamped(to: indices.lowerBound...(indices.upperBound - 1))
  }
}
