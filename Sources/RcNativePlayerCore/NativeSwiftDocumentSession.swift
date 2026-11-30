import Foundation

/// Retained document state with synchronous, internally serialized access across tasks.
public final class NativeSwiftDocumentSession: @unchecked Sendable {
  private struct StaticSnapshotCache {
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    let snapshot: NativeSwiftDocumentSnapshot
  }

  // Preserve the synchronous API while serializing its mutable session and snapshot cache. A
  // recursive lock is required because click() forwards to gesture().
  private let stateLock = NSRecursiveLock()
  private let document: ParsedDocument
  /// What a host may write by name. Immutable, like `document`, so it needs no lock.
  public let namedVariableDeclarations: NativeSwiftNamedVariableDeclarations
  private var texts: [Int: String]
  private var floats: [Int: Float]
  private var floatOverrides: [Int: Float] = [:]
  /// The longs a host has set by name, over the document's `LongConstant`s.
  private var longOverrides: [Int: Int64] = [:]
  /// The float arrays a host has set by name, over the lists the document keeps at those ids.
  private var floatArrayOverrides: [Int: [Float]] = [:]
  private var hostDensity: Float = 1
  private var hostFontScale: Float = 1
  private var requestedTheme = NativeSwiftTheme.unspecified
  private var colors: [Int: UInt32]
  private var integers: [Int: Int]
  /// Both numeric views as the document recorded them when it opened (`seededNumericViews`): what
  /// `clearNamedValue` restores a float or integer variable to.
  private let recordedFloats: [Int: Float]
  private let recordedIntegers: [Int: Int]
  /// The ids the document itself fills as integers: its integer constants and the outputs of its
  /// integer expressions, id lookups and data-map lookups. With the ids a host or an action wrote
  /// (`writtenIntegerAndTextIDs`) they are every integer slot the float evaluator may need
  /// projected; the rest of `integers` is the integer view of a float, which already has its float.
  /// Kept apart so a frame does not walk every float constant's integer view.
  private let integerSlotIDs: Set<Int>
  /// Ids an integer reader (an integer expression, a state layout's index) names that no integer
  /// producer owns: floats it reads through their integer view, as AndroidX's `setFloat` publishes
  /// one for every float, a float expression's result and a clock included.
  private let integerReadsOfFloats: Set<Int>
  /// The integer and float expressions in wire order, for a document whose integers read floats:
  /// they run as one pass in this order, as the reference's does. Empty for any other document.
  private let wireOrderedExpressions: [WireOrderedExpression]
  /// Each `ImageAttribute` output's size. The reference writes it again on every pass, so every
  /// resolution puts it back over whatever a write left there.
  private let imageSizeByID: [Int: Float]
  /// The ids a float expression computes: their float view is the expression's, which an integer
  /// write that changes nothing leaves as it was.
  private let floatExpressionIDs: Set<Int>
  /// Set once a document operation is seen writing `EPOCH_SECOND`'s id itself.
  private var documentClaimsEpochSecond = false
  /// The colours a host has set by name, which a theme switch leaves alone.
  private var hostSetColors: Set<Int> = []
  /// The integer and text slots a write has reached since the session opened — the host's, or one
  /// of the document's own actions — as opposed to ones only the document's computations fill (a
  /// text operation's output, an integer expression). A float write is in `floatOverrides`.
  private var writtenIntegerAndTextIDs: Set<Int> = []
  private var floatAnimationRuntimes: [Int: NativeSwiftFloatAnimationRuntime] = [:]
  private var particleSystems: [Int: NativeSwiftParticleSystemRuntime] = [:]
  /// AndroidX's per-impulse "first frame in the window" bit, and each impulse's phase at the frame
  /// last advanced to.
  private var impulseInitialPass: [Int: Bool] = [:]
  private var impulsePhases: [Int: NativeSwiftImpulsePhase] = [:]
  private var lastImpulseFrameTime: TimeInterval?
  private var lastParticleFrameTime: TimeInterval?
  /// Whether a particle comparison's condition passed on the frame last advanced to: the reference
  /// asks for another frame then, and only then, where a loop always asks.
  private var particleCompareFired = false
  /// The frame instant `RUN_ACTION` bodies last ran at, so that resolving one frame twice (a
  /// snapshot and a probe) runs them once.
  private var lastRunActionFrameTime: TimeInterval?
  private var lastFrameEffectsTime: TimeInterval?
  private var pendingFrameEffects: [NativeSwiftEvent] = []
  /// The instant this session was first painted at, on the clock its frames are resolved against;
  /// what a marquee times itself from. Latched by the first snapshot unless a host pinned it.
  private var firstPaintSeconds: TimeInterval?
  // A host may request another frame for a document that has no clock-driven state. Preserve the
  // public value snapshot while sharing its copy-on-write storage instead of re-resolving the
  // complete parsed tree each time. Measurements remain part of the cache key because they are the
  // deliberate second pass of the layout contract.
  private var staticSnapshotCache: StaticSnapshotCache?
  /// The custom visibility animations playing, by component.
  private var visibilityTracker = NativeSwiftVisibilityTracker()
  /// The scrolls settling after a release, by the position slot each one moves.
  private var scrollSettles: [Int: NativeSwiftScrollSettle] = [:]

  private init(document: ParsedDocument) {
    self.document = document
    namedVariableDeclarations = NativeSwiftNamedVariableDeclarations(
      variables: document.namedVariables)
    texts = document.texts
    colors = document.colors
    (floats, integers) = Self.seededNumericViews(of: document)
    (recordedFloats, recordedIntegers) = (floats, integers)
    var imageSizeByID: [Int: Float] = [:]
    for case .imageSize(let id, let value) in document.numericConstants {
      imageSizeByID[id] = value
    }
    self.imageSizeByID = imageSizeByID
    floatExpressionIDs = Set(document.expressions.map(\.id))
    var slotIDs = Set(document.integers.keys)
    slotIDs.formUnion(document.integerExpressionOrder)
    slotIDs.formUnion(document.idLookups.map(\.outputID))
    slotIDs.formUnion(document.dataMapLookups.map(\.outputID))
    slotIDs.insert(NativeSwiftSystemVariables.epochSecond)
    integerSlotIDs = slotIDs
    var integerReads: Set<Int> = []
    for expression in document.integerExpressions.values {
      let maskBits = UInt32(bitPattern: Int32(truncatingIfNeeded: expression.mask))
      for (index, token) in expression.tokens.enumerated()
      where maskBits & (UInt32(1) << UInt32(index & 31)) != 0
        && token < NativeSwiftIntegerOperator.offset
      {
        integerReads.insert(token)
      }
    }
    func collectStateIndexes(_ node: ParsedNode) {
      if let id = node.stateIndexID { integerReads.insert(id) }
      node.children.forEach(collectStateIndexes)
    }
    collectStateIndexes(document.root)
    integerReadsOfFloats = integerReads.subtracting(slotIDs)
    var steps: [(offset: Int, step: WireOrderedExpression)] = []
    if !integerReadsOfFloats.isEmpty {
      for id in document.integerExpressionOrder {
        if let expression = document.integerExpressions[id] {
          steps.append((expression.offset, .integer(id)))
        }
      }
      for (index, expression) in document.expressions.enumerated() {
        steps.append((expression.offset, .float(index)))
      }
    }
    wireOrderedExpressions = steps.sorted { $0.offset < $1.offset }.map(\.step)
  }

  /// The document's own floats and integers, each float also its integer view.
  ///
  /// Literal constants are applied in wire order, as `RcSeedValues.load` applies them: a float
  /// publishes both views, and a later integer at the same id replaces both unless the id already
  /// holds that integer. Image sizes are applied after them, as the reference's
  /// `applyImageAttribute` runs again on every pass after the constants were loaded once. Every
  /// float the decoder settles is one of these.
  private static func seededNumericViews(of document: ParsedDocument) -> ([Int: Float], [Int: Int])
  {
    var floats = document.floats
    var integers = document.integers
    var constantFloatByID: [Int: Float] = [:]
    var constantIntegerByID: [Int: Int] = [:]
    var imageSizes: [(id: Int, value: Float)] = []
    for constant in document.numericConstants {
      switch constant {
      case .float(let id, let value):
        constantFloatByID[id] = value
        constantIntegerByID[id] = nativeSwiftIntegerView(value)
      case .integer(let id, let value):
        guard constantIntegerByID[id] != value else { continue }
        constantIntegerByID[id] = value
        // An id only ever declared an integer keeps no float of its own: its float view is the
        // projection of the integer, which follows later integer writes.
        if constantFloatByID[id] != nil { constantFloatByID[id] = Float(value) }
      case .imageSize(let id, let value):
        imageSizes.append((id, value))
      }
    }
    for (id, value) in imageSizes {
      constantFloatByID[id] = value
      constantIntegerByID[id] = nativeSwiftIntegerView(value)
    }
    // An id a float expression computes takes its float from the expression; the constant's
    // integer view would be stale the moment it runs, so none is seeded.
    let floatExpressionIDs = Set(document.expressions.map(\.id))
    for (id, value) in constantFloatByID {
      floats[id] = value
      if !floatExpressionIDs.contains(id) { integers[id] = constantIntegerByID[id] }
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
  /// The returned session shares the immutable parsed AST and owns its own mutable variables,
  /// animation runtimes, and snapshot cache.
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

  private init(copying other: NativeSwiftDocumentSession) {
    document = other.document
    namedVariableDeclarations = other.namedVariableDeclarations
    texts = other.texts
    floats = other.floats
    floatOverrides = other.floatOverrides
    longOverrides = other.longOverrides
    floatArrayOverrides = other.floatArrayOverrides
    colors = other.colors
    integers = other.integers
    recordedFloats = other.recordedFloats
    recordedIntegers = other.recordedIntegers
    integerSlotIDs = other.integerSlotIDs
    integerReadsOfFloats = other.integerReadsOfFloats
    wireOrderedExpressions = other.wireOrderedExpressions
    imageSizeByID = other.imageSizeByID
    floatExpressionIDs = other.floatExpressionIDs
    documentClaimsEpochSecond = other.documentClaimsEpochSecond
    hostSetColors = other.hostSetColors
    writtenIntegerAndTextIDs = other.writtenIntegerAndTextIDs
    hostDensity = other.hostDensity
    hostFontScale = other.hostFontScale
    floatAnimationRuntimes = other.floatAnimationRuntimes.mapValues { $0.detachedCopy() }
    particleSystems = other.particleSystems.mapValues { $0.detachedCopy() }
    impulseInitialPass = other.impulseInitialPass
    requestedTheme = other.requestedTheme
    impulsePhases = other.impulsePhases
    lastImpulseFrameTime = other.lastImpulseFrameTime
    lastParticleFrameTime = other.lastParticleFrameTime
    particleCompareFired = other.particleCompareFired
    lastRunActionFrameTime = other.lastRunActionFrameTime
    lastFrameEffectsTime = other.lastFrameEffectsTime
    firstPaintSeconds = other.firstPaintSeconds
    staticSnapshotCache = other.staticSnapshotCache
    visibilityTracker = other.visibilityTracker
    scrollSettles = other.scrollSettles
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
    if density.isFinite, density > 0 { hostDensity = density }
    if fontScale.isFinite, fontScale > 0 { hostFontScale = fontScale }
    staticSnapshotCache = nil
  }

  /// The theme the host is showing: `NativeSwiftTheme.dark`, `.light` or `.unspecified`.
  ///
  /// A `ColorTheme` resolves to its dark fallback under a dark theme and to its light one
  /// otherwise. Unspecified stays light rather than following the TypeScript reference's dark,
  /// because light is what the reference JVM lane renders for a player with no theme (see the
  /// `ColorTheme` decode). Operations a `THEME` marker scopes are not filtered by it yet.
  /// Pins the instant the document was first painted, on the `timeSeconds` clock.
  ///
  /// A host that renders frames from a fresh session each time — the conformance batch — would
  /// otherwise latch every frame as the first, and a marquee would never move. The reference
  /// harness holds its clock one second before a frame sequence's base through the warm-up paints,
  /// so that is the instant it names here.
  public func setFirstPaintTime(_ seconds: TimeInterval) {
    stateLock.lock()
    defer { stateLock.unlock() }
    firstPaintSeconds = seconds
    staticSnapshotCache = nil
  }

  /// Seconds since the first paint; the first snapshot latches it.
  private func marqueeElapsedSeconds(at timeSeconds: TimeInterval) -> TimeInterval {
    if firstPaintSeconds == nil { firstPaintSeconds = timeSeconds }
    return max(timeSeconds - (firstPaintSeconds ?? timeSeconds), 0)
  }

  /// Whether a component's change of visibility plays its custom visibility animation — the
  /// reference's `isAnimationEnabled`. On by default. A host turns it off when it stops advancing
  /// frames for Reduce Motion, so a change lands at once instead of stalling part-way; turning it
  /// off ends the animations playing.
  public func setVisibilityAnimationsEnabled(_ enabled: Bool) {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard visibilityTracker.animationsEnabled != enabled else { return }
    visibilityTracker.animationsEnabled = enabled
    staticSnapshotCache = nil
  }

  public func setRequestedTheme(_ theme: Int) {
    stateLock.lock()
    defer { stateLock.unlock() }
    requestedTheme = theme
    staticSnapshotCache = nil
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
    if loadLayoutFloats(scrollExtentWrites { measuredComponents[$0]?.scroll }) {
      staticSnapshotCache = nil
    }
    advanceScrollSettles(to: timeSeconds)
    if canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock),
      let cached = staticSnapshotCache, cached.measuredComponents == measuredComponents
    {
      return cached.snapshot
    }
    // Particle advancement needs current expression targets, but it must not advance a retained
    // float-animation runtime before the final frame resolver sees the measured/particle values.
    // Otherwise one snapshot evaluates the same runtime twice at the same instant with different
    // targets and corrupts its retained initial value. `RUN_ACTION` bodies change state the frame
    // has to observe in the same way, so with either present only the final pass resolves them.
    let settlesLater = !document.particleOperations.isEmpty || !document.runActions.isEmpty
    var values = try resolvedFloats(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
      resolveAnimatedValues: !settlesLater)
    if try runFrameActions(values: values, timeSeconds: timeSeconds) {
      values = try resolvedFloats(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        resolveAnimatedValues: false)
    }
    advanceParticles(values: values, timeSeconds: timeSeconds)
    // Particle advancement publishes the current particle registers into the session. Resolve one
    // more time before turning commands, colours and text into a snapshot so this frame observes
    // the state it just advanced rather than the previous frame's registers.
    if settlesLater {
      values = try resolvedFloats(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        resolveAnimatedValues: true)
    }
    advanceImpulses(values: values, timeSeconds: timeSeconds)
    resolveTextOperations(values: values)
    // Data-map lookup is an operation, not a decode-time constant. Its key can be created by a
    // preceding TextFromFloat/TextLookup/TextMerge, so resolve it only after those text producers
    // have run for this frame.
    for lookup in document.dataMapLookups {
      guard let key = texts[lookup.keyTextID], let entry = document.dataMaps[lookup.mapID]?[key]
      else { continue }
      switch entry.type {
      case NativeSwiftDataMapType.string:
        if let value = texts[entry.valueID] { texts[lookup.outputID] = value }
      case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
        storeInteger(lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
      case NativeSwiftDataMapType.float:
        values[lookup.outputID] = values[entry.valueID] ?? floats[entry.valueID] ?? 0
      default:
        throw NativeSwiftCoreError.malformed(
          offset: lookup.offset, reason: "Unknown data-map type")
      }
    }
    let resolvedColors = resolveColors(values: values)
    if lastFrameEffectsTime != timeSeconds, !document.frameEffects.isEmpty {
      lastFrameEffectsTime = timeSeconds
      if document.runActions.isEmpty { pendingFrameEffects.removeAll() }
      var effectValues = values
      pendingFrameEffects += try execute(
        document.frameEffects.filter { impulseAllows($0.impulseGate) }.map(\.action),
        values: &effectValues)
    }
    // Resolved ahead of the snapshot's other fields: resolving advances the visibility transitions,
    // and whether one is still playing decides `needsContinuousFrames`.
    let root = try resolve(
      document.root, values: values, colors: resolvedColors, timeSeconds: timeSeconds)
    let snapshot = NativeSwiftDocumentSnapshot(
      width: document.width,
      height: document.height,
      density: document.density,
      densityBehavior: document.densityBehavior,
      root: root,
      images: document.imageSnapshots,
      clickAreas: document.clickAreas.map { area in
        NativeSwiftClickAreaSnapshot(
          id: area.id, contentDescription: texts[area.contentDescriptionID],
          left: NativeSwiftFloatExpression.resolve(area.left, values: values),
          top: NativeSwiftFloatExpression.resolve(area.top, values: values),
          right: NativeSwiftFloatExpression.resolve(area.right, values: values),
          bottom: NativeSwiftFloatExpression.resolve(area.bottom, values: values),
          metadata: texts[area.metadataID])
      },
      needsContinuousFrames: document.needsContinuousFrames || document.hasParticleLoop
        || particleCompareFired || visibilityTracker.hasActiveTransition || !scrollSettles.isEmpty
        || floatAnimationRuntimes.contains {
          floatOverrides[$0.key] == nil && $0.value.isAnimating(at: Float(timeSeconds))
        },
      needsWallClockRefresh: document.needsWallClockRefresh || measuresFromNowForAMissingArgument,
      boundComponents: document.boundComponentIDs,
      animationSpecs: document.animationSpecs,
      accessibilityRecords: document.accessibilityRecords.map {
        NativeSwiftAccessibilitySnapshot(
          contentDescriptionID: $0.contentDescriptionID, role: $0.role, textID: $0.textID,
          stateDescriptionID: $0.stateDescriptionID, mode: $0.mode,
          contentDescription: texts[$0.contentDescriptionID], text: texts[$0.textID],
          stateDescription: texts[$0.stateDescriptionID], isEnabled: $0.isEnabled,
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
      conformanceConditionalTraces: document.conditionalTraces)
    if canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock) {
      staticSnapshotCache = StaticSnapshotCache(
        measuredComponents: measuredComponents, snapshot: snapshot)
    }
    return snapshot
  }

  /// AndroidX `ImpulseOperation`: waiting before the window, initializing on the first frame inside
  /// it, processing on every later frame inside it, idle after it, which re-arms the first frame.
  /// Advanced once per frame time, so resolving a frame twice does not consume the first frame.
  private func advanceImpulses(values: [Int: Float], timeSeconds: TimeInterval) {
    guard !document.impulses.isEmpty, lastImpulseFrameTime != timeSeconds else { return }
    lastImpulseFrameTime = timeSeconds
    let time = Float(timeSeconds)
    for (index, impulse) in document.impulses.enumerated() {
      let startAt = NativeSwiftFloatExpression.resolve(impulse.startAtWord, values: values)
      let duration = NativeSwiftFloatExpression.resolve(impulse.durationWord, values: values)
      if time < startAt {
        impulsePhases[index] = .waiting
      } else if time <= startAt + duration {
        impulsePhases[index] = impulseInitialPass[index, default: true] ? .initialize : .process
        impulseInitialPass[index] = false
      } else {
        impulsePhases[index] = .idle
        impulseInitialPass[index] = true
      }
    }
  }

  /// Whether a command drawn inside an impulse belongs to the impulse's phase at this frame.
  private func impulseAllows(_ gate: ParsedImpulseGate?) -> Bool {
    guard let gate else { return true }
    let phase = impulsePhases[gate.impulse] ?? .idle
    if gate.segment == document.impulses[gate.impulse].processSegment { return phase == .process }
    return phase == .initialize
  }

  private func wakeAfter(values: [Int: Float], timeSeconds: TimeInterval) -> TimeInterval? {
    var requests = document.wakeWords.compactMap { word -> TimeInterval? in
      let seconds = NativeSwiftFloatExpression.resolve(word, values: values)
      return seconds.isFinite && seconds >= 0 ? TimeInterval(seconds) : nil
    }
    for (index, impulse) in document.impulses.enumerated() {
      switch impulsePhases[index] ?? .idle {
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
    let values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: nil, measuredComponents: [:])
    advanceParticles(values: values, timeSeconds: timeSeconds)
    return particleSystems[id]?.snapshot
  }

  /// Advances retained particle systems to this frame and returns every decoded system in stable
  /// wire order. Conformance documents can declare more than one system, so callers that observe
  /// particle state must not depend on dictionary iteration order.
  @_spi(Conformance) public func particleSnapshots(timeSeconds: TimeInterval = 0) throws
    -> [NativeSwiftParticleSystemSnapshot]
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    let values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: nil, measuredComponents: [:])
    advanceParticles(values: values, timeSeconds: timeSeconds)
    return document.particleDefinitions.compactMap { particleSystems[$0.id]?.snapshot }
  }

  public func click(componentID: Int, timeSeconds: TimeInterval) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return try gesture(.tap, componentID: componentID, sample: nil, timeSeconds: timeSeconds)
  }

  /// Effects emitted while resolving the latest frame. Draining prevents layout refinements from
  /// replaying a sound or haptic that belongs to the frame already presented.
  public func takeFrameEffects() -> [NativeSwiftEvent] {
    stateLock.lock()
    defer { stateLock.unlock() }
    let events = pendingFrameEffects
    pendingFrameEffects.removeAll()
    return events
  }

  /// Dispatches every legacy document-space click area containing the point, in wire order.
  public func clickAreas(x: Float, y: Float, timeSeconds: TimeInterval) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard x.isFinite, y.isFinite, !document.clickAreas.isEmpty else { return nil }
    try resolveIntegerExpressions()
    let values = try resolvedFloats(timeSeconds: timeSeconds)
    resolveTextOperations(values: values)
    var events: [NativeSwiftEvent] = []
    for area in document.clickAreas {
      let left = NativeSwiftFloatExpression.resolve(area.left, values: values)
      let top = NativeSwiftFloatExpression.resolve(area.top, values: values)
      let right = NativeSwiftFloatExpression.resolve(area.right, values: values)
      let bottom = NativeSwiftFloatExpression.resolve(area.bottom, values: values)
      if x >= left && x < right && y >= top && y < bottom {
        events.append(.actionWithMetadata(id: area.id, metadata: texts[area.metadataID] ?? ""))
      }
    }
    return events.isEmpty ? nil : events
  }

  public func gesture(
    _ kind: NativeSwiftGestureKind, componentID: Int,
    sample: NativeSwiftPointerSample? = nil, timeSeconds: TimeInterval
  ) throws -> [NativeSwiftEvent]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let node = document.nodes[componentID], node.isClickable,
      node.accessibility?.isEnabled != false, let actions = node.actions[kind]
    else { return nil }
    try resolveIntegerExpressions()
    var values = try resolvedFloats(timeSeconds: timeSeconds)
    return try execute(actions, values: &values)
  }

  /// Delivers a host event to the document's `EVENT_ACTION` handlers.
  ///
  /// AndroidX leaves routing to the host: a handler is registered with whatever router the host
  /// installed for its event type, and the core ships none. This is the plain router: every handler
  /// for `type`, in document order. A handler takes the event when its filter equals `metadata`: it
  /// writes `data` into its data ids, slot by slot (a zero id skips a slot), then, unless its
  /// condition evaluates to zero, runs its actions and reports its flags.
  public func dispatchEvent(
    type: Int, metadata: Int, data: [Float] = [], timeSeconds: TimeInterval
  ) throws -> NativeSwiftEventDispatch {
    stateLock.lock()
    defer { stateLock.unlock() }
    var handledFlags: [Int] = []
    var events: [NativeSwiftEvent] = []
    for handler in document.eventHandlers where handler.type == type && handler.filter == metadata {
      try resolveIntegerExpressions()
      // The reference's `overrideFloat`, which publishes both numeric views as `storeFloat` does.
      for (id, value) in zip(handler.dataIDs, data) where id != 0 && value.isFinite {
        staticSnapshotCache = nil
        storeFloat(id, value)
      }
      var values = try resolvedFloats(timeSeconds: timeSeconds)
      if let condition = handler.condition {
        let result = try NativeSwiftFloatExpression.evaluate(
          condition, values: values, opcode: NativeSwiftWireOpcode.eventAction,
          offset: handler.offset)
        guard result != 0 else { continue }
      }
      events += try execute(handler.actions, values: &values)
      handledFlags.append(handler.flags)
    }
    return NativeSwiftEventDispatch(handledFlags: handledFlags, events: events)
  }

  /// Runs every `RUN_ACTION` body that follows a component, once per frame instant, as the
  /// reference does each time it paints the document. Returns whether any action ran, in which
  /// case the values the frame resolved before are stale.
  private func runFrameActions(values: [Int: Float], timeSeconds: TimeInterval) throws -> Bool {
    guard !document.runActions.isEmpty, lastRunActionFrameTime != timeSeconds else {
      return false
    }
    lastRunActionFrameTime = timeSeconds
    var values = values
    var ran = false
    pendingFrameEffects.removeAll()
    for runAction in document.runActions where runAction.followsComponent {
      guard !runAction.actions.isEmpty else { continue }
      // A RUN_ACTION holds no host action (the decoder drops them), so nothing reaches the host.
      pendingFrameEffects += try execute(runAction.actions, values: &values)
      ran = true
    }
    return ran
  }

  /// Runs a gesture's, handler's or frame's actions in order against live state, as the reference's
  /// `executeActionsUnchecked` does: each write is visible to the actions after it. `values` is the
  /// frame's resolved floats, kept current with each write.
  private func execute(_ actions: [ParsedAction], values: inout [Int: Float]) throws
    -> [NativeSwiftEvent]
  {
    func storeActionInteger(_ id: Int, _ value: Int) {
      writtenIntegerAndTextIDs.insert(id)
      guard storeInteger(id, value) else {
        // Unchanged, so Kotlin leaves `floats[id]`: a float expression's value stays; any other
        // id's float view is its integer, which an earlier action may have moved this frame.
        if !floatExpressionIDs.contains(id) {
          values[id] = floatOverrides[id] ?? floats[id] ?? Float(value)
        }
        return
      }
      // A document float at the id took the integer; an override records it as this action's
      // write, so a float variable carries it into a reopen as a host's float write would.
      if let float = floats[id] { floatOverrides[id] = float }
      values[id] = Float(value)
    }
    func storeActionFloat(_ id: Int, _ value: Float) {
      storeFloat(id, value)
      values[id] = value
      writtenIntegerAndTextIDs.insert(id)
    }
    // A sequence can mutate state before a later expression fails. Invalidate before executing the
    // first action so an error cannot leave a stale static snapshot cached over that mutation.
    staticSnapshotCache = nil
    var events: [NativeSwiftEvent] = []
    for action in actions {
      switch action {
      case .integerExpression(let targetID, let expressionID):
        if let expression = document.integerExpressions[expressionID] {
          storeActionInteger(
            targetID,
            try NativeSwiftIntegerExpression.evaluate(
              mask: expression.mask, tokens: expression.tokens, values: integers,
              offset: expression.offset))
        } else if let value = integers[expressionID] {
          storeActionInteger(targetID, value)
        }
      case .floatExpression(let targetID, let expressionID):
        guard let expression = document.expressions.first(where: { $0.id == expressionID })
        else { continue }
        storeActionFloat(
          targetID,
          try NativeSwiftFloatExpression.evaluate(
            expression.words, values: values, opcode: expression.opcode,
            offset: expression.offset))
      case .integerValue(let targetID, let value):
        storeActionInteger(targetID, value)
      case .floatValue(let targetID, let value):
        let resolved = NativeSwiftFloatExpression.resolve(value, values: values)
        if resolved.isFinite { storeActionFloat(targetID, resolved) }
      case .textValue(let targetID, let textID):
        if let text = texts[textID] {
          texts[targetID] = text
          writtenIntegerAndTextIDs.insert(targetID)
        }
      case .hostAction(let id):
        events.append(.action(id: id))
      case .hostMetadataAction(let id, let textID):
        events.append(.actionWithMetadata(id: id, metadata: texts[textID] ?? ""))
      case .haptic(let type):
        if type >= 0 { events.append(.haptic(type: type)) }
      case .playSound(let id):
        if let sound = document.sounds[id] {
          switch sound {
          case .data(let data): events.append(.playSound(id: id, data: data))
          case .expression(let parameters):
            if let data = NativeSwiftToneSynthesizer.synthesize(parameters: parameters, values: values)
            {
              events.append(.playSound(id: id, data: data))
            }
          }
        }
      case .named(let action):
        guard let name = texts[action.nameTextID] else { continue }
        let value: NativeSwiftActionValue
        switch action.valueType {
        case NativeSwiftHostActionValueType.none: value = .none
        case NativeSwiftHostActionValueType.float: value = .float(values[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.integer: value = .integer(integers[action.valueID] ?? 0)
        case NativeSwiftHostActionValueType.string: value = .text(texts[action.valueID] ?? "")
        default: continue
        }
        events.append(.namedAction(name: name, value: value))
      }
      try resolveIntegerExpressions()
    }
    return events
  }

  /// Every value the document holds at `timeSeconds`, resolved the way `snapshot` resolves them.
  ///
  /// Called after `snapshot` so the text-from-float conversions and merges it performs are visible
  /// here too; the two reads then describe one instant rather than two.
  @_spi(Conformance) public func probeValues(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock? = nil
  ) throws -> NativeSwiftProbeValues {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveIntegerExpressions()
    var values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: wallClock)
    if try runFrameActions(values: values, timeSeconds: timeSeconds) {
      values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: wallClock)
    }
    advanceParticles(values: values, timeSeconds: timeSeconds)
    if !document.particleOperations.isEmpty {
      values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: wallClock)
    }
    resolveTextOperations(values: values)
    for lookup in document.dataMapLookups {
      guard let key = texts[lookup.keyTextID], let entry = document.dataMaps[lookup.mapID]?[key]
      else { continue }
      switch entry.type {
      case NativeSwiftDataMapType.string:
        if let value = texts[entry.valueID] { texts[lookup.outputID] = value }
      case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
        storeInteger(lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
      case NativeSwiftDataMapType.float:
        values[lookup.outputID] = values[entry.valueID] ?? floats[entry.valueID] ?? 0
      default:
        throw NativeSwiftCoreError.malformed(
          offset: lookup.offset, reason: "Unknown data-map type")
      }
    }
    // Text operations and lookups update retained state, so a previously cached static frame is
    // no longer a valid result for a later snapshot.
    staticSnapshotCache = nil
    // Integer expressions are part of the state, not only of an action's result: the reference
    // evaluates them as it resolves, so a probe reads what an expression computed rather than the
    // empty slot it started in. Order matters, and the document's own declaration order is what it
    // declares.
    return NativeSwiftProbeValues(
      floats: values, integers: integers, texts: texts,
      colors: resolveColors(values: values))
  }

  /// Resolves a static or dynamic float list for conformance state probes.
  @_spi(Conformance) public func probeFloatList(
    id: Int, dynamic: Bool, timeSeconds: TimeInterval
  ) throws -> [Float]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    let values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: nil, measuredComponents: [:])
    return floatList(id: id, staticFirst: !dynamic, values: values)
  }

  /// A float list as `values` resolves it: a static `DataListFloat` (when `staticFirst`) with its
  /// updates applied, or else a `DynamicFloatList`, zero-filled to its length.
  private func floatList(id: Int, staticFirst: Bool, values: [Int: Float]) -> [Float]? {
    // A host's float array replaces whatever list the document keeps at the id, static or dynamic,
    // as the Kotlin player's `floatValues` reads its override first.
    if let override = floatArrayOverrides[id] { return override }
    if staticFirst {
      if var result = document.floatLists[id]?.map({
        NativeSwiftFloatExpression.resolve($0, values: values)
      }) {
        for update in document.floatListUpdates[id] ?? [] {
          let index = nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(update.index, values: values))
          if result.indices.contains(index) {
            result[index] = NativeSwiftFloatExpression.resolve(update.value, values: values)
          }
        }
        return result
      }
      // The corpus calls both backing forms "data" lists. Fall through to the dynamic allocation
      // form when no literal DataListFloat with this id exists.
    }
    guard let list = document.dynamicFloatLists[id] else { return nil }
    let length = nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(list.lengthWord, values: values))
    guard (0...NativeSwiftDocumentDecoder.maximumFloatListValues).contains(length) else {
      return nil
    }
    var result = Array(repeating: Float(0), count: length)
    for update in list.updates {
      let index = nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(update.index, values: values))
      if result.indices.contains(index) {
        result[index] = NativeSwiftFloatExpression.resolve(update.value, values: values)
      }
    }
    return result
  }

  /// Returns a matrix in the exact shape the wire declares (nine values for a 3x3 constant,
  /// sixteen for a 4x4 constant or expression).
  @_spi(Conformance)
  public func probeMatrix(id: Int, timeSeconds: TimeInterval) throws -> [Float]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    let values = try resolvedFloats(timeSeconds: timeSeconds, wallClock: nil, measuredComponents: [:])
    if let constant = document.matrixConstants[id] { return constant.values }
    return document.matrixExpressions[id].flatMap {
      NativeSwiftMatrixExpression.evaluate4x4($0, values: values)
    }
  }

  /// The slot a document's named variable occupies, or nil when it declared no such name.
  ///
  /// A probe that names a variable the document never declared is genuinely unobservable; one that
  /// addresses a numeric slot the document left empty is an observation, and the caller has to keep
  /// the two apart.
  @_spi(Conformance)
  public func namedVariableID(_ name: String) -> Int? { namedVariable(for: name)?.id }

  /// The value of each named variable a write has set since this session opened — the host's,
  /// or one of the document's own actions — by the name the document declares it under, sorted by
  /// name. A variable only the document's computations fill (a `TextFromFloat` output, an integer
  /// expression) is left out, as is one whose type no host can write; one written back to its
  /// initial value is reported.
  ///
  /// It is what a host carries into a new session over the same document, with
  /// ``restoreNamedValue(_:forDeclaredName:)``, so the new session starts from the newest value
  /// either side wrote rather than from the document's initial ones. An integer carries the float
  /// view a float write gave the same id, which the integer view holds only truncated.
  @_spi(RemoteComposeController)
  public func writtenNamedValues() -> [(name: String, value: NativeSwiftNamedValue)] {
    stateLock.lock()
    defer { stateLock.unlock() }
    var written: [(name: String, value: NativeSwiftNamedValue)] = []
    for (name, variable) in namedVariableDeclarations.variables.sorted(by: { $0.key < $1.key }) {
      let id = variable.id
      switch variable.type {
      case NativeSwiftNamedVariableType.int:
        if writtenIntegerAndTextIDs.contains(id) || floatOverrides[id] != nil,
          let value = integers[id]
        {
          written.append((name, .integer(value, float: floatOverrides[id])))
        }
      case NativeSwiftNamedVariableType.float:
        if let value = floatOverrides[id] { written.append((name, .float(value))) }
      case NativeSwiftNamedVariableType.string:
        if writtenIntegerAndTextIDs.contains(id), let value = texts[id] {
          written.append((name, .text(value)))
        }
      case NativeSwiftNamedVariableType.color:
        // Only a host writes a colour by name; the document's own are restored by its bytes.
        if hostSetColors.contains(id), let value = colors[id] {
          written.append((name, .color(value)))
        }
      case NativeSwiftNamedVariableType.long:
        if let value = longOverrides[id] { written.append((name, .long(value))) }
      case NativeSwiftNamedVariableType.floatArray:
        if let value = floatArrayOverrides[id] { written.append((name, .floatArray(value))) }
      default:
        break
      }
    }
    return written
  }

  /// Writes `value` into the named variable the document declares as exactly `name` — no
  /// `USER:` resolution, so a value read by ``writtenNamedValues()`` lands in the variable it came
  /// from even where the document declares both `foo` and `USER:foo`. The value must fit the
  /// variable as a host write must; returns whether it was written.
  @_spi(RemoteComposeController)
  @discardableResult
  public func restoreNamedValue(_ value: NativeSwiftNamedValue, forDeclaredName name: String)
    -> Bool
  {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariableDeclarations.variables[name] else { return false }
    return write(value, to: variable)
  }

  /// Writes a host's or a carried value into `variable`, once the declarations accept it.
  private func write(_ value: NativeSwiftNamedValue, to variable: ParsedNamedVariable) -> Bool {
    guard NativeSwiftNamedVariableDeclarations.accepts(value, by: variable) else { return false }
    let id = variable.id
    switch value {
    case .float(let value):
      storeFloat(id, value)
    case .text(let value):
      texts[id] = value
      writtenIntegerAndTextIDs.insert(id)
    case .color(let argb):
      colors[id] = argb
      hostSetColors.insert(id)
    case .integer(let value, let float):
      writtenIntegerAndTextIDs.insert(id)
      if let float {
        // A carried value restores both views exactly as the previous session left them.
        endScrollSettle(of: id)
        integers[id] = value
        floatOverrides[id] = float
      } else {
        storeInteger(id, value)
      }
    case .long(let value):
      longOverrides[id] = value
    case .floatArray(let values):
      floatArrayOverrides[id] = values
    }
    staticSnapshotCache = nil
    return true
  }

  /// The authoring API addresses user values without the wire format's `USER:` prefix. Keep the
  /// wire spelling available too, so hosts can use either form when a document names it explicitly.
  private func namedVariable(for name: String) -> ParsedNamedVariable? {
    namedVariableDeclarations.variable(for: name)
  }

  /// Writes one float slot by id, for a gesture that moves a document's own value — a scroll's
  /// offset is addressed by id rather than by name.
  @discardableResult
  public func setFloat(_ value: Float, forID id: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.isFinite else { return false }
    storeFloat(id, value)
    staticSnapshotCache = nil
    return true
  }

  public func setFloat(_ value: Float, for name: String) -> Bool {
    set(.float(value), for: name)
  }

  public func setString(_ value: String, for name: String) -> Bool {
    set(.text(value), for: name)
  }

  public func setColor(_ value: UInt32, for name: String) -> Bool {
    set(.color(value), for: name)
  }

  /// Updates a named RemoteInt. RemoteBoolean uses this same wire type, with `0` and `1` standing
  /// for false and true respectively.
  public func setInteger(_ value: Int, for name: String) -> Bool {
    set(.integer(value), for: name)
  }

  /// Updates a named long — an instant in epoch milliseconds, which a time attribute reads.
  public func setLong(_ value: Int64, for name: String) -> Bool {
    set(.long(value), for: name)
  }

  /// Replaces the list a named float array holds. The values must be finite, and no more than a
  /// document's float list may hold.
  public func setFloatArray(_ values: [Float], for name: String) -> Bool {
    set(.floatArray(values), for: name)
  }

  /// Restores the named variable `name` to the value the document recorded, discarding the
  /// host's override — the inverse of the `set*` methods, as the Kotlin player's
  /// `clearNamedValue` is. The recorded value is the document's own, never one a host seeded when
  /// the session opened. A named system variable goes back to the player's clock. A document
  /// action's earlier write to the variable is discarded with the override.
  ///
  /// Returns whether `name` is a variable a host can write; a name the document does not declare
  /// (or declares as an image) is ignored, and clearing twice changes nothing.
  @discardableResult
  public func clearNamedValue(_ name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name) else { return false }
    let id = variable.id
    switch variable.type {
    case NativeSwiftNamedVariableType.float, NativeSwiftNamedVariableType.int:
      // Both views, as the Kotlin clear writes the recorded value back through `setFloat` or
      // `setInteger`: a float write published the integer view (`storeFloat`), and an integer
      // write replaced the float view (`storeInteger`), so each goes back to the recorded one.
      endScrollSettle(of: id)
      floatOverrides[id] = nil
      floats[id] = recordedFloats[id]
      integers[id] = recordedIntegers[id]
      writtenIntegerAndTextIDs.remove(id)
    case NativeSwiftNamedVariableType.string:
      texts[id] = document.texts[id]
      writtenIntegerAndTextIDs.remove(id)
    case NativeSwiftNamedVariableType.color:
      // No longer the host's, so the document's dark palette applies to it again.
      colors[id] = document.colors[id]
      hostSetColors.remove(id)
    case NativeSwiftNamedVariableType.long:
      longOverrides[id] = nil
    case NativeSwiftNamedVariableType.floatArray:
      floatArrayOverrides[id] = nil
    default:
      return false
    }
    staticSnapshotCache = nil
    return true
  }

  /// A host write by the name a host addresses it with; see `namedVariable(for:)`.
  private func set(_ value: NativeSwiftNamedValue, for name: String) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let variable = namedVariable(for: name) else { return false }
    return write(value, to: variable)
  }

  public func returnCustomText(_ value: String, componentID: Int, propertyID: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.utf8.count <= NativeSwiftDocumentDecoder.maximumStringBytes,
      let node = document.nodes[componentID], node.kind == .custom,
      let property = node.custom?.properties.first(where: {
        $0.type == propertyID && $0.dataType == NativeSwiftCustomPropertyType.textReturn
      })
    else { return false }
    texts[property.valueBits] = value
    writtenIntegerAndTextIDs.insert(property.valueBits)
    staticSnapshotCache = nil
    return true
  }

  public func returnCustomFloat(_ value: Float, componentID: Int, propertyID: Int) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard value.isFinite, let node = document.nodes[componentID], node.kind == .custom,
      let property = node.custom?.properties.first(where: {
        $0.type == propertyID && $0.dataType == NativeSwiftCustomPropertyType.floatReturn
      }),
      let targetID = NativeSwiftFloatExpression.referenceID(
        UInt32(bitPattern: Int32(property.valueBits)))
    else { return false }
    storeFloat(targetID, value)
    staticSnapshotCache = nil
    return true
  }

  private func canReuseStaticSnapshot(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) -> Bool {
    (!document.needsWallClockRefresh || wallClock == nil)
      && (wallClock == nil || document.timeAttributes.isEmpty)
      && !document.needsContinuousFrames
      && !document.hasMarquee
      && document.impulses.isEmpty
      && document.particleOperations.isEmpty
      && document.runActions.isEmpty
      && document.frameEffects.isEmpty
      && !visibilityTracker.hasActiveTransition
      && scrollSettles.isEmpty
      && !floatAnimationRuntimes.contains {
        floatOverrides[$0.key] == nil && $0.value.isAnimating(at: Float(timeSeconds))
      }
  }

  private func resolve(
    _ node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, visibilityOverride: Int? = nil, stateBranchActive: Int? = nil
  ) throws -> NativeSwiftNodeSnapshot {
    let text: NativeSwiftTextSnapshot?
    if let source = node.text {
      // `size > 0` used to be a parse-time guard. It still holds, but a computed size has no value
      // to check until here, so the check moved with it rather than being dropped.
      let size = try resolvedFloat(
        source.sizeWord, NativeSwiftWireField.textSize, values: values, positive: true)
      let weight = resolveOptionalFloat(source.weightWord, values: values) ?? 400
      text = NativeSwiftTextSnapshot(
        value: texts[source.textID] ?? "",
        colorARGB: source.colorID.flatMap { resolvedColors[$0] } ?? source.colorARGB,
        size: size,
        style: source.style,
        weight: min(max(weight, 1), 1_000),
        familyID: source.familyID,
        familyName: texts[source.familyID],
        alignment: source.alignment,
        overflow: source.overflow,
        maximumLines: source.maximumLines,
        autosize: try source.autosize.map { range in
          // An unset bound is -1 on the wire (or absent). The Compose player's defaults: 400 for
          // the maximum, 4 for the minimum, and the minimum never above the maximum.
          var minimum: Float = -1
          if let word = range.minimumWord {
            minimum = try resolvedFloat(word, "autosize minimum", values: values)
          }
          var maximum: Float = -1
          if let word = range.maximumWord {
            maximum = try resolvedFloat(word, "autosize maximum", values: values)
          }
          let resolvedMaximum = maximum > 0 ? maximum : 400
          return NativeSwiftTextAutosize(
            minimumFontSize: min(minimum > 0 ? minimum : 4, resolvedMaximum),
            maximumFontSize: resolvedMaximum)
        },
        fontSettings: fontSettings(source, values: values),
        sizeIsDensityTyped: NativeSwiftTextSnapshot.isDensityTypedFontSize(
          source.sizeWord, densityBehavior: document.densityBehavior))
    } else {
      text = nil
    }

    let custom: NativeSwiftCustomSnapshot?
    if let source = node.custom {
      guard let config = texts[source.configID] else {
        throw NativeSwiftCoreError.malformed(
          offset: source.offset,
          reason: "Custom component \(node.componentID) has no config text")
      }
      let properties = source.properties.map { property in
        let floatValue =
          property.dataType == NativeSwiftCustomPropertyType.floatProperty
          ? NativeSwiftFloatExpression.resolve(
            UInt32(bitPattern: Int32(property.valueBits)), values: values)
          : 0
        let integerValue: Int
        let textValue: String?
        switch property.dataType {
        case NativeSwiftCustomPropertyType.stringProperty:
          integerValue = property.valueBits
          textValue = texts[property.valueBits]
        case NativeSwiftCustomPropertyType.colorIDProperty:
          integerValue = Int(Int32(bitPattern: resolvedColors[property.valueBits] ?? 0))
          textValue = nil
        default:
          integerValue = property.valueBits
          textValue = nil
        }
        return NativeSwiftCustomPropertySnapshot(
          id: property.type, dataType: property.dataType, floatValue: floatValue,
          integerValue: integerValue, textValue: textValue)
      }
      custom = NativeSwiftCustomSnapshot(config: config, properties: properties)
    } else {
      custom = nil
    }

    // A state layout's branches take their visibility from the layout, not a transition.
    var visibility =
      visibilityOverride ?? node.visibilityID.map { resolvedVisibility(of: $0) }
      ?? NativeSwiftVisibility.visible
    var visibilityTransition: NativeSwiftVisibilityTransitionSnapshot?
    if visibilityOverride == nil, node.visibilityID != nil,
      let (timeline, state) = visibilityTracker.observe(
        id: node.componentID, visibility: visibility, spec: node.animationSpec,
        specID: node.animationSpecID, timeSeconds: timeSeconds)
    {
      visibility = state.layoutVisibility
      let functionID =
        timeline.isEntering ? timeline.spec.enterFunctionID : timeline.spec.exitFunctionID
      visibilityTransition = NativeSwiftVisibilityTransitionSnapshot(
        from: timeline.from, to: timeline.to, phase: state.phase, progress: state.progress,
        functionID: functionID,
        function: document.functions[functionID].map {
          NativeSwiftVisibilityFunction(
            function: $0, values: values, integers: integers, colors: resolvedColors,
            texts: texts, matrices: document.matrixExpressions, progress: state.progress,
            componentID: node.componentID)
        })
    }

    let maximumWidth = try resolvedFloat(
      node.maximumWidthWord, NativeSwiftWireField.maximumWidth, values: values)
    let maximumHeight = try resolvedFloat(
      node.maximumHeightWord, NativeSwiftWireField.maximumHeight, values: values)
    let cornerRadii = try node.cornerRadiusWords.map {
      try resolvedFloat($0, NativeSwiftWireField.cornerRadius, values: values)
    }
    let cornerRadius = cornerRadii.max() ?? 0

    let resolvedWidth = try resolvedDimension(
      node.widthWord, type: stateLayoutDimension(node, isWidth: true), NativeSwiftWireField.width,
      values: values)
    let resolvedHeight = try resolvedDimension(
      node.heightWord, type: stateLayoutDimension(node, isWidth: false),
      NativeSwiftWireField.height,
      values: values)

    return NativeSwiftNodeSnapshot(
      kind: node.kind,
      componentKind: node.componentKind,
      isCanvasContent: node.isCanvasContent,
      componentID: node.componentID,
      children: try resolvedChildren(
        of: node, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
        stateBranchActive: stateBranchActive),
      commands: try node.commands.compactMap { command -> NativeSwiftDrawCommandSnapshot? in
        guard impulseAllows(command.impulseGate) else { return nil }
        return try command.resolve(
          values: values, integers: integers, colors: resolvedColors, texts: texts,
          matrices: document.matrixExpressions)
      },
      isClickable: node.isClickable,
      supportedGestures: node.actions.keys.sorted { $0.rawValue < $1.rawValue },
      accessibility: node.accessibility.map {
        NativeSwiftAccessibilitySnapshot(
          contentDescriptionID: $0.contentDescriptionID, role: $0.role, textID: $0.textID,
          stateDescriptionID: $0.stateDescriptionID, mode: $0.mode,
          contentDescription: texts[$0.contentDescriptionID], text: texts[$0.textID],
          stateDescription: texts[$0.stateDescriptionID], isEnabled: $0.isEnabled,
          isClickable: $0.isClickable)
      },
      // A state layout takes the active child's size whatever the document asks for, matching the
      // reference: a fill modifier on the container itself is dropped rather than honoured, which
      // is what makes the container's own background and border cover the branch and not the
      // parent.
      widthType: resolvedWidth.type,
      widthValue: resolvedWidth.value,
      heightType: resolvedHeight.type,
      heightValue: resolvedHeight.value,
      // A state layout takes the active child's size, so its own padding is dropped with its fill:
      // the reference reports an 80x80 container for an 80x80 child behind a 20pt padding modifier,
      // not 120x120, and the child sits at the container's origin. Keeping the padding made the
      // container's background and border cover 40 points more than the branch.
      padding: node.stateIndexID != nil
        ? NativeSwiftInsets()
        : NativeSwiftInsets(
          left: try resolvedFloat(
            node.paddingWords.left, NativeSwiftWireField.paddingLeft, values: values),
          top: try resolvedFloat(
            node.paddingWords.top, NativeSwiftWireField.paddingTop, values: values),
          right: try resolvedFloat(
            node.paddingWords.right, NativeSwiftWireField.paddingRight, values: values),
          bottom: try resolvedFloat(
            node.paddingWords.bottom, NativeSwiftWireField.paddingBottom, values: values)),
      minimumWidth: try resolvedFloat(
        node.minimumWidthWord, NativeSwiftWireField.minimumWidth, values: values),
      maximumWidth: maximumWidth > 1_000_000 ? -1 : maximumWidth,
      minimumHeight: try resolvedFloat(
        node.minimumHeightWord, NativeSwiftWireField.minimumHeight, values: values),
      maximumHeight: maximumHeight > 1_000_000 ? -1 : maximumHeight,
      cornerRadius: cornerRadius,
      clipsToBounds: node.clipsToBounds,
      graphicsLayer: node.graphicsLayer.isEmpty
        ? nil
        : NativeSwiftGraphicsLayerSnapshot(
          // AndroidX's `GraphicsLayerModifierOperation` ids (#423): 5/6 are the transform origin,
          // 7/8 the translation, 11 the alpha, and 13 the compositing strategy. An absent origin
          // is the declared 0, the top-left, as AndroidX's embedded player and
          // `RcGraphicsLayerValues` in `rc-player-runtime` read it.
          scaleX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.scaleX] ?? 1,
          scaleY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.scaleY] ?? 1,
          translationX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.translationX] ?? 0,
          translationY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.translationY] ?? 0,
          rotationZ: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.rotationZ] ?? 0,
          alpha: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.alpha] ?? 1,
          transformOriginX: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.transformOriginX]
            ?? 0,
          transformOriginY: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.transformOriginY]
            ?? 0,
          compositingStrategy: node.graphicsLayer[NativeSwiftGraphicsLayerAttribute.compositingStrategy]
            .map { value in
              value.isFinite ? nativeSwiftClampedInt(value) : NativeSwiftCompositingStrategy.auto
            } ?? NativeSwiftCompositingStrategy.auto),
      offsetX: node.offsetXWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      offsetY: node.offsetYWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      zIndex: node.zIndexWord.map { NativeSwiftFloatExpression.resolve($0, values: values) } ?? 0,
      visibility: visibility,
      backgroundARGB: node.backgroundColorID.flatMap { resolvedColors[$0] } ?? node.backgroundARGB,
      borderARGB: node.borderColorID.flatMap { resolvedColors[$0] } ?? node.borderARGB,
      borderWidth: try resolvedFloat(
        node.borderWidthWord, NativeSwiftWireField.borderWidth, values: values),
      horizontalPositioning: node.horizontalPositioning,
      verticalPositioning: node.verticalPositioning,
      animationID: node.animationID,
      animationSpecID: node.animationSpecID,
      animationSpec: node.animationSpec,
      spacing: try resolvedFloat(node.spacingWord, "spacing", values: values),
      stateIndex: node.stateIndexID.flatMap { indexID in
        // Clamped against the *branches*, not the wrapper: the normal shape wraps every
        // alternative in one content node, and clamping against that would always report 0.
        let branches = stateBranches(of: node)
        return branches.isEmpty
          ? nil : min(max(integers[indexID] ?? 0, 0), branches.count - 1)
      },
      flowMaximumItems: node.flowMaximumItems,
      flowMaximumLines: node.flowMaximumLines,
      isCollapsible: node.isCollapsible,
      collapsiblePriority: try node.collapsiblePriorityWord.map {
        try resolvedFloat($0, NativeSwiftWireField.collapsiblePriority, values: values)
      },
      collapsiblePriorityOrientation: node.collapsiblePriorityOrientation,
      scrollDirection: node.scrollDirection,
      scrollPositionID: node.scrollPositionWord.flatMap {
        NativeSwiftFloatExpression.referenceID($0)
      },
      scrollOffset: node.scrollPositionWord.map {
        NativeSwiftFloatExpression.resolve($0, values: values)
      } ?? 0,
      scrollMaximum: node.scrollMaximumWord.map {
        NativeSwiftFloatExpression.resolve($0, values: values)
      } ?? 0,
      scrollMaximumID: node.scrollMaximumID,
      scrollContentLengthID: node.scrollContentLengthID,
      scrollHasTouchExpression: node.scrollHasTouchExpression,
      // Refused as the Kotlin player's support check refuses it: every float finite and the
      // velocity positive. A zero velocity would hold the content still while the document kept
      // asking for frames.
      marquee: try node.marqueeVelocityWord.map {
        NativeSwiftMarqueeSnapshot(
          iterations: node.marqueeIterations, animationMode: node.marqueeAnimationMode,
          repeatDelayMillis: try resolvedFloat(
            node.marqueeRepeatDelayWord, NativeSwiftWireField.marqueeRepeatDelay, values: values),
          initialDelayMillis: try resolvedFloat(
            node.marqueeInitialDelayWord, NativeSwiftWireField.marqueeInitialDelay, values: values),
          spacing: try resolvedFloat(
            node.marqueeSpacingWord, NativeSwiftWireField.marqueeSpacing, values: values),
          velocity: try resolvedFloat(
            $0, NativeSwiftWireField.marqueeVelocity, values: values, positive: true))
      },
      text: text,
      custom: custom,
      layoutComputes: node.layoutComputes.map { resolvedLayoutCompute($0, values: values) },
      visibilityTransition: visibilityTransition)
  }

  /// A component's `LayoutComputeOperation` with the frame's values and lists its body reads, so a
  /// host's layout pass can run it without reaching back into the session.
  private func resolvedLayoutCompute(
    _ compute: ParsedLayoutCompute, values: [Int: Float]
  ) -> NativeSwiftLayoutComputeSnapshot {
    var readValues: [Int: Float] = [:]
    var listIDs: Set<Int> = [compute.boundsID]
    for step in compute.steps {
      for id in step.referencedIDs {
        if let value = values[id] { readValues[id] = value }
        if id & NativeSwiftIDRegion.mask == NativeSwiftIDRegion.array { listIDs.insert(id) }
      }
      if case .update(let listID, _, _) = step { listIDs.insert(listID) }
    }
    var lists: [Int: [Float]] = [:]
    for id in listIDs {
      if let list = floatList(id: id, staticFirst: true, values: values) { lists[id] = list }
    }
    // A list is dynamic when it is a DynamicFloatList and no static list of the same id shadows
    // it, as `floatList(staticFirst:)` reads it: the reference seeds the component's box into, and
    // applies `UpdateDynamicFloatList` to, only those.
    // A list a host overrides is not dynamic: the body reads the host's values, and an update to
    // the document's list underneath stays invisible while the override stands, as on the Kotlin
    // player.
    let dynamicListIDs = listIDs.filter {
      document.dynamicFloatLists[$0] != nil && document.floatLists[$0] == nil
        && floatArrayOverrides[$0] == nil
    }
    return NativeSwiftLayoutComputeSnapshot(
      type: compute.type, boundsID: compute.boundsID, animateChanges: compute.animateChanges,
      steps: compute.steps, dynamicListIDs: dynamicListIDs, lists: lists, values: readValues)
  }

  /// A state layout's branches, unwrapping the bare content node they usually share.
  private func stateBranches(of node: ParsedNode) -> [ParsedNode] {
    guard node.children.count == 1, node.children[0].kind == .content,
      !node.children[0].children.isEmpty
    else { return node.children }
    return node.children[0].children
  }

  /// The width or height type a state layout resolves with; every other node keeps its own.
  ///
  /// The reference's `StateLayout` adopts its active child's size, so **its own dimension is
  /// dropped whatever kind it is** — a `FILL` modifier made the container cover the whole parent and
  /// paint its background over the branch, and a fixed one held the container at a size the branch
  /// never had. `interaction_click_button` declares `height(100)` on a container whose branches are
  /// 40 and 80 tall, and the reference reports 40 and then 80. Bounds (`widthIn`/`heightIn`) still
  /// apply: they constrain the child's size rather than replacing it.
  /// A width or height modifier's value. A bare `fillMaxWidth()`/`fillMaxHeight()` writes the
  /// canonical NaN as its fraction, which the reference reads as 1 (`fillFraction()` in
  /// `RcNativeSnapshot.kt`); resolved as an expression reference it would become 0 and be
  /// indistinguishable from an explicit zero fraction, so the raw word is checked here, where it
  /// still exists.
  private func resolveOptionalFloat(_ word: UInt32, values: [Int: Float]) -> Float? {
    if let id = NativeSwiftFloatExpression.referenceID(word) {
      guard let value = values[id], value.isFinite else { return nil }
      return value
    }
    let value = Float(bitPattern: word)
    return value.isFinite ? value : nil
  }

  private func resolvedDimension(
    _ word: UInt32, type: Int, _ field: String, values: [Int: Float]
  ) throws -> (type: Int, value: Float) {
    if NativeSwiftDimensionType.isFill(type) && word == Float.nan.bitPattern {
      return (type, 1)
    }
    if type == NativeSwiftDimensionType.weight {
      guard let value = resolveOptionalFloat(word, values: values), value > 0 else {
        return (NativeSwiftDimensionType.wrap, 0)
      }
      return (type, value)
    }
    return (type, try resolvedFloat(word, field, values: values))
  }

  private func stateLayoutDimension(_ node: ParsedNode, isWidth: Bool) -> Int {
    guard node.stateIndexID != nil else { return isWidth ? node.widthType : node.heightType }
    return NativeSwiftDimensionType.wrap
  }

  /// A node's children, with a state layout's inactive branches marked GONE.
  ///
  /// A `StateLayout` shows one child — the one its index integer selects — and keeps the others
  /// GONE so they can take part in a transition. Laid out as a plain box it showed *every* branch
  /// stacked, which is the single largest remaining raster difference on the native lane.
  private func resolvedChildren(
    of node: ParsedNode, values: [Int: Float], colors resolvedColors: [Int: UInt32],
    timeSeconds: TimeInterval, stateBranchActive: Int? = nil
  ) throws -> [NativeSwiftNodeSnapshot] {
    // A state layout's own index decides which of *its* branches is shown, and the branches are
    // usually wrapped in the same bare content node every other container uses.
    if let indexID = node.stateIndexID, !node.children.isEmpty {
      let wrapper = node.children.count == 1 && node.children[0].kind == .content
        ? node.children[0] : nil
      let branches = stateBranches(of: node)
      guard !branches.isEmpty else {
        return try node.children.map {
          try resolve($0, values: values, colors: resolvedColors, timeSeconds: timeSeconds)
        }
      }
      let active = min(max(integers[indexID] ?? 0, 0), branches.count - 1)
      if let wrapper {
        return [
          try resolve(
            wrapper, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
            stateBranchActive: active)
        ]
      }
      return try node.children.enumerated().map { position, child in
        try resolve(
          child, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
          visibilityOverride: position == active
            ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone)
      }
    }
    return try node.children.enumerated().map { position, child in
      try resolve(
        child, values: values, colors: resolvedColors, timeSeconds: timeSeconds,
        visibilityOverride: stateBranchActive.map {
          position == $0 ? NativeSwiftVisibility.visible : NativeSwiftVisibility.gone
        })
    }
  }

  /// Resolves a float field that a document may either state outright or compute.
  ///
  /// A literal word is its own bit pattern, so `resolve` is a strict generalisation of the eager
  /// `Float` these fields used to hold; a NaN-boxed word is a reference into `values`. Validation
  /// that used to run while parsing runs here, because a computed field has nothing to validate
  /// until it resolves — and failing here is what keeps a garbage value from reaching UIKit.
  /// A `CoreText`'s font settings with their tags and values resolved. A tag with no text, or a
  /// value that does not resolve to a number, is dropped, as the Compose player drops it.
  private func fontSettings(
    _ source: ParsedText, values: [Int: Float]
  ) -> [NativeSwiftFontSetting] {
    var settings: [NativeSwiftFontSetting] = []
    for (tagID, word) in zip(source.fontSettingTagIDs, source.fontSettingValueWords) {
      guard let tag = texts[tagID], !tag.isEmpty else { continue }
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      if value.isFinite { settings.append(NativeSwiftFontSetting(tag: tag, value: value)) }
    }
    return settings
  }

  private func resolvedFloat(
    _ word: UInt32, _ field: String, values: [Int: Float], positive: Bool = false
  ) throws -> Float {
    let value = NativeSwiftFloatExpression.resolve(word, values: values)
    guard value.isFinite else {
      throw NativeSwiftCoreError.malformed(offset: 0, reason: "\(field) resolved to \(value)")
    }
    guard !positive || value > 0 else {
      throw NativeSwiftCoreError.malformed(
        offset: 0, reason: "\(field) resolved to \(value), which is not positive")
    }
    return value
  }

  /// The variables a layout's scroll measurements change: `NativeSwiftScrollExtents.writes`.
  private func scrollExtentWrites(
    _ measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?
  ) -> [Int: Float] {
    NativeSwiftScrollExtents.writes(
      of: document.scrollsWithExtents, measurement: measurement, currentFloats: floats,
      overrides: floatOverrides)
  }

  /// A layout's `updateFloat` of each variable: both numeric views, not a host write, so a host
  /// override still wins. Returns whether anything was loaded.
  private func loadLayoutFloats(_ valuesByVariable: [Int: Float]) -> Bool {
    for (variableID, value) in valuesByVariable {
      floats[variableID] = value
      integers[variableID] = nativeSwiftIntegerView(value)
    }
    return !valuesByVariable.isEmpty
  }

  /// Loads what a host's layout measured of its scrolls, for a host that refines frames on a copy
  /// of this session. Returns whether a value changed.
  @discardableResult
  public func publishScrollLayout(_ measured: [Int: NativeSwiftScrollMeasurement]) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard loadLayoutFloats(scrollExtentWrites { measured[$0] }) else { return false }
    staticSnapshotCache = nil
    return true
  }

  /// A touch down on a scroll at `timeSeconds`: its settle, if one runs, stops where a frame then
  /// would show it (`TouchExpression.touchDown`). Other scrolls' settles run on.
  ///
  /// - Returns: the position the settle stopped at, or nil when the scroll was not settling.
  @discardableResult
  public func catchScroll(componentID: Int, timeSeconds: TimeInterval) -> Float? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let positionID = document.nodes[componentID]?.scrollStop?.positionID,
      let settle = scrollSettles.removeValue(forKey: positionID)
    else { return nil }

    let caughtAt = settlePosition(settle, at: timeSeconds)
    writeFloatViews(positionID, caughtAt)
    staticSnapshotCache = nil
    return caughtAt
  }

  /// A release of a scroll whose touch expression stops on even notches: from the next frame its
  /// position settles on a notch along AndroidX's curve (`TouchExpression.touchUp`), and the
  /// snapshot asks for frames until it is there.
  ///
  /// - Parameters:
  ///   - sample: where the finger let go and its velocity, in document units per second.
  ///   - measurement: what the host's layout measured of the scroll, loaded as a layout loads it
  ///     so the notches span the current content; nil keeps the loaded extents.
  ///   - timeSeconds: the release instant, on the clock frames are resolved against.
  /// - Returns: whether the scroll settles; false leaves the release to the caller.
  public func releaseScroll(
    componentID: Int, sample: NativeSwiftPointerSample,
    measurement: NativeSwiftScrollMeasurement?, timeSeconds: TimeInterval
  ) throws -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let stop = document.nodes[componentID]?.scrollStop, stop.settlesOnEvenNotches else {
      return false
    }

    if let measurement, loadLayoutFloats(scrollExtentWrites { $0 == componentID ? measurement : nil })
    {
      staticSnapshotCache = nil
    }
    let values = try resolvedFloats(timeSeconds: timeSeconds)
    func resolve(_ word: UInt32) -> Float { NativeSwiftFloatExpression.resolve(word, values: values) }
    let position = values[stop.positionID] ?? 0
    let minimum = resolve(stop.minimumWord)
    let maximum = resolve(stop.maximumWord)
    let spec = stop.specWords.map(resolve)
    let slope = try releaseSlope(of: stop, sample: sample, values: values)
    guard let count = spec.first,
      let destination = NativeSwiftEvenNotches.destination(
        from: position, slope: slope, minimum: minimum, maximum: maximum, count: count,
        notchMaximum: spec.count > 1 ? spec[1] : maximum)
    else { return false }

    scrollSettles[stop.positionID] = NativeSwiftScrollSettle(
      easing: NativeSwiftVelocityEasing(
        from: position, to: destination, velocity: slope, limits: stop.limits),
      releasedAt: timeSeconds, minimumWord: stop.minimumWord, maximumWord: stop.maximumWord)
    staticSnapshotCache = nil
    return true
  }

  /// How fast the position moves with the finger at release: the touch expression at the release
  /// point and a tenth of a millisecond further along the finger's velocity
  /// (`TouchExpression.touchUp`'s slope).
  private func releaseSlope(
    of stop: NativeSwiftScrollStop, sample: NativeSwiftPointerSample, values: [Int: Float]
  ) throws -> Float {
    let interval = NativeSwiftScrollSettle.slopeIntervalSeconds
    func positionWithFinger(at x: Float, _ y: Float) throws -> Float {
      var fingerValues = values
      fingerValues[NativeSwiftSystemVariables.touchX] = x
      fingerValues[NativeSwiftSystemVariables.touchY] = y
      return try NativeSwiftFloatExpression.evaluate(
        stop.expressionWords, values: fingerValues, opcode: NativeSwiftWireOpcode.touchExpression,
        offset: 0)
    }
    let atRelease = try positionWithFinger(at: sample.x, sample.y)
    let moved = try positionWithFinger(
      at: sample.x + sample.velocityX * interval, sample.y + sample.velocityY * interval)
    return (moved - atRelease) / interval
  }

  /// Moves every settling scroll to where its curve is at `timeSeconds`, held inside its range,
  /// and ends each settle whose curve is over (`TouchExpression.apply`). O(s) in the settles.
  private func advanceScrollSettles(to timeSeconds: TimeInterval) {
    guard !scrollSettles.isEmpty else { return }

    for (positionID, settle) in scrollSettles {
      writeFloatViews(positionID, settlePosition(settle, at: timeSeconds))
      if settle.isFinished(at: timeSeconds) { scrollSettles[positionID] = nil }
    }
    staticSnapshotCache = nil
  }

  /// Where `settle` has its scroll at `timeSeconds`, inside the range its words name now.
  private func settlePosition(_ settle: NativeSwiftScrollSettle, at timeSeconds: TimeInterval)
    -> Float
  {
    settle.position(
      at: timeSeconds, minimum: currentValue(of: settle.minimumWord),
      maximum: currentValue(of: settle.maximumWord))
  }

  /// A float word's value now, without resolving the frame: a constant, or the slot it names.
  private func currentValue(of word: UInt32) -> Float {
    guard let id = NativeSwiftFloatExpression.referenceID(word) else {
      return Float(bitPattern: word)
    }
    return floatOverrides[id] ?? floats[id] ?? 0
  }

  /// A write that is not the settle's own stops the settle of the slot it lands on, keeping the
  /// written value, as `TouchExpression.apply` adopts an override.
  private func endScrollSettle(of positionID: Int) {
    scrollSettles[positionID] = nil
  }

  /// A float write: the float view, and the integer view under the same id, truncated toward zero
  /// and clamped to 32 bits — `RcPlayerState.storeFloat`, as AndroidX
  /// `RemoteComposeState.updateFloat` / `overrideFloat` publish both. Integer expressions, a state
  /// layout's index and visibility read the integer view.
  private func storeFloat(_ id: Int, _ value: Float) {
    endScrollSettle(of: id)
    writeFloatViews(id, value)
  }

  /// Both numeric views of a float write, for a writer that owns the slot: a settle.
  private func writeFloatViews(_ id: Int, _ value: Float) {
    floatOverrides[id] = value
    integers[id] = nativeSwiftIntegerView(value)
  }

  /// An integer write — `RcPlayerState.setInteger`, as AndroidX `RemoteComposeState.updateInteger`:
  /// nothing for the integer the id already holds, else both views, the float being the integer.
  /// A float override is dropped and a document float at the id takes the integer, so the float
  /// view is the integer without marking the id written (`writtenNamedValues` reads overrides);
  /// with no document float the view is the integer's projection. Returns whether the id changed.
  @discardableResult
  private func storeInteger(_ id: Int, _ value: Int) -> Bool {
    guard integers[id] != value else { return false }
    endScrollSettle(of: id)
    integers[id] = value
    floatOverrides.removeValue(forKey: id)
    if floats[id] != nil { floats[id] = Float(value) }
    return true
  }

  /// Integer expressions are retained document state. Re-evaluate them in wire declaration order
  /// whenever a frame or gesture observes state, so an action that changes an input propagates to
  /// conditionals, text lookup and integer-to-float projections in that same frame.
  private func resolveIntegerExpressions() throws {
    for id in document.integerExpressionOrder {
      guard let expression = document.integerExpressions[id] else { continue }
      // As the reference's `applyIntegerExpression`: a `setInteger`, both views. Unlike it, an id a
      // document action wrote is not skipped (a known gap: the session keeps no action override).
      storeInteger(
        id,
        try NativeSwiftIntegerExpression.evaluate(
          mask: expression.mask, tokens: expression.tokens, values: integers,
          offset: expression.offset))
    }
  }

  /// A data-map entry's integer value: a long entry reads the long (a host's included), truncated
  /// to 32 bits as the Kotlin player's `Long.toInt()` is; the others read the integer.
  private func dataMapInteger(type: Int, valueID: Int) -> Int {
    guard type == NativeSwiftDataMapType.long else { return integers[valueID] ?? 0 }
    return Int(Int32(truncatingIfNeeded: long(valueID) ?? 0))
  }

  /// The long at `id`: a host's, over the document's `LongConstant`.
  private func long(_ id: Int) -> Int64? {
    longOverrides[id] ?? document.longConstants[id]
  }

  /// Whether a `fromArgument` interval reads its argument as now — the host's long at it was
  /// cleared and the document gives it no `LongConstant` — while its instant is a stated one, so the
  /// value moves with the clock: the Kotlin player counts that a clock read
  /// (`RcPlayerState.applyTimeAttribute`). The decoder cannot know it, as a host's long decides it.
  private var measuresFromNowForAMissingArgument: Bool {
    typealias TimeType = NativeSwiftTimeAttributeType
    let fromArgument: Set<Int> = [
      TimeType.fromArgumentSeconds, TimeType.fromArgumentMinutes, TimeType.fromArgumentHours,
    ]
    return document.timeAttributes.contains { attribute in
      fromArgument.contains(attribute.type) && long(attribute.timeID) != nil
        && attribute.argumentIDs.first.map { long($0) == nil } == true
    }
  }

  /// AndroidX `TimeAttribute.paint`: one calendar field or interval, read from an instant.
  ///
  /// The instant is the `LongConstant` the operation names, or the host's wall clock when the
  /// document names none. Fields are read in the wall clock's zone, as the reference reads the
  /// system zone. Month and day of week are zero-based, as they are in the reference. A missing
  /// argument is read as now, as a missing instant is (`TimeAttribute.java:243-244`; the reference
  /// would cast a null and throw, `:259-260`), as the Kotlin player reads it. A value with nothing
  /// to measure from — no wall clock for a `NOW`, `LOAD` or argument-less interval — leaves the
  /// slot unwritten rather than inventing an epoch.
  private func timeAttribute(
    _ attribute: ParsedTimeAttribute, timeSeconds: TimeInterval,
    wallClock: NativeSwiftWallClock?
  ) -> Float? {
    guard let selectedMillis = long(attribute.timeID) ?? wallClock?.epochMillis
    else { return nil }
    let selected = NativeSwiftWallClock(
      epochMillis: selectedMillis,
      offsetSeconds: wallClock?.offsetSeconds(atEpochMillis: selectedMillis) ?? 0)
    let fields = selected.fields
    typealias TimeType = NativeSwiftTimeAttributeType
    // As the reference computes it (`TimeAttribute.java:254-288`): a `long` subtraction, which
    // wraps rather than traps for instants as far apart as Int64.max and Int64.min; seconds in
    // Float (`delta * 1E-3f`), minutes and hours in Double, as the Kotlin player does too.
    func interval(since start: Int64, unit: Double) -> Float {
      let delta = selectedMillis &- start
      return unit == 1 ? Float(delta) * 0.001 : Float(Double(delta) * 0.001 / unit)
    }
    switch attribute.type {
    case TimeType.fromNowSeconds, TimeType.fromNowMinutes, TimeType.fromNowHours:
      guard let now = wallClock?.epochMillis else { return nil }
      let unit: Double = attribute.type == TimeType.fromNowSeconds
        ? 1 : attribute.type == TimeType.fromNowMinutes ? 60 : 3600
      return interval(since: now, unit: unit)
    case TimeType.fromArgumentSeconds, TimeType.fromArgumentMinutes, TimeType.fromArgumentHours:
      guard let argumentID = attribute.argumentIDs.first,
        let argument = long(argumentID) ?? wallClock?.epochMillis
      else { return nil }
      let unit: Double = attribute.type == TimeType.fromArgumentSeconds
        ? 1 : attribute.type == TimeType.fromArgumentMinutes ? 60 : 3600
      return interval(since: argument, unit: unit)
    case TimeType.second: return Float(fields.second)
    case TimeType.minute: return Float(fields.minute)
    case TimeType.hour: return Float(fields.hour)
    case TimeType.dayOfMonth: return Float(fields.dayOfMonth)
    case TimeType.monthValue: return Float(fields.month - 1)
    case TimeType.dayOfWeek: return Float(fields.isoDayOfWeek - 1)
    case TimeType.year: return Float(fields.year)
    case TimeType.fromLoadSeconds:
      // The document loaded `timeSeconds` before the wall clock's instant.
      guard let now = wallClock?.epochMillis else { return nil }
      // In Double too: `Int64(_:)` traps on a non-finite or out-of-range elapsed time.
      let loadMillis = Double(now) - (timeSeconds * 1000).rounded()
      return Float((Double(selectedMillis) - loadMillis) * 0.001)
    case TimeType.dayOfYear: return Float(fields.dayOfYear)
    default: return nil
    }
  }

  private func resolvedFloats(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock? = nil,
    measuredComponents: [Int: NativeSwiftMeasuredSize] = [:], resolveAnimatedValues: Bool = true
  ) throws -> [Int: Float] {
    // `EPOCH_SECOND` is an integer the player owns, so it is installed before the integer
    // expressions that read it, not after them. Whether the document claims the id instead is
    // learned below from what the document itself writes there, not from the slot being empty:
    // after the first frame the slot holds the previous frame's epoch.
    for (id, size) in imageSizeByID where floats[id] != size || floatOverrides[id] != nil {
      floats[id] = size
      floatOverrides.removeValue(forKey: id)
      integers[id] = nativeSwiftIntegerView(size)
    }
    let epochSecond = NativeSwiftSystemVariables.epochSecond
    let hostOwnsEpochSecond =
      !documentClaimsEpochSecond && document.integers[epochSecond] == nil
      && document.floats[epochSecond] == nil && document.integerExpressions[epochSecond] == nil
      && floatOverrides[epochSecond] == nil
    if hostOwnsEpochSecond, let wallClock {
      integers[epochSecond] = Int(NativeSwiftWallClock.floorDiv(wallClock.epochMillis, 1000))
    }
    // The integer expressions' values from the previous pass, which the wire-ordered pass below
    // starts from.
    let integerExpressionsBeforePass =
      wireOrderedExpressions.isEmpty
      ? [:] : document.integerExpressionOrder.reduce(into: [Int: Int?]()) { $0[$1] = integers[$1] }
    try resolveIntegerExpressions()
    var result = floats
    result.merge(floatOverrides) { _, override in override }
    // RemoteBoolean is encoded as a named RemoteInt, then projected into float/color expressions by
    // RemoteInt.toRemoteFloat(). Expose integer slots to the float evaluator without overriding a
    // real float that deliberately shares an id.
    var projectedIntegers: Set<Int> = []
    func projectIntegerSlot(_ id: Int) {
      // The player's own epoch is published after the document's producers have had their say.
      guard result[id] == nil, let value = integers[id], !(hostOwnsEpochSecond && id == epochSecond)
      else { return }
      result[id] = Float(value)
      projectedIntegers.insert(id)
    }
    // O(slots + written ids) per resolution, not O(every integer view).
    for id in integerSlotIDs { projectIntegerSlot(id) }
    for id in writtenIntegerAndTextIDs where !integerSlotIDs.contains(id) {
      projectIntegerSlot(id)
    }
    // A copied dynamic colour is encoded as colour expression → channel attributes → colour
    // expression. Resolve the source colours before extracting their channels so the final colour
    // pass can preserve copies such as a selected tint with reduced alpha. Only a channel attribute
    // reads this preliminary table, so a document without one does not pay for a second colour
    // resolution per frame; `resolveColors` has no side effects to preserve.
    if !document.colorAttributes.isEmpty {
      let preliminaryColors = resolveColors(values: result)
      for attribute in document.colorAttributes {
        guard floatOverrides[attribute.outputID] == nil else { continue }
        result[attribute.outputID] = colorAttribute(
          attribute.type, of: preliminaryColors[attribute.colorID] ?? 0)
      }
    }
    // Player-supplied clocks. A document that declares its own value at one of these ids keeps it,
    // matching the reference player's claimed-id rule — `floats` seeds `result`.
    //
    // The animation clock is the host's logical timeline, not the wall clock: it is what a capture
    // can hold still. `CONTINUOUS_SEC` is the wall clock's seconds within the current hour when a
    // host supplies one; without one the elapsed time is the only clock this core has, and a
    // document that animates off it still moves rather than standing at the 1970 epoch.
    let animationTime = Float(timeSeconds)
    if result[NativeSwiftSystemVariables.animationTime] == nil {
      result[NativeSwiftSystemVariables.animationTime] = animationTime
    }
    if let wallClock {
      let fields = wallClock.fields
      if result[NativeSwiftSystemVariables.continuousSeconds] == nil {
        result[NativeSwiftSystemVariables.continuousSeconds] =
          Float(fields.secondOfHour) + Float(fields.millisOfSecond) * 0.001
      }
      if result[NativeSwiftSystemVariables.timeInSeconds] == nil {
        result[NativeSwiftSystemVariables.timeInSeconds] = Float(fields.secondOfHour)
      }
      if result[NativeSwiftSystemVariables.timeInMinutes] == nil {
        result[NativeSwiftSystemVariables.timeInMinutes] =
          Float(fields.hour * 60 + fields.minute)
      }
      if result[NativeSwiftSystemVariables.timeInHours] == nil {
        result[NativeSwiftSystemVariables.timeInHours] = Float(fields.hour)
      }
      if result[NativeSwiftSystemVariables.calendarMonth] == nil {
        result[NativeSwiftSystemVariables.calendarMonth] = Float(fields.month)
      }
      if result[NativeSwiftSystemVariables.offsetToUTC] == nil {
        result[NativeSwiftSystemVariables.offsetToUTC] = Float(wallClock.offsetSeconds)
      }
      if result[NativeSwiftSystemVariables.weekDay] == nil {
        result[NativeSwiftSystemVariables.weekDay] = Float(fields.isoDayOfWeek)
      }
      if result[NativeSwiftSystemVariables.dayOfMonth] == nil {
        result[NativeSwiftSystemVariables.dayOfMonth] = Float(fields.dayOfMonth)
      }
      if result[NativeSwiftSystemVariables.dayOfYear] == nil {
        result[NativeSwiftSystemVariables.dayOfYear] = Float(fields.dayOfYear)
      }
      if result[NativeSwiftSystemVariables.year] == nil {
        result[NativeSwiftSystemVariables.year] = Float(fields.year)
      }
      if hostOwnsEpochSecond {
        if result[epochSecond] == nil {
          result[epochSecond] = Float(NativeSwiftWallClock.floorDiv(wallClock.epochMillis, 1000))
        } else {
          // A document operation wrote the id first (the reference's claimed-id rule): it is the
          // document's from now on, and the integer this resolution installed is withdrawn.
          documentClaimsEpochSecond = true
          integers.removeValue(forKey: epochSecond)
        }
      }
    } else if result[NativeSwiftSystemVariables.continuousSeconds] == nil {
      result[NativeSwiftSystemVariables.continuousSeconds] = animationTime
    }
    // Not clocks, but owed by the player for the same reason and with the same failure: an
    // unsupplied reference resolves to 0 here, so a `RemoteDensity.Host` capture's
    // `([33] 14.0 / [27] / 15.0 *)` divides by zero and every size built from it becomes NaN.
    // A document that declares its own value at either id keeps it — `floats` seeds `result`.
    if result[NativeSwiftSystemVariables.density] == nil {
      result[NativeSwiftSystemVariables.density] = hostDensity
    }
    if result[NativeSwiftSystemVariables.fontSize] == nil {
      result[NativeSwiftSystemVariables.fontSize] =
        NativeSwiftSystemVariables.defaultFontSizeSp * hostFontScale * hostDensity
    }
    // A length reads the text as the session last resolved it; the settle pass below brings a
    // derived text's length up to date within the same resolution.
    for length in document.textLengths where floatOverrides[length.outputID] == nil {
      guard let text = texts[length.textID] else { continue }
      result[length.outputID] = Float(text.utf16.count)
    }
    for attribute in document.timeAttributes {
      guard floatOverrides[attribute.outputID] == nil,
        let value = timeAttribute(attribute, timeSeconds: timeSeconds, wallClock: wallClock)
      else { continue }
      result[attribute.outputID] = value
    }
    // Expressions are evaluated twice, deliberately. A component-value binding measures a node, and
    // a node's own geometry can now itself be a reference, so neither ordering is right alone: the
    // first pass gives the measurement something better than zero to read, the second lets an
    // expression that reads a measured value see it. Evaluation is pure, so repeating it is safe.
    //
    // This first pass is deliberately tolerant. An expression that reads a binding the measurement
    // below has not produced yet resolves that reference to zero, which can divide to a non-finite
    // result that `evaluate` rejects — correctly, but not yet. Dropping it here leaves the id
    // unset, exactly as it was before this pass existed; the authoritative pass after the
    // measurement evaluates it for real and throws if it is still bad.
    //
    // The first pass only changes what the second computes when something sits between them to
    // read it -- a component-value binding -- or when an expression reads an id that the same or a
    // later expression writes, which the second pass then sees updated. Without either, the second
    // pass reads exactly what the first did and recomputes the same values (animation runtimes
    // return the same value for the same target at the same instant), so the decoder decides once
    // per document whether the first pass is needed at all.
    for expression in document.expressions where document.needsTolerantExpressionPass {
      guard floatOverrides[expression.id] == nil else { continue }
      if let value = try? NativeSwiftFloatExpression.evaluate(
        expression.words, values: result, opcode: expression.opcode, offset: expression.offset)
      {
        if resolveAnimatedValues, expression.animationWords != nil,
          let runtime = try? animationRuntime(for: expression)
        {
          // Geometry bindings are measured immediately below. They must see the same animated
          // value the final resolver will draw, not the expression's raw target.
          result[expression.id] = runtime.evaluate(target: value, at: Float(timeSeconds))
        } else {
          result[expression.id] = value
        }
      }
    }
    // Subtree estimates are pure in (node, dimension) for one `values` table, so they are shared
    // across bindings -- a parent and child both bound, or a width and height binding on one node,
    // walk the same subtree. A binding writes `result`, though, so when any layout word reads a
    // bound value the table is dropped before each binding's estimate instead.
    var estimates: [NativeSwiftEstimateKey: Float] = [:]
    for binding in document.componentValues {
      guard floatOverrides[binding.valueID] == nil else { continue }
      // A real measurement wins over any estimate. Width and height are the only two types this
      // player resolves, and they are the two a host can report.
      if let measured = measuredComponents[binding.componentID],
        binding.type == NativeSwiftComponentValueType.width
          || binding.type == NativeSwiftComponentValueType.height
      {
        result[binding.valueID] =
          binding.type == NativeSwiftComponentValueType.width ? measured.width : measured.height
        continue
      }
      let available =
        binding.type == NativeSwiftComponentValueType.width
        ? Float(document.width) : Float(document.height)
      guard let node = document.nodes[binding.componentID] else {
        // Matching the reference player: a width or height binding to a component this document
        // does not describe resolves to the document's own, rather than leaving the id unset and
        // taking every expression built on it down with it.
        if binding.type == NativeSwiftComponentValueType.width
          || binding.type == NativeSwiftComponentValueType.height
        {
          result[binding.valueID] = available
        }
        continue
      }
      let measuredNode = node.parent ?? node
      if document.layoutReadsComponentValues { estimates.removeAll(keepingCapacity: true) }
      result[binding.valueID] = estimatedDimension(
        of: measuredNode, type: binding.type, available: available, values: result,
        estimates: &estimates)
    }
    func evaluate(_ expression: ParsedFloatExpression) throws {
      guard floatOverrides[expression.id] == nil else { return }
      let target = try NativeSwiftFloatExpression.evaluate(
        expression.words, values: result, opcode: expression.opcode, offset: expression.offset)
      if resolveAnimatedValues, expression.animationWords != nil {
        let runtime = try animationRuntime(for: expression)
        result[expression.id] = runtime.evaluate(target: target, at: Float(timeSeconds))
      } else {
        result[expression.id] = target
      }
    }
    func evaluateExpressions() throws {
      for expression in document.expressions { try evaluate(expression) }
    }
    if wireOrderedExpressions.isEmpty {
      try evaluateExpressions()
    } else {
      // The document's integers read floats, as AndroidX's `setFloat` lets them: every float has an
      // integer view, so an integer expression or a state layout that names a float expression or
      // a clock reads it truncated. The reference runs one pass in wire order, so the integer and
      // float expressions run here as one loop in that order: each reads what came before it this
      // pass, and what comes after it as the previous pass left it.
      for (id, value) in integerExpressionsBeforePass {
        integers[id] = value
        if floatOverrides[id] == nil {
          result[id] = floats[id] ?? value.map(Float.init)
        }
      }
      // Floats the document does not compute (clocks, host writes, component sizes) are known
      // before every expression.
      for id in integerReadsOfFloats where !floatExpressionIDs.contains(id) {
        if let value = result[id] { integers[id] = nativeSwiftIntegerView(value) }
      }
      for step in wireOrderedExpressions {
        switch step {
        case .integer(let id):
          guard let expression = document.integerExpressions[id] else { continue }
          storeInteger(
            id,
            try NativeSwiftIntegerExpression.evaluate(
              mask: expression.mask, tokens: expression.tokens, values: integers,
              offset: expression.offset))
          if floatOverrides[id] == nil, let value = floats[id] ?? integers[id].map(Float.init) {
            result[id] = value
          }
        case .float(let index):
          let expression = document.expressions[index]
          try evaluate(expression)
          if integerReadsOfFloats.contains(expression.id), let value = result[expression.id] {
            integers[expression.id] = nativeSwiftIntegerView(value)
          }
        }
      }
    }
    // Text lengths and `ID_LOOKUP` feed expressions but are produced from state the expressions
    // themselves decide (a derived text, a computed index). The reference runs them in wire order;
    // this settles them instead: produce, and if any output moved, re-run what reads it. Chains are
    // short, so a few rounds reach the fixed point wire order would.
    if !document.textLengths.isEmpty || !document.idLookups.isEmpty {
      for _ in 0..<4 {
        var changed = false
        if !document.textLengths.isEmpty {
          resolveTextOperations(values: result)
          for length in document.textLengths where floatOverrides[length.outputID] == nil {
            guard let text = texts[length.textID] else { continue }
            let value = Float(text.utf16.count)
            if result[length.outputID] != value {
              result[length.outputID] = value
              changed = true
            }
          }
        }
        // `ID_LOOKUP` publishes an integer, and integers are visible to float expressions. A list
        // that does not exist, or an index outside it, leaves the slot as it was.
        for lookup in document.idLookups {
          guard let ids = document.idLists[lookup.listID] else { continue }
          let index = nativeSwiftClampedInt(
            NativeSwiftFloatExpression.resolve(lookup.index, values: result))
          // The reference's `setInteger`, as every integer write.
          guard ids.indices.contains(index), storeInteger(lookup.outputID, ids[index]) else {
            continue
          }
          result[lookup.outputID] = Float(ids[index])
          changed = true
        }
        guard changed else { break }
        try resolveIntegerExpressions()
        for id in projectedIntegers {
          if let value = integers[id] { result[id] = Float(value) }
        }
        // An integer expression moved its id's float view with it (a document float, or the
        // projection once a float override was dropped).
        for id in document.integerExpressionOrder where floatOverrides[id] == nil {
          if let value = floats[id] ?? integers[id].map(Float.init) { result[id] = value }
        }
        try evaluateExpressions()
      }
    }
    for operation in document.matrixVectorMath {
      guard let matrix = resolvedMatrix(operation.matrixID, values: result) else { continue }
      let input = operation.inputWords.map { NativeSwiftFloatExpression.resolve($0, values: result) }
      var output = [Float](repeating: 0, count: operation.outputIDs.count)
      if operation.type == NativeSwiftMatrixVectorMathType.multiply {
        for row in output.indices {
          var value = matrix[3 + row * 4]
          for column in input.indices { value += matrix[column + row * 4] * input[column] }
          output[row] = value
        }
      } else {
        var input4 = [Float](repeating: 0, count: 4)
        input4[3] = 1
        for index in input.indices { input4[index] = input[index] }
        var output4 = [Float](repeating: 0, count: 4)
        for row in 0..<4 {
          for column in 0..<4 { output4[row] += matrix[column + row * 4] * input4[column] }
        }
        guard output4[3] != 0 else { continue }
        for index in output.indices { output[index] = output4[index] / output4[3] }
      }
      for (index, outputID) in operation.outputIDs.enumerated() { result[outputID] = output[index] }
    }
    return result
  }

  private func resolvedMatrix(_ id: Int, values: [Int: Float]) -> [Float]? {
    if let constant = document.matrixConstants[id] {
      if constant.values.count == 16 { return constant.values }
      guard constant.values.count == 9 else { return nil }
      let v = constant.values
      return [v[0], v[1], 0, v[2], v[3], v[4], 0, v[5], v[6], v[7], v[8], 0, 0, 0, 0, 1]
    }
    return document.matrixExpressions[id].flatMap {
      NativeSwiftMatrixExpression.evaluate4x4($0, values: values)
    }
  }

  /// The retained runtime for an expression that carries animation words.
  private func animationRuntime(
    for expression: ParsedFloatExpression
  ) throws -> NativeSwiftFloatAnimationRuntime {
    if let existing = floatAnimationRuntimes[expression.id] { return existing }
    let runtime = try NativeSwiftFloatAnimationRuntime(
      animationWords: expression.animationWords ?? [], offset: expression.offset)
    floatAnimationRuntimes[expression.id] = runtime
    return runtime
  }

  private func advanceParticles(values: [Int: Float], timeSeconds: TimeInterval) {
    guard !document.particleOperations.isEmpty, lastParticleFrameTime != timeSeconds else {
      return
    }
    lastParticleFrameTime = timeSeconds
    for definition in document.particleDefinitions where particleSystems[definition.id] == nil {
      particleSystems[definition.id] = NativeSwiftParticleSystemRuntime(definition: definition, values: values)
    }
    particleCompareFired = false
    // Loops and comparisons run in wire order, each seeing what the ones before it left.
    for operation in document.particleOperations {
      switch operation {
      case .loop(let loop):
        guard let system = particleSystems[loop.id] else { continue }
        system.advance(loop: loop, baseValues: values)
        // The ordinary resolver sees the latest particle while drawing a loop body. UIKit's loop
        // renderer replaces these for each child; publishing the last value is still the
        // reference's externally observable register state when no loop child is painted.
        for (index, variableID) in system.variableIDs.enumerated() {
          publishParticleFloat(variableID, system.particles.last?[index] ?? 0)
        }
      case .compare(let compare):
        guard let system = particleSystems[compare.id] else { continue }
        let result = system.compare(compare, baseValues: values)
        particleCompareFired = particleCompareFired || result.fired
        // As with a loop, the registers keep the last particle the comparison loaded. Its body is
        // drawn once, against them, whether or not anything passed; the reference draws it once
        // per particle (or pair) that passes.
        guard let published = result.published else { continue }
        for (index, variableID) in system.variableIDs.enumerated() {
          publishParticleFloat(variableID, published[index])
        }
      }
    }
    staticSnapshotCache = nil
  }

  /// A particle register: the reference publishes it through `setFloat`, both numeric views, and
  /// it replaces whatever an earlier write left there, an integer write's float view included.
  private func publishParticleFloat(_ id: Int, _ value: Float) {
    floats[id] = value
    floatOverrides.removeValue(forKey: id)
    integers[id] = nativeSwiftIntegerView(value)
  }

  /// Resolves text producers in wire order. The output of an operation is immediately visible to
  /// the next operation, including one of a different concrete type.
  private func resolveTextOperations(values: [Int: Float]) {
    for operation in document.textOperations {
      switch operation {
      case .fromFloat(let conversion):
        let value = NativeSwiftFloatExpression.resolve(conversion.value, values: values)
        texts[conversion.outputID] = NativeSwiftTextFormatter.format(
          value, digitsBefore: conversion.digitsBefore, digitsAfter: conversion.digitsAfter,
          flags: conversion.flags)
      case .merge(let merge):
        texts[merge.outputID] = (texts[merge.leftID] ?? "") + (texts[merge.rightID] ?? "")
      case .lookupInt(let lookup):
        guard let ids = document.idLists[lookup.listID], !ids.isEmpty else { continue }
        let index = min(max(integers[lookup.indexID] ?? 0, 0), ids.count - 1)
        texts[lookup.outputID] = texts[ids[index]] ?? ""
      case .lookup(let lookup):
        guard let ids = document.idLists[lookup.listID], !ids.isEmpty else { continue }
        let index = min(
          max(nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(lookup.index, values: values)), 0), ids.count - 1)
        texts[lookup.outputID] = texts[ids[index]] ?? ""
      case .transform(let transform):
        resolveTextTransform(transform, values: values)
      case .subtext(let subtext):
        let units = Array((texts[subtext.textID] ?? "").utf16)
        let start = min(
          max(nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(subtext.start, values: values)), 0),
          units.count)
        let length = nativeSwiftClampedInt(
          NativeSwiftFloatExpression.resolve(subtext.length, values: values))
        // Clamp against the remaining units before adding, so a saturated length cannot overflow.
        let end = length == -1 ? units.count : start + min(max(length, 0), units.count - start)
        texts[subtext.outputID] = String(decoding: units[start..<end], as: UTF16.self)
      }
    }
  }

  /// The protocol's slicing coordinates are UTF-16 code-unit offsets, as in Android's String.
  /// Decode the selected units directly instead of stepping Swift character indices, which would
  /// move differently for emoji and combining sequences.
  private func resolveTextTransform(_ transform: ParsedTextTransform, values: [Int: Float]) {
    let source = texts[transform.textID] ?? ""
    let units = Array(source.utf16)
    let start = max(0, nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(transform.start, values: values)))
    let requestedLength = nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(transform.length, values: values))
    let startOffset = min(start, units.count)
    let remaining = units.count - startOffset
    let length = requestedLength <= 0 ? remaining : min(requestedLength, remaining)
    let selected = String(decoding: units[startOffset..<(startOffset + length)], as: UTF16.self)
    switch transform.operation {
    case NativeSwiftTextTransformOperation.lowercase: texts[transform.outputID] = selected.lowercased()
    case NativeSwiftTextTransformOperation.uppercase: texts[transform.outputID] = selected.uppercased()
    case NativeSwiftTextTransformOperation.trim:
      texts[transform.outputID] = selected.trimmingCharacters(in: .whitespacesAndNewlines)
    case NativeSwiftTextTransformOperation.capitalizeWords:
      var startsWord = true
      texts[transform.outputID] = selected.reduce(into: "") { result, character in
        result += startsWord ? String(character).uppercased() : String(character)
        startsWord = character.isWhitespace
      }
    case NativeSwiftTextTransformOperation.capitalizeFirst:
      var result = ""
      var capitalized = false
      for character in selected {
        if !capitalized && !character.isWhitespace {
          result += String(character).uppercased()
          capitalized = true
        } else {
          result.append(character)
        }
      }
      texts[transform.outputID] = result
    default: texts[transform.outputID] = selected
    }
  }

  /// Visibility as the protocol encodes it, including its override bits.
  ///
  /// Above 15 the value is a mask -- OVERRIDE_GONE 16, OVERRIDE_VISIBLE 32, OVERRIDE_INVISIBLE 64 --
  /// and the plain 0/1/2 meanings apply only below that. The order matters and is the reference's:
  /// visible wins over gone, gone over invisible, and anything unrecognised is gone rather than
  /// visible, so an unknown state hides a component instead of drawing it in an undefined one.
  private func resolvedVisibility(of id: Int) -> Int {
    // An unset integer reads 0, and 0 is GONE -- not visible. That is the reference's behaviour and
    // the corpus asserts it: `column_child_visibility` binds three children to integers the document
    // never assigns, and expects all three GONE while their unmodified ancestors stay VISIBLE.
    // Defaulting to visible instead looks safer and is wrong; a component whose visibility nobody
    // has decided is hidden, not shown.
    let value = integers[id] ?? NativeSwiftVisibility.gone
    if value >= NativeSwiftVisibility.overrideGone {
      if value & NativeSwiftVisibility.overrideVisible == NativeSwiftVisibility.overrideVisible {
        return NativeSwiftVisibility.visible
      }
      if value & NativeSwiftVisibility.overrideGone == NativeSwiftVisibility.overrideGone {
        return NativeSwiftVisibility.gone
      }
      if value & NativeSwiftVisibility.overrideInvisible == NativeSwiftVisibility.overrideInvisible {
        return NativeSwiftVisibility.invisible
      }
      return NativeSwiftVisibility.gone
    }
    switch value {
    case NativeSwiftVisibility.visible: return NativeSwiftVisibility.visible
    case NativeSwiftVisibility.gone: return NativeSwiftVisibility.gone
    case NativeSwiftVisibility.invisible: return NativeSwiftVisibility.invisible
    default: return NativeSwiftVisibility.gone
    }
  }

  private func colorAttribute(_ type: Int, of color: UInt32) -> Float {
    let red = Float((color >> 16) & 0xff) / 255
    let green = Float((color >> 8) & 0xff) / 255
    let blue = Float(color & 0xff) / 255
    let maximum = max(red, green, blue)
    let minimum = min(red, green, blue)
    let delta = maximum - minimum
    switch type {
    case NativeSwiftColorAttributeType.hue:
      let sector: Float
      if maximum == minimum { sector = 0 }
      else if maximum == red { sector = (green - blue) / delta }
      else if maximum == green { sector = (blue - red) / delta + 2 }
      else { sector = (red - green) / delta + 4 }
      var hue = (sector * 60).truncatingRemainder(dividingBy: 360)
      if hue < 0 { hue += 360 }
      return hue / 360
    case NativeSwiftColorAttributeType.saturation: return maximum == minimum ? 0 : delta / maximum
    case NativeSwiftColorAttributeType.brightness: return maximum
    case NativeSwiftColorAttributeType.red: return red
    case NativeSwiftColorAttributeType.green: return green
    case NativeSwiftColorAttributeType.blue: return blue
    default: return Float((color >> 24) & 0xff) / 255
    }
  }

  private func resolveColors(values: [Int: Float]) -> [Int: UInt32] {
    var result = colors
    // Not where the host has set the slot: that value is the host's, whatever the theme, even when
    // it happens to equal the document's light fallback.
    if requestedTheme == NativeSwiftTheme.dark {
      for (id, dark) in document.darkColors where !hostSetColors.contains(id) {
        result[id] = dark
      }
    }
    // Nor a colour expression: a host-set colour ignores the document's writes, as AndroidX
    // `RemoteComposeState.updateColor` and `RcPlayerState.setColor` do, or an expression-backed
    // named colour would replace the host's value every frame.
    for expression in document.colorExpressions where !hostSetColors.contains(expression.outputID) {
      let mode = expression.modeAndAlpha & 0xff
      switch mode {
      case NativeSwiftColorExpressionMode.colorColorInterpolate...NativeSwiftColorExpressionMode.idIDInterpolate:
        // The interpolation modes are two bits: `idColorInterpolate` marks the first colour an id,
        // `colorIDInterpolate` the second, and `idIDInterpolate` both.
        typealias Mode = NativeSwiftColorExpressionMode
        let first = mode & Mode.idColorInterpolate != 0
          ? result[expression.first] ?? 0 : UInt32(bitPattern: Int32(expression.first))
        let second = mode & Mode.colorIDInterpolate != 0
          ? result[expression.second] ?? 0 : UInt32(bitPattern: Int32(expression.second))
        let tween = NativeSwiftFloatExpression.resolve(
          UInt32(bitPattern: Int32(expression.third)), values: values)
        result[expression.outputID] = interpolateColor(first, second, tween: tween)
      case NativeSwiftColorExpressionMode.hsv...NativeSwiftColorExpressionMode.idARGB:
        let alpha: Float
        if mode == NativeSwiftColorExpressionMode.hsv {
          alpha = Float(expression.alphaField) / 255
        } else if mode == NativeSwiftColorExpressionMode.argb {
          alpha = Float(expression.alphaField) / 1024
        }
        else {
          alpha = NativeSwiftFloatExpression.resolve(
            0x7fc0_0000 | expression.alphaField, values: values)
        }
        let first = NativeSwiftFloatExpression.resolve(
          UInt32(bitPattern: Int32(expression.first)), values: values)
        let second = NativeSwiftFloatExpression.resolve(
          UInt32(bitPattern: Int32(expression.second)), values: values)
        let third = NativeSwiftFloatExpression.resolve(
          UInt32(bitPattern: Int32(expression.third)), values: values)
        result[expression.outputID] =
          mode == NativeSwiftColorExpressionMode.hsv
          ? hsvColor(alpha: alpha, hue: first, saturation: second, brightness: third)
          : argbColor(alpha: alpha, red: first, green: second, blue: third)
      default: break
      }
    }
    return result
  }

  private func interpolateColor(_ first: UInt32, _ second: UInt32, tween: Float) -> UInt32 {
    if !tween.isFinite || tween == 0 { return first }
    if tween == 1 { return second }
    func channel(_ color: UInt32, shift: UInt32) -> Float {
      powf(Float((color >> shift) & 0xff) / 255, 2.2)
    }
    func encoded(_ value: Float) -> UInt32 {
      let encoded = powf(max(value, 0), 1 / 2.2)
      guard encoded.isFinite else { return value > 0 ? 255 : 0 }
      return UInt32((min(max(encoded, 0), 1) * 255).rounded())
    }
    let alpha = Float((first >> 24) & 0xff) + tween * Float(Int((second >> 24) & 0xff) - Int((first >> 24) & 0xff))
    let red = channel(first, shift: 16) + tween * (channel(second, shift: 16) - channel(first, shift: 16))
    let green = channel(first, shift: 8) + tween * (channel(second, shift: 8) - channel(first, shift: 8))
    let blue = channel(first, shift: 0) + tween * (channel(second, shift: 0) - channel(first, shift: 0))
    let clampedAlpha = min(max(alpha, 0), 255)
    return UInt32(clampedAlpha.isFinite ? clampedAlpha.rounded() : 0) << 24
      | encoded(red) << 16 | encoded(green) << 8 | encoded(blue)
  }

  /// A colour byte, clamped rather than converted.
  ///
  /// `Int(value)` traps for a non-finite or out-of-range float, and a document is free to compute a
  /// channel from expressions this player cannot bound — a structure-aware mutant found exactly
  /// that. A colour is not worth failing a frame over, so a non-finite channel saturates instead.
  private func argbColor(alpha: Float, red: Float, green: Float, blue: Float) -> UInt32 {
    func byte(_ value: Float) -> UInt32 {
      guard value.isFinite else { return value > 0 ? 255 : 0 }
      return UInt32((min(max(value, 0), 1) * 255).rounded())
    }
    return byte(alpha) << 24 | byte(red) << 16 | byte(green) << 8 | byte(blue)
  }

  private func hsvColor(
    alpha: Float, hue: Float, saturation: Float, brightness: Float
  ) -> UInt32 {
    guard hue.isFinite, saturation.isFinite, brightness.isFinite else {
      return argbColor(alpha: alpha, red: 0, green: 0, blue: 0)
    }
    // Wrapped into [0, 1) before the sector is taken, because `Int(hue * 6)` traps on a hue a
    // document computed beyond Float's integral range.
    let wrapped = hue - floorf(hue)
    let section = Int(wrapped * 6)
    let fraction = wrapped * 6 - Float(section)
    let p = brightness * (1 - saturation)
    let q = brightness * (1 - fraction * saturation)
    let t = brightness * (1 - (1 - fraction) * saturation)
    let rgb: (Float, Float, Float)
    switch section {
    case 0: rgb = (brightness, t, p)
    case 1: rgb = (q, brightness, p)
    case 2: rgb = (p, brightness, t)
    case 3: rgb = (p, q, brightness)
    case 4: rgb = (t, p, brightness)
    case 5: rgb = (brightness, p, q)
    default: rgb = (0, 0, 0)
    }
    return argbColor(alpha: alpha, red: rgb.0, green: rgb.1, blue: rgb.2)
  }

  /// A node's estimated width or height, memoised in `estimates`.
  ///
  /// The estimate is a pure function of the node, the dimension, `available` (fixed per dimension)
  /// and `values`, so a caller may keep `estimates` for as long as `values` does not change.
  private func estimatedDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    let key = NativeSwiftEstimateKey(node: ObjectIdentifier(node), type: type)
    if let cached = estimates[key] { return cached }
    let estimate = uncachedEstimatedDimension(
      of: node, type: type, available: available, values: values, estimates: &estimates)
    estimates[key] = estimate
    return estimate
  }

  private func uncachedEstimatedDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    // Measurement runs before the final resolution pass and must not throw: an unresolvable field
    // reads as zero here and is rejected properly by `resolvedFloat` when the snapshot is built.
    func float(_ word: UInt32) -> Float {
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    let dimensionType = type == NativeSwiftComponentValueType.width ? node.widthType : node.heightType
    let dimensionWord = type == NativeSwiftComponentValueType.width ? node.widthWord : node.heightWord
    let dimensionValue = float(dimensionWord)
    if dimensionType == NativeSwiftDimensionType.exact || dimensionType == NativeSwiftDimensionType.exactDp {
      return max(dimensionValue, 0)
    }
    if NativeSwiftDimensionType.isFill(dimensionType) {
      // A bare fill writes the canonical NaN, which `float` would resolve to 0; the reference
      // reads it as a fraction of 1.
      let fraction = dimensionWord == Float.nan.bitPattern ? 1 : max(dimensionValue, 0)
      return ancestorDimension(
        of: node, type: type, available: available, values: values, estimates: &estimates)
        * fraction
    }
    // A fill child contributes nothing to a wrapping parent's intrinsic size: the parent decides
    // the child's size, not the other way round. Including one used to make a wrap box that
    // contains a fill canvas measure the whole document, because the fill's own estimate resolved
    // to `available`.
    let children = flattenedChildren(of: node, values: values).filter {
      !NativeSwiftDimensionType.isFill(
        type == NativeSwiftComponentValueType.width ? $0.widthType : $0.heightType)
    }
    var childDimensions: [Float] = []
    childDimensions.reserveCapacity(children.count)
    for child in children {
      childDimensions.append(
        estimatedDimension(
          of: child, type: type, available: available, values: values, estimates: &estimates))
    }
    let intrinsic: Float
    if let text = node.text {
      if type == NativeSwiftComponentValueType.width {
        intrinsic = Float(texts[text.textID]?.count ?? 0) * float(text.sizeWord) * 0.6
      } else {
        intrinsic = float(text.sizeWord) * 1.2
      }
    } else if type == NativeSwiftComponentValueType.width {
      intrinsic = node.kind == .row ? childDimensions.reduce(0, +) : childDimensions.max() ?? 0
    } else {
      intrinsic =
        node.kind == .column
        ? childDimensions.reduce(0, +)
          + float(node.spacingWord) * Float(max(childDimensions.count - 1, 0))
        : childDimensions.max() ?? 0
    }
    let padding =
      type == NativeSwiftComponentValueType.width
      ? float(node.paddingWords.left) + float(node.paddingWords.right)
      : float(node.paddingWords.top) + float(node.paddingWords.bottom)
    let minimum = type == NativeSwiftComponentValueType.height ? float(node.minimumHeightWord) : 0
    return max(intrinsic + padding, minimum)
  }

  /// The size a fill resolves to: the nearest ancestor that has one, not the document.
  ///
  /// A fill's size is its parent's, so a chain of transparent wrappers and fills has to be walked
  /// up until something determinate is found. Returning `available` at the first fill is what made
  /// an icon inside a 52-unit button measure the 454-unit canvas; the reference measures the
  /// component the layout actually gave it. Falls back to the document when no ancestor decides.
  private func ancestorDimension(
    of node: ParsedNode, type: Int, available: Float, values: [Int: Float],
    estimates: inout [NativeSwiftEstimateKey: Float]
  ) -> Float {
    func float(_ word: UInt32) -> Float {
      let value = NativeSwiftFloatExpression.resolve(word, values: values)
      return value.isFinite ? value : 0
    }
    var current = node.parent
    var depth = 0
    while let candidate = current, depth < 64 {
      let dimensionType =
        type == NativeSwiftComponentValueType.width ? candidate.widthType : candidate.heightType
      let dimensionValue = float(
        type == NativeSwiftComponentValueType.width ? candidate.widthWord : candidate.heightWord)
      if dimensionType == NativeSwiftDimensionType.exact || dimensionType == NativeSwiftDimensionType.exactDp {
        return max(dimensionValue, 0)
      }
      if !NativeSwiftDimensionType.isFill(dimensionType) {
        let intrinsic = estimatedDimension(
          of: candidate, type: type, available: available, values: values,
          estimates: &estimates)
        if intrinsic > 0 { return intrinsic }
      }
      current = candidate.parent
      depth += 1
    }
    return available
  }


  /// Flattens a bare content wrapper into its parent for measurement.
  ///
  /// The padding test runs on resolved values, not on words: a wrapper whose padding is computed
  /// and comes out zero is just as bare as one that says `0`, and comparing the encoded words
  /// would keep it — and so measure a row's grandchildren as one child's maximum rather than
  /// their sum.
  private func flattenedChildren(of node: ParsedNode, values: [Int: Float]) -> [ParsedNode] {
    func isZero(_ word: UInt32) -> Bool {
      NativeSwiftFloatExpression.resolve(word, values: values) == 0
    }
    return node.children.flatMap { child in
      if child.kind == .content, child.widthType == NativeSwiftDimensionType.wrap, child.heightType == NativeSwiftDimensionType.wrap,
        isZero(child.paddingWords.left), isZero(child.paddingWords.top),
        isZero(child.paddingWords.right), isZero(child.paddingWords.bottom)
      {
        return flattenedChildren(of: child, values: values)
      }
      return [child]
    }
  }
}

/// Memo key for `estimatedDimension`: one parsed node's width or height estimate.
struct NativeSwiftEstimateKey: Hashable {
  let node: ObjectIdentifier
  let type: Int
}

/// One expression of a pass that runs the integer and float expressions together in wire order.
private enum WireOrderedExpression {
  /// An integer expression, by id.
  case integer(Int)
  /// A float expression, by its index in the document's expressions.
  case float(Int)
}
