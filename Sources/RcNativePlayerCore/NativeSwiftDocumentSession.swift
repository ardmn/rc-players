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
  /// The state the next frame starts from: the accepted frame's end with every change made since.
  /// One-id writes and host settings count by the state they leave, any other change by `revision`.
  var liveState: FrameState
  /// The document's values as it opened, which a host write reads.
  let constants: DocumentConstants
  /// The frame the host shows; only a request sets it. A request at its instant with nothing
  /// changed is a paint pass of it, a frame that does not depend on time is reused at another
  /// instant, and any other request makes a new frame from `liveState`.
  var accepted: AcceptedFrame?
  /// The effects of the last accepted frame, until `takeFrameEffects`.
  var pendingFrameEffects: [NativeSwiftEvent] = []
  /// The extents the host's latest layout measured of each scroll it laid out, by component id,
  /// from a request's measurements or `publishScrollLayout`: frame inputs, like sizes
  /// (`FrameInputs.scrollExtents`).
  var measuredScrollExtents: [Int: NativeSwiftScrollMeasurement] = [:]
  /// How many snapshots this session built while it had `componentSizePaintIDs`.
  private var componentPaintSnapshotVersion: UInt64 = 0

  private init(document: ParsedDocument) {
    self.document = document
    namedVariableDeclarations = NativeSwiftNamedVariableDeclarations(
      variables: document.namedVariables)
    let (floats, integers) = Self.initialNumericViews(of: document)
    let claimed = Self.systemIDsClaimed(by: document)
    constants = DocumentConstants(
      claimedSystemIDs: claimed,
      floatConstantIDs: Set(
        document.numericConstants.compactMap {
          if case .float(let constantID, _) = $0 { constantID } else { nil }
        }),
      recordedFloats: floats, recordedIntegers: integers, texts: document.texts,
      colors: document.colors)
    liveState = FrameState(
      walk: WalkState(
        tables: ValueTables(
          floats: floats, integers: integers, colors: document.colors,
          texts: NativeSwiftTextTable(constants: document.texts),
          matrices: document.loadedMatrixValues),
        claimedSystemIDs: claimed),
      publishedComponentValues: Array(repeating: nil, count: document.componentValues.count),
      framePaints: Array(repeating: nil, count: document.paintDataStepCount),
      frameDraws: Array(repeating: nil, count: document.drawStepCount))
    // As `RcPlayerState`'s init: input before the first frame must see the clock and density.
    beginFrame(timeSeconds: 0, wallClock: nil)
    // A layout document's first frame is laid out from one wire-order pass, which its first walk is.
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
  private init(copying other: NativeSwiftDocumentSession) {
    document = other.document
    namedVariableDeclarations = other.namedVariableDeclarations
    constants = other.constants
    liveState = other.liveState
    accepted = other.accepted
    measuredScrollExtents = other.measuredScrollExtents
    componentPaintSnapshotVersion = other.componentPaintSnapshotVersion
  }

  /// `body` run with `state` as the live state: the state it leaves and its result. The live
  /// state is given back either way, so a caller commits by assigning the result and a throw
  /// commits nothing.
  func computing<Result>(
    from state: FrameState, _ body: () throws -> Result
  ) rethrows -> (state: FrameState, result: Result) {
    let live = liveState
    liveState = state
    defer { liveState = live }
    let result = try body()
    return (liveState, result)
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
    writeAsHost(.density(density, fontScale: fontScale))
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
    writeAsHost(.firstPaint(seconds))
  }

  /// Seconds since the first paint; the first snapshot latches it.
  private func marqueeElapsedSeconds(at timeSeconds: TimeInterval) -> TimeInterval {
    if liveState.firstPaintSeconds == nil { liveState.firstPaintSeconds = timeSeconds }
    return max(timeSeconds - (liveState.firstPaintSeconds ?? timeSeconds), 0)
  }

  /// Whether a component's change of visibility plays its custom visibility animation — the
  /// reference's `isAnimationEnabled`. On by default. A host turns it off when it stops advancing
  /// frames for Reduce Motion, so a change lands at once instead of stalling part-way; turning it
  /// off ends the animations playing.
  public func setVisibilityAnimationsEnabled(_ enabled: Bool) {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard liveState.visibilityTracker.animationsEnabled != enabled else { return }

    writeAsHost(.visibilityAnimations(enabled: enabled))
  }

  /// The theme the host is showing: `NativeSwiftTheme.dark`, `.light` or `.unspecified`.
  ///
  /// Unspecified resolves `ColorTheme` as light, matching the reference JVM lane. `THEME`-scoped
  /// operations are not filtered yet. Takes effect at the next resolution.
  public func setRequestedTheme(_ theme: Int) {
    stateLock.lock()
    defer { stateLock.unlock() }
    writeAsHost(.theme(theme))
  }

  /// - Parameter measuredComponents: what the host laid each bound component out at, once it knows.
  ///   A component named here resolves its width and height bindings from the measurement; one that
  ///   is absent falls back to this core's own estimate, which is what every caller got before this
  ///   parameter existed. Pass nothing on the first pass -- there is nothing to measure yet.
  /// - Parameter replacesScrollLayout: whether `measuredComponents` is the host's scroll layout:
  ///   the scrolls it measured, possibly none, replace the session's set and load. False for a
  ///   host that publishes its layout through `publishScrollLayout`; the set then stays.
  /// - Parameter wallClock: the host's absolute time, for a document that reads a calendar or
  ///   time-of-day variable. Omitted, those variables are left unset and the elapsed clock is the
  ///   only one a document can animate off.
  public func snapshot(
    timeSeconds: TimeInterval = 0, wallClock: NativeSwiftWallClock? = nil,
    measuredComponents: [Int: NativeSwiftMeasuredSize] = [:], replacesScrollLayout: Bool = false
  ) throws -> NativeSwiftDocumentSnapshot {
    stateLock.lock()
    defer { stateLock.unlock() }
    let (end, request) = try computing(from: liveState) {
      try resolvedRequest(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        replacesScrollLayout: replacesScrollLayout)
    }
    liveState = end
    switch request {
    case .reused(let snapshot): return snapshot
    case .painted(let painted):
      accept(painted)
      return painted.snapshot
    case .newFrame(let frame, let effects):
      publish(frame, effects: effects)
      return frame.snapshot
    }
  }

  /// What a request resolved to, for `snapshot` to commit.
  private enum ResolvedRequest {
    case reused(NativeSwiftDocumentSnapshot)
    /// A paint of the accepted frame at new measurements.
    case painted(AcceptedFrame)
    case newFrame(AcceptedFrame, effects: [NativeSwiftEvent])
  }

  /// A request's frame inputs loaded into the live state, then what it shows.
  private func resolvedRequest(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize], replacesScrollLayout: Bool
  ) throws -> ResolvedRequest {
    loadFrameInputs(
      timeSeconds: timeSeconds, measuredComponents: measuredComponents,
      replacesScrollLayout: replacesScrollLayout)
    let inputs = frameInputs(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents)
    if let accepted {
      if accepted.inputs == inputs { return .reused(accepted.snapshot) }
      // At the accepted frame's instant with nothing changed, a host refining its measurements: a
      // paint of the frame; after any change outside a frame, a frame even at that instant.
      if accepted.inputs.isAtTheInstant(of: inputs) {
        return .painted(try painted(accepted, at: measuredComponents))
      }
      if !accepted.dependsOnTime, accepted.inputs.startsFromTheSameState(as: inputs),
        Self.haveTheSameSizes(accepted.measuredComponents, measuredComponents),
        accepted.inputs.scrollExtents == inputs.scrollExtents,
        canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock)
      {
        return .reused(accepted.snapshot)
      }
    }
    let (frame, effects) = try acceptableFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents)
    return .newFrame(frame, effects: effects)
  }

  /// Writes the frame's inputs that come before its walk: the scroll extents of the host's layout,
  /// `measuredComponents` when it `replacesScrollLayout`, else the published set, and the settling
  /// scrolls at `timeSeconds`.
  private func loadFrameInputs(
    timeSeconds: TimeInterval, measuredComponents: [Int: NativeSwiftMeasuredSize],
    replacesScrollLayout: Bool
  ) {
    if replacesScrollLayout {
      measureScrollExtents { measuredComponents[$0]?.scroll }
    } else {
      loadMeasuredScrollExtents()
    }
    advanceScrollSettles(to: timeSeconds)
  }

  /// Replaces the measured set with a layout's finite `measurement` of each scroll and loads it;
  /// returns whether a value changed. A measurement, not a change: at the accepted instant it
  /// refines. As AndroidX, only the scrolls laid out load (ScrollModifierOperation.java:268-286).
  @discardableResult
  func measureScrollExtents(
    _ measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?
  ) -> Bool {
    measuredScrollExtents = document.scrollsWithExtents.reduce(into: [:]) { layout, scroll in
      if let measured = measurement(scroll.componentID), measured.hasFiniteNonNegativeLengths {
        layout[scroll.componentID] = measured
      }
    }
    return loadMeasuredScrollExtents()
  }

  /// Loads `measuredScrollExtents` into the live state; returns whether a value changed. A walk
  /// reads them, so a value probe resolves again instead of reading a resolution from before.
  @discardableResult
  private func loadMeasuredScrollExtents() -> Bool {
    let layoutWrites = scrollExtentWrites { measuredScrollExtents[$0] }
    guard !layoutWrites.isEmpty, apply(.layoutFloats(layoutWrites), to: &liveState) else {
      return false
    }

    liveState.resolvedAt = nil
    return true
  }

  /// Makes `frame` the frame paints read, and `effects` the host's: the one place a frame is
  /// accepted, once its snapshot succeeded.
  private func publish(_ frame: AcceptedFrame, effects: [NativeSwiftEvent]) {
    accept(frame)
    pendingFrameEffects = effects
  }

  /// Makes `frame` the accepted frame, which later host writes are compared with.
  private func accept(_ frame: AcceptedFrame) {
    accepted = frame
    liveState.idsTheHostWrote = []
  }

  /// This session's frame at `timeSeconds`, with its impulses and its snapshot, and the frame's run
  /// action and frame effects.
  private func acceptableFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> (frame: AcceptedFrame, effects: [NativeSwiftEvent]) {
    let frame = try resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
      kind: .frame)
    advanceImpulses(values: liveState.walk.tables.floats, timeSeconds: timeSeconds)
    let effects = try frame.runActionEffects + frameEffects()
    let accepted = try acceptedFrame(resolved: frame, measuredComponents: measuredComponents)
    // Synthesised last, once nothing can refuse the frame: once per accepted frame.
    return (accepted, synthesized(effects))
  }

  /// `accepted` painted at `measuredComponents` from its start: nothing steps or plays again, and
  /// the live state takes the new measurements, as AndroidX's measure loads them, which retargets
  /// the animations reading them (`WalkKind.refinement`).
  private func painted(
    _ accepted: AcceptedFrame, at measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> AcceptedFrame {
    let start = accepted.start
    let (paintedState, painted) = try computing(from: start) {
      loadMeasuredScrollExtents()
      let frame = try resolveFrame(
        timeSeconds: start.frameTimeSeconds, wallClock: start.frameWallClock,
        measuredComponents: measuredComponents, kind: .refinement)
      return try acceptedFrame(resolved: frame, measuredComponents: measuredComponents)
    }
    liveState = paintedState
    return painted
  }

  /// The frame the live state holds after `frame`'s walk, with its snapshot.
  private func acceptedFrame(
    resolved frame: ResolvedFrame, measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> AcceptedFrame {
    let (timeSeconds, wallClock) = (liveState.frameTimeSeconds, liveState.frameWallClock)
    let snapshot = try builtSnapshot(timeSeconds: timeSeconds)
    return AcceptedFrame(
      startWalk: frame.start, end: liveState, particleVariableIDs: particleVariableIDs,
      inputs: frameInputs(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        ofAFrameBeingAccepted: true),
      measuredComponents: measuredComponents, snapshot: snapshot,
      dependsOnTime: frame.walkMovedAValue
        || !canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock))
  }

  /// The effects of the document's frame actions whose impulse allows them this frame. They are
  /// sounds and haptics, which write nothing, so the frame stays resolved.
  private func frameEffects() throws -> [FrameEffect] {
    guard !document.frameEffects.isEmpty else { return [] }

    return try run(
      document.frameEffects.filter { impulseAllows($0.impulseGate) }.map(\.action),
      in: .wireOrder(.frame))
  }

  /// The public snapshot of the frame resolved at `timeSeconds`.
  private func builtSnapshot(timeSeconds: TimeInterval) throws -> NativeSwiftDocumentSnapshot {
    let values = liveState.walk.tables.floats
    let resolvedColors = liveState.walk.tables.colors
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
          id: area.id, contentDescription: liveState.walk.tables.texts[area.contentDescriptionID],
          left: NativeSwiftFloatExpression.resolve(area.left, values: values),
          top: NativeSwiftFloatExpression.resolve(area.top, values: values),
          right: NativeSwiftFloatExpression.resolve(area.right, values: values),
          bottom: NativeSwiftFloatExpression.resolve(area.bottom, values: values),
          metadata: liveState.walk.tables.texts[area.metadataID])
      },
      needsContinuousFrames: document.needsContinuousFrames || document.hasParticleLoop
        || liveState.particleCompareFired || liveState.visibilityTracker.hasActiveTransition
        || liveState.walk.scrollSettles.isSettling
        || liveState.floatAnimationRuntimes.contains {
          !liveState.walk.overriddenFloats.contains($0.key)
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
          contentDescription: liveState.walk.tables.texts[$0.contentDescriptionID],
          text: liveState.walk.tables.texts[$0.textID],
          stateDescription: liveState.walk.tables.texts[$0.stateDescriptionID],
          isEnabled: $0.isEnabled,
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
      hostStrings: liveState.walk.hostTextIDs.compactMap { liveState.walk.tables.texts[$0] },
      componentPaintVersion: componentPaintSnapshotVersion)
  }

  /// The canvases `paintCommands` repaints: those whose commands read a value a component's
  /// width or height reaches.
  @_spi(LayoutAnimation) public var componentSizePaintIDs: Set<Int> {
    document.componentPaintNodeIDs
  }

  /// Each `componentSizePaintIDs` canvas's paint at `shownComponents`' sizes, [:] if none moved,
  /// replaying the frame from its start (AndroidX eea249910d72 CoreDocument.java:2395-2490).
  @_spi(LayoutAnimation) public func paintCommands(
    shownComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> [Int: [NativeSwiftDrawCommandSnapshot]] {
    let nodes = document.componentPaintNodes
    guard !shownComponents.isEmpty, !nodes.isEmpty else { return [:] }

    stateLock.lock()
    defer { stateLock.unlock() }

    guard let accepted else { return [:] }

    let shownValues = shownComponentValues(shownComponents, of: accepted)
    guard shownValues.contains(where: \.moves) else { return [:] }

    return try withPaintPass(of: accepted, showing: shownValues) {
      var result: [Int: [NativeSwiftDrawCommandSnapshot]] = [:]
      result.reserveCapacity(nodes.count)
      for node in nodes {
        result[node.componentID] = try resolvedPaintCommands(
          of: node, values: liveState.walk.tables.floats, colors: liveState.walk.tables.colors,
          movingFrameDraws: true)
      }
      return result
    }
  }

  /// AndroidX `ImpulseOperation`: waiting before the window, initializing on the first frame inside
  /// it, processing on every later frame inside it, idle after it, which re-arms the first frame.
  /// Advanced once per new frame, as AndroidX does once per paint (ImpulseOperation.java:164-178
  /// @eea249910d72); a paint of the accepted frame reads its phases.
  private func advanceImpulses(values: [Int: Float], timeSeconds: TimeInterval) {
    guard !document.impulses.isEmpty else { return }

    let time = Float(timeSeconds)
    for (index, impulse) in document.impulses.enumerated() {
      let startAt = NativeSwiftFloatExpression.resolve(impulse.startAtWord, values: values)
      let duration = NativeSwiftFloatExpression.resolve(impulse.durationWord, values: values)
      if time < startAt {
        liveState.impulsePhases[index] = .waiting
      } else if time <= startAt + duration {
        liveState.impulsePhases[index] =
          liveState.impulseInitialPass[index, default: true] ? .initialize : .process
        liveState.impulseInitialPass[index] = false
      } else {
        liveState.impulsePhases[index] = .idle
        liveState.impulseInitialPass[index] = true
      }
    }
  }

  /// Whether a command drawn inside an impulse belongs to the impulse's phase at this frame.
  func impulseAllows(_ gate: ParsedImpulseGate?) -> Bool {
    guard let gate else { return true }
    let phase = liveState.impulsePhases[gate.impulse] ?? .idle
    if gate.segment == document.impulses[gate.impulse].processSegment { return phase == .process }
    return phase == .initialize
  }

  private func wakeAfter(values: [Int: Float], timeSeconds: TimeInterval) -> TimeInterval? {
    var requests = document.wakeWords.compactMap { word -> TimeInterval? in
      let seconds = NativeSwiftFloatExpression.resolve(word, values: values)
      return seconds.isFinite && seconds >= 0 ? TimeInterval(seconds) : nil
    }
    for (index, impulse) in document.impulses.enumerated() {
      switch liveState.impulsePhases[index] ?? .idle {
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
    try resolveAndAdvanceParticles(at: timeSeconds)
    return liveState.particleSystems[id]?.snapshot
  }

  /// Advances retained particle systems to this frame and returns every decoded system in stable
  /// wire order. Conformance documents can declare more than one system, so callers that observe
  /// particle state must not depend on dictionary iteration order.
  @_spi(Conformance) public func particleSnapshots(timeSeconds: TimeInterval = 0) throws
    -> [NativeSwiftParticleSystemSnapshot]
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveAndAdvanceParticles(at: timeSeconds)
    return document.particleDefinitions.compactMap { liveState.particleSystems[$0.id]?.snapshot }
  }
}

extension NativeSwiftDocumentSession {
  /// `beginFrame`'s text reset: each id written since the last frame gets back its override, else
  /// the document's text. A write copies only the written texts (`NativeSwiftTextTable`).
  func restoreTextsWrittenSinceFrameStart() {
    for writtenTextID in liveState.walk.textIDsWrittenSinceFrameStart {
      liveState.walk.tables.texts[writtenTextID] = liveState.walk.frameStartText(at: writtenTextID)
    }
    liveState.walk.textIDsWrittenSinceFrameStart.removeAll(keepingCapacity: true)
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
