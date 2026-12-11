import Foundation

/// Retained document state with synchronous, internally serialized access across tasks.
///
/// The `NativeSwiftDocumentSession+*.swift` extensions read members that are internal only because
/// `private` stops at the file; every access to them holds `stateLock` (public entry points).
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
  /// Current text by id; each resolution resets it to the document's plus `textOverrides`
  /// (`RcPlayerState.beginFrame`). Written only in this file: the initialisers and `writeText`.
  private(set) var texts: [Int: String]
  /// Texts set by a write, re-applied on every resolution (`RcPlayerState.textOverrides`).
  /// Written only through `overrideText(textID:text:)` and given back by `WalkState`.
  private(set) var textOverrides: [Int: String] = [:]
  /// Ids `writeText` changed since the last `beginFrame`, the only ones it must restore.
  private var textIDsWrittenSinceFrameStart: Set<Int> = []
  /// Current float value by id (`RcPlayerState.floats`), written through `storeFloat`/`setInteger`
  /// and directly by the open seed, `loadSystem`, a named write, a time attribute's clear and
  /// `loadLayoutFloats`.
  // Exclusivity checks off (the lock serialises access; they cost ~10%): never pass it `inout`.
  @exclusivity(unchecked) var floats: [Int: Float]
  /// Current integer value by id (`RcPlayerState.integers`).
  @exclusivity(unchecked) var integers: [Int: Int]
  /// Ids whose float expression stops running after an action write (`overriddenFloats`).
  var overriddenFloats: Set<Int> = []
  /// Ids whose integer expression stops running after an action write (`overriddenIntegers`).
  var overriddenIntegers: Set<Int> = []
  /// System ids the player no longer loads (`RcPlayerState.claimedSystemIds`).
  var claimedSystemIDs: Set<Int>
  /// System ids the document itself claims; clearing a named value keeps these claimed.
  let documentClaimedSystemIDs: Set<Int>
  /// Ids whose float a host or an action wrote, reported by `writtenNamedValues`.
  var writtenFloatIDs: Set<Int> = []
  /// Ids the document declares as a `FloatConstant`.
  let floatConstantIDs: Set<Int>
  /// The longs a host has set by name, over the document's `LongConstant`s.
  var longOverrides: [Int: Int64] = [:]
  /// The float arrays a host has set by name, over the lists the document keeps at those ids.
  var floatArrayOverrides: [Int: [Float]] = [:]
  var hostDensity: Float = 1
  var hostFontScale: Float = 1
  var requestedTheme = NativeSwiftTheme.unspecified
  /// Current colour by id (`RcPlayerState.colors`).
  var colors: [Int: UInt32]
  /// Numeric values as the document opened; `clearNamedValue` restores them.
  let recordedFloats: [Int: Float]
  let recordedIntegers: [Int: Int]
  /// Colour ids a host set by name; document writes skip them (`RcPlayerState.colorOverrides`).
  var hostSetColors: Set<Int> = []
  /// Integer and text ids a host or action wrote, as opposed to ones only computations fill.
  var writtenIntegerAndTextIDs: Set<Int> = []
  /// The text ids holding a host's string (set by name or by a custom component) and not since
  /// overwritten by a document action or cleared; their values are the snapshot's `hostStrings`.
  var hostTextIDs: Set<Int> = []
  /// Wall clock of the last resolution, read by animations and time attributes.
  var frameWallClock: NativeSwiftWallClock?
  /// Time of the last resolution, read by animations and time attributes.
  var frameTimeSeconds: TimeInterval = 0
  /// Time of the last finished resolution; nil before the first or while one runs.
  var resolvedFrameTime: TimeInterval?
  /// What the last `publishComponentValues` gave each of `document.componentValues`, by index; nil
  /// before the first.
  var publishedComponentValues: [Float?]
  /// The frame the host shows; only `publish` sets it.
  var acceptedFrame: AcceptedFrame?
  /// Each `MatrixExpression` step's 4x4 value, as the last walk evaluated it (Kotlin
  /// `matrixValues`).
  var matrixValues: [Int: [Float]]
  /// Each `PaintData` step's paint as the frame's paint walk fixed it (AndroidX `mOutArray`).
  var framePaints: [Result<ParsedPaint, any Error>?]
  /// Each draw step's command as the frame's paint walk resolved it at its wire position.
  var frameDraws: [Result<NativeSwiftDrawCommandSnapshot, any Error>?]
  var floatAnimationRuntimes: [Int: NativeSwiftFloatAnimationRuntime] = [:]
  var particleSystems: [Int: NativeSwiftParticleSystemRuntime] = [:]
  /// AndroidX's per-impulse "first frame in the window" bit, and each impulse's phase at the frame
  /// last advanced to.
  private var impulseInitialPass: [Int: Bool] = [:]
  var impulsePhases: [Int: NativeSwiftImpulsePhase] = [:]
  private var lastImpulseFrameTime: TimeInterval?
  var lastParticleFrameTime: TimeInterval?
  /// Whether a particle comparison's condition passed on the frame last advanced to: the reference
  /// asks for another frame then, and only then, where a loop always asks.
  var particleCompareFired = false
  /// The `RUN_ACTION` state of the frame walk or paint pass running now; nil outside one, where
  /// `RUN_ACTION` does not run.
  var frameActions: FrameActions?
  /// The effects of the last accepted frame, until `takeFrameEffects`.
  var pendingFrameEffects: [NativeSwiftEvent] = []
  /// The instant this session was first painted at, on the clock its frames are resolved against;
  /// what a marquee times itself from. Latched by the first snapshot unless a host pinned it.
  private var firstPaintSeconds: TimeInterval?
  // A host may request another frame for a document that has no clock-driven state. Preserve the
  // public value snapshot while sharing its copy-on-write storage instead of re-resolving the
  // complete parsed tree each time. Measurements remain part of the cache key because they are the
  // deliberate second pass of the layout contract.
  var staticSnapshotCache: StaticSnapshotCache?
  /// Whether the last frame's walks left a value other than they found, which only a document
  /// that `readsALaterWrite` can do: its snapshot is reused once a walk changes nothing.
  var lastWalkMovedAValue = false
  private var componentPaintSnapshotVersion: UInt64 = 0
  /// The custom visibility animations playing, by component.
  var visibilityTracker = NativeSwiftVisibilityTracker()
  /// The scrolls settling after a release; under `stateLock`, like all the session's state.
  var scrollSettles = NativeSwiftSettlingScrolls()

  private init(document: ParsedDocument) {
    self.document = document
    namedVariableDeclarations = NativeSwiftNamedVariableDeclarations(
      variables: document.namedVariables)
    texts = document.texts
    colors = document.colors
    publishedComponentValues = Array(repeating: nil, count: document.componentValues.count)
    framePaints = Array(repeating: nil, count: document.paintDataStepCount)
    frameDraws = Array(repeating: nil, count: document.drawStepCount)
    matrixValues = document.loadedMatrixValues
    let (floats, integers) = Self.initialNumericViews(of: document)
    (self.floats, self.integers) = (floats, integers)
    (recordedFloats, recordedIntegers) = (floats, integers)
    floatConstantIDs = Set(
      document.numericConstants.compactMap {
        if case .float(let constantID, _) = $0 { constantID } else { nil }
      })
    let claimed = Self.systemIDsClaimed(by: document)
    (claimedSystemIDs, documentClaimedSystemIDs) = (claimed, claimed)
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

  /// A session with `other`'s state and no frame effects; a paint pass, which never advances
  /// particles, shares them unless `detachingParticles`.
  init(copying other: NativeSwiftDocumentSession, detachingParticles: Bool = true) {
    document = other.document
    namedVariableDeclarations = other.namedVariableDeclarations
    documentClaimedSystemIDs = other.documentClaimedSystemIDs
    floatConstantIDs = other.floatConstantIDs
    recordedFloats = other.recordedFloats
    recordedIntegers = other.recordedIntegers
    (texts, floats, integers, colors) = (other.texts, other.floats, other.integers, other.colors)
    claimedSystemIDs = other.claimedSystemIDs
    publishedComponentValues = other.publishedComponentValues
    matrixValues = other.matrixValues
    (framePaints, frameDraws) = (other.framePaints, other.frameDraws)
    takeState(of: other)
    floatAnimationRuntimes = floatAnimationRuntimes.mapValues { $0.detachedCopy() }
    if detachingParticles { particleSystems = particleSystems.mapValues { $0.detachedCopy() } }
  }

  /// Gives this session `other`'s mutable state, sharing its runtimes; not its frame effects.
  private func takeState(of other: NativeSwiftDocumentSession) {
    texts = other.texts
    textOverrides = other.textOverrides
    textIDsWrittenSinceFrameStart = other.textIDsWrittenSinceFrameStart
    floats = other.floats
    integers = other.integers
    overriddenFloats = other.overriddenFloats
    overriddenIntegers = other.overriddenIntegers
    claimedSystemIDs = other.claimedSystemIDs
    writtenFloatIDs = other.writtenFloatIDs
    longOverrides = other.longOverrides
    floatArrayOverrides = other.floatArrayOverrides
    colors = other.colors
    hostSetColors = other.hostSetColors
    writtenIntegerAndTextIDs = other.writtenIntegerAndTextIDs
    hostTextIDs = other.hostTextIDs
    frameWallClock = other.frameWallClock
    frameTimeSeconds = other.frameTimeSeconds
    resolvedFrameTime = other.resolvedFrameTime
    publishedComponentValues = other.publishedComponentValues
    acceptedFrame = other.acceptedFrame
    matrixValues = other.matrixValues
    framePaints = other.framePaints
    frameDraws = other.frameDraws
    hostDensity = other.hostDensity
    hostFontScale = other.hostFontScale
    floatAnimationRuntimes = other.floatAnimationRuntimes
    particleSystems = other.particleSystems
    impulseInitialPass = other.impulseInitialPass
    requestedTheme = other.requestedTheme
    impulsePhases = other.impulsePhases
    lastImpulseFrameTime = other.lastImpulseFrameTime
    lastParticleFrameTime = other.lastParticleFrameTime
    particleCompareFired = other.particleCompareFired
    firstPaintSeconds = other.firstPaintSeconds
    staticSnapshotCache = other.staticSnapshotCache
    lastWalkMovedAValue = other.lastWalkMovedAValue
    componentPaintSnapshotVersion = other.componentPaintSnapshotVersion
    visibilityTracker = other.visibilityTracker
    scrollSettles = other.scrollSettles
  }

  /// Makes `candidate`'s state the session's and `frame` the frame its paints and repeats read,
  /// with the frame's effects: the one place a frame is accepted, once its snapshot succeeded.
  private func publish(_ frame: AcceptedFrame, of candidate: NativeSwiftDocumentSession) {
    takeState(of: candidate)
    acceptedFrame = frame
    if let effects = frame.effects { pendingFrameEffects = effects }
  }

  /// Resolves `resolve` on a copy of the session and, unless it throws, takes the copy's state.
  func resolveOnACopy(_ resolve: (NativeSwiftDocumentSession) throws -> Void) rethrows {
    let copy = NativeSwiftDocumentSession(copying: self)
    try resolve(copy)
    takeState(of: copy)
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
    // Published now (`RcPlayerState.setHostDensity`) so input before the next frame sees it.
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
  /// Unspecified resolves `ColorTheme` as light, matching the reference JVM lane. `THEME`-scoped
  /// operations are not filtered yet. Takes effect at the next resolution.
  public func setRequestedTheme(_ theme: Int) {
    stateLock.lock()
    defer { stateLock.unlock() }
    requestedTheme = theme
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
    if loadLayoutFloats(scrollExtentWrites { measuredComponents[$0]?.scroll }) {
      invalidateResolution()
    }
    if advanceScrollSettles(to: timeSeconds) {
      invalidateResolution()
    }
    if canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock),
      let cached = staticSnapshotCache, cached.measuredComponents == measuredComponents
    {
      return cached.snapshot
    }
    if let accepted = acceptedFrame,
      resolvesAgain(
        accepted, timeSeconds: timeSeconds, wallClock: wallClock,
        measuredComponents: measuredComponents)
    {
      return accepted.snapshot
    }
    // A frame resolves on a candidate copy, so a throw leaves the session as it was.
    let candidate = NativeSwiftDocumentSession(copying: self)
    let frame = try candidate.acceptableFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents)
    publish(frame, of: candidate)
    if canReuseStaticSnapshot(timeSeconds: timeSeconds, wallClock: wallClock) {
      staticSnapshotCache = StaticSnapshotCache(
        measuredComponents: measuredComponents, snapshot: frame.snapshot)
    }
    return frame.snapshot
  }

  /// Whether a snapshot would resolve `accepted` again: a refinement at its instant and clock
  /// giving every binding the size it had, with nothing changed since the frame ended.
  private func resolvesAgain(
    _ accepted: AcceptedFrame, timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) -> Bool {
    guard accepted.timeSeconds == timeSeconds, accepted.wallClock == wallClock else { return false }

    let keepsEverySize = document.componentValues.allSatisfy { binding in
      Self.measuredSize(of: binding, in: measuredComponents)?.bitPattern
        == Self.measuredSize(of: binding, in: accepted.measuredComponents)?.bitPattern
    }
    return keepsEverySize && WalkState(of: self).holdsTheSame(as: accepted.end)
  }

  /// This session's frame at `timeSeconds`, resolved, with its impulses, effects and snapshot.
  private func acceptableFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) throws -> AcceptedFrame {
    let frame = try resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
      pass: .frame)
    advanceImpulses(values: floats, timeSeconds: timeSeconds)
    var effects = frame.runActionEffects
    if effects != nil, !document.frameEffects.isEmpty {
      effects? += try execute(
        document.frameEffects.filter { impulseAllows($0.impulseGate) }.map(\.action))
    }
    let snapshot = try builtSnapshot(timeSeconds: timeSeconds, wallClock: wallClock)
    return AcceptedFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, start: frame.start, end: WalkState(of: self),
      measuredComponents: measuredComponents, publishedComponentValues: publishedComponentValues,
      particleValues: particleVariableValues(), impulsePhases: impulsePhases, effects: effects,
      snapshot: snapshot)
  }

  /// The public snapshot of the frame resolved at `timeSeconds`.
  private func builtSnapshot(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) throws -> NativeSwiftDocumentSnapshot {
    let values = floats
    let resolvedColors = colors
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
          id: area.id, contentDescription: texts[area.contentDescriptionID],
          left: NativeSwiftFloatExpression.resolve(area.left, values: values),
          top: NativeSwiftFloatExpression.resolve(area.top, values: values),
          right: NativeSwiftFloatExpression.resolve(area.right, values: values),
          bottom: NativeSwiftFloatExpression.resolve(area.bottom, values: values),
          metadata: texts[area.metadataID])
      },
      needsContinuousFrames: document.needsContinuousFrames || document.hasParticleLoop
        || particleCompareFired || visibilityTracker.hasActiveTransition || scrollSettles.isSettling
        || floatAnimationRuntimes.contains {
          !overriddenFloats.contains($0.key) && $0.value.isAnimating(at: Float(timeSeconds))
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
      conformanceConditionalTraces: document.conditionalTraces,
      hostStrings: hostTextIDs.compactMap { texts[$0] },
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
    let shownValuesMove = shownValues.contains {
      accepted.end.float(at: $0.valueID)?.bitPattern != $0.size.bitPattern
    }
    guard shownValuesMove else { return [:] }

    let pass = paintPass(of: accepted, showing: shownValues)
    var result: [Int: [NativeSwiftDrawCommandSnapshot]] = [:]
    result.reserveCapacity(plan.nodes.count)
    for node in plan.nodes {
      result[node.componentID] = try pass.resolvedPaintCommands(
        of: node, values: pass.floats, colors: pass.colors, movingFrameDraws: true)
    }
    return result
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

extension NativeSwiftDocumentSession {
  /// Every write to `texts`: records `textID` so `beginFrame` restores it; nil removes the text.
  func writeText(textID: Int, text: String?) {
    texts[textID] = text
    textIDsWrittenSinceFrameStart.insert(textID)
  }

  /// Every write to `textOverrides`: `text` is re-applied on every resolution; nil drops the
  /// override and gives back the document's text.
  func overrideText(textID: Int, text: String?) {
    textOverrides[textID] = text
    writeText(textID: textID, text: text ?? document.texts[textID])
  }

  /// The variables a layout's scroll measurements change: `NativeSwiftScrollExtents.writes`.
  private func scrollExtentWrites(
    _ measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?
  ) -> [Int: Float] {
    guard !document.scrollsWithExtents.isEmpty else { return [:] }
    // A host or action write holds over the layout's value, as AndroidX `overrideFloat` does.
    return NativeSwiftScrollExtents.writes(
      of: document.scrollsWithExtents, measurement: measurement, currentFloats: floats,
      overriddenIDs: writtenFloatIDs)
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
    invalidateResolution()
    return true
  }

  /// A touch down on a scroll (`TouchExpression.touchDown`): its settle stops where a frame at
  /// `timeSeconds` would show it, and other scrolls keep settling.
  ///
  /// - Returns: the position the settle stopped at, or nil when the scroll was not settling.
  @discardableResult
  public func catchScroll(componentID: Int, timeSeconds: TimeInterval) -> Float? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard timeSeconds.isFinite,
      let positionID = document.nodes[componentID]?.scrollTouchExpression?.positionID,
      let caughtPosition = scrollSettles.catchSettle(
        of: positionID, at: timeSeconds, resolveRangeBound: valueWithoutFrame)
    else { return nil }

    writeFloatViews(variableID: positionID, value: caughtPosition)
    invalidateResolution()
    return caughtPosition
  }

  /// A release of a scroll that stops on even notches (`TouchExpression.touchUp`): from the next
  /// frame it settles on a notch along AndroidX's curve, and snapshots ask for frames until then.
  ///
  /// - Parameters:
  ///   - sample: where the finger let go and its velocity, in document units per second.
  ///   - measurement: the host's current layout of the scroll, so the notches span the current
  ///     content; nil keeps the loaded extents. It is loaded for any scroll on even notches.
  ///   - timeSeconds: the release instant on the frame clock, where the settle starts.
  ///   - wallClock: the clock the host's frames resolve with, for an expression that reads it.
  /// - Returns: whether the scroll settles; false leaves the release to the caller.
  /// - Throws: ``NativeSwiftCoreError`` when the document's frame cannot be resolved.
  public func releaseScroll(
    componentID: Int, sample: NativeSwiftPointerSample,
    measurement: NativeSwiftScrollMeasurement?, timeSeconds: TimeInterval,
    wallClock: NativeSwiftWallClock? = nil
  ) throws -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let touchExpression = document.nodes[componentID]?.scrollTouchExpression,
      touchExpression.settlesOnEvenNotches, timeSeconds.isFinite
    else { return false }

    // A release ends the scroll's earlier settle even when it starts none, as `touchDown` would.
    scrollSettles.end(of: touchExpression.positionID)
    let layoutWrites = scrollExtentWrites { $0 == componentID ? measurement : nil }
    if loadLayoutFloats(layoutWrites) { invalidateResolution() }
    // The release reads variables, not animations: advancing those here would run them twice. It
    // walks a copy, so a counter steps only in frames.
    let walk = NativeSwiftDocumentSession(copying: self)
    try walk.resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock,
      measuredComponents: acceptedFrame?.measuredComponents ?? [:], resolveAnimatedValues: false)
    let settle = touchExpression.settle(releasedWith: sample, values: walk.floats, at: timeSeconds)
    guard let settle else { return false }

    scrollSettles.start(settle: settle, of: touchExpression.positionID)
    invalidateResolution()
    return true
  }

  /// Moves every settling scroll to where its curve is at `timeSeconds` (`TouchExpression.apply`).
  /// Returns whether any position was written.
  private func advanceScrollSettles(to timeSeconds: TimeInterval) -> Bool {
    guard scrollSettles.isSettling, timeSeconds.isFinite else { return false }

    let positions = scrollSettles.advance(to: timeSeconds, resolveRangeBound: valueWithoutFrame)
    for (positionID, position) in positions {
      writeFloatViews(variableID: positionID, value: position)
    }
    return true
  }

  /// An unresolved float's value from the session's variables alone: a constant, or the variable
  /// it names; nil for an expression's output. Other frame-computed ids read their loaded value.
  private func valueWithoutFrame(of unresolved: UInt32) -> Float? {
    switch NativeSwiftFloatExpression.referenceID(unresolved) {
    case .some(let variableID)
    where overriddenFloats.contains(variableID) || writtenFloatIDs.contains(variableID):
      floats[variableID]
    case .some(let variableID) where document.floatExpressions[variableID] != nil: nil
    case .some(let variableID): floats[variableID]
    case .none: Float(bitPattern: unresolved)
    }
  }

  /// `beginFrame`'s text reset: each id written since the last frame gets back its override, else
  /// the document's text. The first write copies the whole table while a detached copy, retained
  /// probe values or a snapshot's `NativeSwiftVisibilityFunction.texts` still shares it.
  func restoreTextsWrittenSinceFrameStart() {
    for writtenTextID in textIDsWrittenSinceFrameStart {
      texts[writtenTextID] = textOverrides[writtenTextID] ?? document.texts[writtenTextID]
    }
    textIDsWrittenSinceFrameStart.removeAll(keepingCapacity: true)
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
