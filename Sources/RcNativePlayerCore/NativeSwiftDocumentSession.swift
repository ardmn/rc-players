import Foundation

/// Retained document state with synchronous, internally serialized access across tasks.
public final class NativeSwiftDocumentSession: @unchecked Sendable {
  struct StaticSnapshotCache {
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    let snapshot: NativeSwiftDocumentSnapshot
  }

  // Preserve the synchronous API while serializing its mutable session and snapshot cache. A
  // recursive lock is required because click() forwards to gesture().
  let stateLock = NSRecursiveLock()
  let document: ParsedDocument
  /// What a host may write by name. Immutable, like `document`, so it needs no lock.
  public let namedVariableDeclarations: NativeSwiftNamedVariableDeclarations
  /// Every text, live: the document's, then what the frame's text operations computed and what a
  /// write set. Each resolution starts it again from the document's and `textOverrides`
  /// (`RcPlayerState.beginFrame`).
  var texts: [Int: String]
  /// The texts a write set — a host's, a document action's, a custom component's — which every
  /// resolution puts back over the document's (`RcPlayerState.textOverrides`).
  var textOverrides: [Int: String] = [:]
  /// The float view of every numeric value, live (`RcPlayerState.floats`). Value writes go through
  /// `storeFloat`, `setFloat` or `setInteger` so the integer view moves with it; after
  /// construction only a system load, a carried value and a time attribute's clear write the views.
  ///
  /// Exclusivity checks are off for this and `integers`: `stateLock` already serialises access, and
  /// the check cost about a tenth of a resolution at 5000 values (`scenarios.resolutionCost`). So
  /// never pass either `inout` across a call that reads it.
  @exclusivity(unchecked) var floats: [Int: Float]
  /// The integer view of every numeric value, live (`RcPlayerState.integers`).
  @exclusivity(unchecked) var integers: [Int: Int]
  /// The ids a document action wrote a float to (`RcPlayerState.overriddenFloats`): a float
  /// expression at one of them no longer runs, so the action's value stays.
  var overriddenFloats: Set<Int> = []
  /// The ids a document action wrote an integer to (`RcPlayerState.overriddenIntegers`): an integer
  /// expression at one of them no longer runs.
  var overriddenIntegers: Set<Int> = []
  /// The system ids (`NativeSwiftSystemVariables.allIDs`) the player no longer loads: the ones the
  /// document declares a value at, and any a float write or a host's named write reached
  /// (`RcPlayerState.claimedSystemIds`).
  var claimedSystemIDs: Set<Int>
  /// The claims the document made itself, which clearing a host's named value leaves standing.
  let documentClaimedSystemIDs: Set<Int>
  /// The ids whose float a host or a document action wrote, so `writtenNamedValues` can carry it.
  var writtenFloatIDs: Set<Int> = []
  /// The ids whose float the document declares as a `FloatConstant`: an action's integer write
  /// there is carried as the float variable's value (`writtenNamedValues`).
  let floatConstantIDs: Set<Int>
  /// The longs a host has set by name, over the document's `LongConstant`s.
  var longOverrides: [Int: Int64] = [:]
  /// The float arrays a host has set by name, over the lists the document keeps at those ids.
  var floatArrayOverrides: [Int: [Float]] = [:]
  var hostDensity: Float = 1
  var hostFontScale: Float = 1
  var requestedTheme = NativeSwiftTheme.unspecified
  /// Every colour, live (`RcPlayerState.colors`): the document's constants, then what its colour
  /// expressions and themed colours wrote, and a host's named writes.
  var colors: [Int: UInt32]
  /// Both numeric views as the document loaded them when it opened (`seededNumericViews`): what
  /// `clearNamedValue` restores a float or integer variable to.
  let recordedFloats: [Int: Float]
  let recordedIntegers: [Int: Int]
  /// The colours a host has set by name, which the document's own writes leave alone
  /// (`RcPlayerState.colorOverrides`).
  var hostSetColors: Set<Int> = []
  /// The integer and text slots a write has reached since the session opened — the host's, or one
  /// of the document's own actions — as opposed to ones only the document's computations fill (a
  /// text operation's output, an integer expression). A float write is in `writtenFloatIDs`.
  var writtenIntegerAndTextIDs: Set<Int> = []
  /// The wall clock the last resolution ran at, which a float expression's animation (an action's
  /// included) and a time attribute read.
  var frameWallClock: NativeSwiftWallClock?
  /// The instant the last resolution ran at, which an animation and a time attribute read.
  var frameTimeSeconds: TimeInterval = 0
  /// The instant the last resolution that finished ran at, nil before one has (or while one runs);
  /// see `resolveUnlessResolved`.
  var resolvedFrameTime: TimeInterval?
  /// What the host last measured its bound components at, which a probe resolves against rather
  /// than this core's estimate.
  var lastMeasuredComponents: [Int: NativeSwiftMeasuredSize] = [:]
  var floatAnimationRuntimes: [Int: NativeSwiftFloatAnimationRuntime] = [:]
  var particleSystems: [Int: NativeSwiftParticleSystemRuntime] = [:]
  /// AndroidX's per-impulse "first frame in the window" bit, and each impulse's phase at the frame
  /// last advanced to.
  private var impulseInitialPass: [Int: Bool] = [:]
  private var impulsePhases: [Int: NativeSwiftImpulsePhase] = [:]
  private var lastImpulseFrameTime: TimeInterval?
  var lastParticleFrameTime: TimeInterval?
  /// Whether a particle comparison's condition passed on the frame last advanced to: the reference
  /// asks for another frame then, and only then, where a loop always asks.
  var particleCompareFired = false
  /// The frame instant `RUN_ACTION` bodies last ran at, so that resolving one frame twice (a
  /// snapshot and a probe) runs them once.
  var lastRunActionFrameTime: TimeInterval?
  private var lastFrameEffectsTime: TimeInterval?
  var pendingFrameEffects: [NativeSwiftEvent] = []
  /// The instant this session was first painted at, on the clock its frames are resolved against;
  /// what a marquee times itself from. Latched by the first snapshot unless a host pinned it.
  private var firstPaintSeconds: TimeInterval?
  // A host may request another frame for a document that has no clock-driven state. Preserve the
  // public value snapshot while sharing its copy-on-write storage instead of re-resolving the
  // complete parsed tree each time. Measurements remain part of the cache key because they are the
  // deliberate second pass of the layout contract.
  var staticSnapshotCache: StaticSnapshotCache?
  /// The custom visibility animations playing, by component.
  var visibilityTracker = NativeSwiftVisibilityTracker()

  private init(document: ParsedDocument) {
    self.document = document
    namedVariableDeclarations = NativeSwiftNamedVariableDeclarations(
      variables: document.namedVariables)
    texts = document.texts
    colors = document.colors
    let (floats, integers) = Self.initialNumericViews(of: document)
    (self.floats, self.integers) = (floats, integers)
    (recordedFloats, recordedIntegers) = (floats, integers)
    floatConstantIDs = Set(
      document.numericConstants.compactMap {
        if case .float(let id, _) = $0 { id } else { nil }
      })
    let claimed = Self.systemIDsClaimed(by: document)
    (claimedSystemIDs, documentClaimedSystemIDs) = (claimed, claimed)
    // As `RcPlayerState`'s init: input before the first frame reads the clock and density, not 0.
    beginFrame(timeSeconds: 0, wallClock: nil)
  }

  /// Both numeric views as the session opens: the seeded constants, room for every id a
  /// resolution writes, and 0 at each component value nothing declared (`RcPlayerState`'s init).
  private static func initialNumericViews(of document: ParsedDocument) -> ([Int: Float], [Int: Int])
  {
    var (floats, integers) = seededNumericViews(of: document)
    let capacity =
      floats.count + document.resolutionSteps.count + document.componentValues.count
      + NativeSwiftSystemVariables.allIDs.count
    floats.reserveCapacity(capacity)
    integers.reserveCapacity(capacity)
    for binding in document.componentValues where floats[binding.valueID] == nil {
      floats[binding.valueID] = 0
      integers[binding.valueID] = 0
    }
    return (floats, integers)
  }

  /// The system ids the document declares a value at, which the player then never loads
  /// (`rcClaimedSystemIdsOf`). One pass over the declarations, hashing only the system ids.
  private static func systemIDsClaimed(by document: ParsedDocument) -> Set<Int> {
    let isSystem = NativeSwiftSystemVariables.isSystem
    let constantIDs = document.numericConstants.lazy.map(\.id)
    let componentValueIDs = document.componentValues.lazy.map(\.valueID)
    // A `FloatConstant` that names another value, which the decoder runs as an expression.
    let referencingConstantIDs = document.expressions.lazy
      .filter { $0.opcode == NativeSwiftWireOpcode.dataFloat }.map(\.id)
    return Set(constantIDs.filter(isSystem))
      .union(componentValueIDs.filter(isSystem))
      .union(referencingConstantIDs.filter(isSystem))
  }

  /// The document's own floats and integers, loaded as `RcSeedValues.load` loads them: constants in
  /// wire order, a float publishing both views (the integer truncated), an integer replacing both
  /// unless the id already holds that integer. What an expression, lookup or image attribute
  /// computes is not here: the first resolution writes it.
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
    textOverrides = other.textOverrides
    floats = other.floats
    integers = other.integers
    overriddenFloats = other.overriddenFloats
    overriddenIntegers = other.overriddenIntegers
    claimedSystemIDs = other.claimedSystemIDs
    documentClaimedSystemIDs = other.documentClaimedSystemIDs
    writtenFloatIDs = other.writtenFloatIDs
    floatConstantIDs = other.floatConstantIDs
    longOverrides = other.longOverrides
    floatArrayOverrides = other.floatArrayOverrides
    colors = other.colors
    recordedFloats = other.recordedFloats
    recordedIntegers = other.recordedIntegers
    hostSetColors = other.hostSetColors
    writtenIntegerAndTextIDs = other.writtenIntegerAndTextIDs
    frameWallClock = other.frameWallClock
    frameTimeSeconds = other.frameTimeSeconds
    resolvedFrameTime = other.resolvedFrameTime
    lastMeasuredComponents = other.lastMeasuredComponents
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
    // Published now, not at the next resolution, as `RcPlayerState.setHostDensity` does: input that
    // arrives before the next frame reads the density the host just reported.
    loadHostDensity()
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

  /// The theme the host is showing: `NativeSwiftTheme.dark`, `.light` or `.unspecified`.
  ///
  /// A `ColorTheme` resolves to its dark fallback under a dark theme and to its light one
  /// otherwise. Unspecified stays light rather than following the TypeScript reference's dark,
  /// because light is what the reference JVM lane renders for a player with no theme (see the
  /// `ColorTheme` decode). Operations a `THEME` marker scopes are not filtered by it yet. It
  /// lands at the next resolution, whose `ColorTheme` steps write the chosen fallbacks.
  public func setRequestedTheme(_ theme: Int) {
    stateLock.lock()
    defer { stateLock.unlock() }
    requestedTheme = theme
    invalidateResolution()
  }

  /// - Parameter measuredComponents: what the host laid each bound component out at, once it knows.
  ///   A component named here resolves its width and height bindings from the measurement; one that
  ///   is absent falls back to this core's own estimate, which is what every caller got before this
  ///   parameter existed. Pass nothing on the first pass -- there is nothing to measure yet.
  /// - Parameter wallClock: the host's absolute time, for a document that reads a calendar or
  ///   time-of-day variable. Omitted, those variables are left unset and the elapsed clock is the
  ///   only one a document can animate off.
  public func snapshot(
    timeSeconds: TimeInterval = 0, wallClock: NativeSwiftWallClock? = nil,
    measuredComponents: [Int: NativeSwiftMeasuredSize] = [:]
  ) throws -> NativeSwiftDocumentSnapshot {
    stateLock.lock()
    defer { stateLock.unlock() }
    if canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock),
      let cached = staticSnapshotCache, cached.measuredComponents == measuredComponents
    {
      return cached.snapshot
    }
    lastMeasuredComponents = measuredComponents
    try resolveFrameAndRunDocument(timeSeconds: timeSeconds, wallClock: wallClock)
    advanceImpulses(values: floats, timeSeconds: timeSeconds)
    if lastFrameEffectsTime != timeSeconds, !document.frameEffects.isEmpty {
      lastFrameEffectsTime = timeSeconds
      if document.runActions.isEmpty { pendingFrameEffects.removeAll() }
      pendingFrameEffects += try execute(
        document.frameEffects.filter { impulseAllows($0.impulseGate) }.map(\.action))
    }
    let values = floats
    let resolvedColors = colors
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
        || particleCompareFired || visibilityTracker.hasActiveTransition
        || floatAnimationRuntimes.contains {
          !overriddenFloats.contains($0.key) && $0.value.isAnimating(at: Float(timeSeconds))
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
  func impulseAllows(_ gate: ParsedImpulseGate?) -> Bool {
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
    try resolveUnlessResolved(at: timeSeconds)
    advanceParticles(timeSeconds: timeSeconds)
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
    try resolveUnlessResolved(at: timeSeconds)
    advanceParticles(timeSeconds: timeSeconds)
    return document.particleDefinitions.compactMap { particleSystems[$0.id]?.snapshot }
  }
}

/// Memo key for `estimatedDimension`: one parsed node's width or height estimate.
struct NativeSwiftEstimateKey: Hashable {
  let node: ObjectIdentifier
  let type: Int
}

extension Comparable {
  /// The value, or the nearer end of `range` when it lies outside.
  func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}

extension Int {
  /// The index nearest to the value within non-empty `indices`.
  func clamped(to indices: Range<Int>) -> Int {
    precondition(!indices.isEmpty, "no index to clamp to")
    return clamped(to: indices.lowerBound...(indices.upperBound - 1))
  }
}
