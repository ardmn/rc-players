import Foundation

extension NativeSwiftDocumentSession {
  // MARK: - Resolution (`RcPlayerState.beginFrame` + `applyLayoutContentStateOperations`)

  /// What a walk is for, which decides what it does.
  enum WalkKind: Equatable {
    /// A frame: it draws and runs `RUN_ACTION` with its effects.
    case frame
    /// A paint of the accepted frame at the sizes it shows mid-motion, replayed from its start: no
    /// effects, and the animations and particles where the frame left them.
    case paint
    /// A paint of the accepted frame at new measurements, replayed from its start with its
    /// animations where it left them. AndroidX measures before it paints, so the new sizes
    /// retarget the animations reading them (FloatExpression.java:137-143 at eea249910d72).
    case refinement
    /// A conformance probe: a pass that draws, from what the last pass left, but is no frame, so
    /// it runs no `RUN_ACTION`.
    case probe
    /// A host call reading values: it draws nothing; unless `animated`, an animation gives the
    /// value it last eased to.
    case values(animated: Bool)

    var draws: Bool {
      if case .values = self { false } else { true }
    }
    /// Whether `RUN_ACTION` runs, once a walk, from the values before its first run.
    var runsActions: Bool { self == .frame || self == .paint || self == .refinement }
    /// Whether it is a new frame's walk, which produces effects, advances the impulses and takes
    /// the particles' step for a frame.
    var isANewFrame: Bool { self == .frame }
    var advancesParticles: Bool { self == .frame || self == .probe }
    var resolvesAnimatedValues: Bool {
      switch self {
      case .paint: false
      case .values(let animated): animated
      case .frame, .probe, .refinement: true
      }
    }
    /// Whether the live state counts as resolved at the walk's time after it: a refinement, a
    /// paint of the accepted frame, leaves it as the frame's start had it.
    var recordsTheResolution: Bool { resolvesAnimatedValues && self != .refinement }
    /// Whether the measured sizes are stored before the walk: a frame of a document whose
    /// animations follow a size walks at the sizes before the layout's first, as AndroidX paints
    /// before it measures; a refinement measures first.
    func storesTheMeasuredSizesFirst(in document: ParsedDocument) -> Bool {
      self == .refinement || !document.componentValuesRetargetAnAnimation
    }
  }

  /// How a step or an action list runs, which decides what it writes and produces.
  enum CallMode: Equatable {
    /// A host's call between frames (a tap, an event): its writes are the host's, and it produces
    /// effects.
    case hostCall
    /// The wire-order walk of a walk of this kind: its writes go to the walk's state.
    case wireOrder(WalkKind)
    /// The settle walk before a walk of this kind: values only, no effects.
    case settle(WalkKind)

    var resolvesAnimatedValues: Bool {
      switch self {
      case .hostCall: true
      case .wireOrder(let kind), .settle(let kind): kind.resolvesAnimatedValues
      }
    }
    var producesEffects: Bool {
      switch self {
      case .hostCall: true
      case .wireOrder(let kind): kind.isANewFrame
      case .settle: false
      }
    }
    var writesAsHost: Bool { self == .hostCall }
  }

  /// AndroidX `CoreDocument.paint` (eea249910d72 :2403-2489): the settle walk, then every step in
  /// wire order, drawing as it goes. It walks the live state: a caller that must survive a throw
  /// runs it in `computing`.
  @discardableResult
  func resolveFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize], kind: WalkKind
  ) throws -> ResolvedFrame {
    liveState.frameTimeSeconds = timeSeconds
    liveState.frameWallClock = wallClock
    beginFrame(timeSeconds: timeSeconds, wallClock: wallClock)
    if kind.storesTheMeasuredSizesFirst(in: document) { storeMeasuredSizes(measuredComponents) }
    let start = liveState.walk
    let effects = try walkFrame(from: start, measuredComponents: measuredComponents, kind: kind)
    if kind.recordsTheResolution { liveState.recordResolution(at: timeSeconds) }
    return ResolvedFrame(
      start: start, runActionEffects: effects, walkMovedAValue: walkMovedAValue(from: start))
  }

  /// `resolveFrame`'s walk from `start`, again when its component values or particles moved: a
  /// counter steps once a frame.
  /// - Returns: the effects of the walk that counts.
  private func walkFrame(
    from start: WalkState, measuredComponents: [Int: NativeSwiftMeasuredSize], kind: WalkKind
  ) throws -> [FrameEffect] {
    let firstWalkEffects = try walkSettledThenInWireOrder(kind)
    let componentValueMoved =
      !document.componentValues.isEmpty && publishComponentValues(measuredComponents)
    let particlesMoved =
      kind.advancesParticles
      && advanceParticles(timeSeconds: liveState.frameTimeSeconds, byAFrame: kind.isANewFrame)
    return componentValueMoved || particlesMoved
      ? try rewalk(from: start, kind: kind) : firstWalkEffects
  }

  /// Whether the walk from `start` left one of `idsReadFromAWalksStart` other than it found it.
  private func walkMovedAValue(from start: WalkState) -> Bool {
    document.idsReadFromAWalksStart.contains {
      ValuesAtID($0, in: start.tables) != ValuesAtID($0, in: liveState.walk.tables)
    }
  }

  /// The frame's walk again from `start` with the frame's component values and particles; returns
  /// its effects.
  private func rewalk(from start: WalkState, kind: WalkKind) throws -> [FrameEffect] {
    liveState.walk = start.withParticles(particleVariableIDs, from: liveState.walk.tables)
    storePublishedComponentValues()
    return try walkSettledThenInWireOrder(kind)
  }

  /// The variables the particle systems publish to.
  var particleVariableIDs: [Int] { liveState.particleSystems.values.flatMap(\.variableIDs) }

  /// Whether a walk of `kind` settles the forward reads its canvases draw: a walk that draws a
  /// canvas does, a frame or a paint alike; any other walk reads them as the walk before left
  /// them, as Kotlin's single pass does, so a forward read lags alike whether or not it runs again.
  private func settlesForwardReads(in kind: WalkKind) -> Bool {
    kind.draws && document.drawsInCanvases
  }

  /// The settle walk when `kind` settles forward reads, then every step in wire order (canvas reads
  /// when `kind` or the root draws). A settle step that throws keeps its values; a wire-order one
  /// throws.
  /// - Returns: the effects of its `RUN_ACTION` runs, which run only in a walk whose `kind` runs
  ///   them, with the walk's own `FrameActions`.
  @discardableResult
  private func walkSettledThenInWireOrder(_ kind: WalkKind) throws -> [FrameEffect] {
    var frameActions = FrameActions(runActionCount: document.runActions.count, walking: kind)
    // Indices into a local array: a `for in` copies each step, 10% of a 1000-step walk.
    let steps = document.resolutionSteps
    let readsCanvases = kind.draws || document.drawsAtRoot
    if settlesForwardReads(in: kind) {
      applySettleWalk(before: kind, frameActions: &frameActions)
    }
    for index in steps.indices {
      guard readsCanvases || !steps[index].isCanvasRead else { continue }
      try applyStep(steps[index], in: .wireOrder(kind), frameActions: &frameActions)
    }
    return frameActions?.effects ?? []
  }

  /// Stores what the frame's `publishComponentValues` gave each binding.
  private func storePublishedComponentValues() {
    for (binding, published) in zip(document.componentValues, liveState.publishedComponentValues) {
      if let published { storeComponentValue(binding.valueID, published) }
    }
  }

  /// AndroidX's load-time DATA pass (CoreDocument.java:1596-1621@eea249910d72): every step but
  /// paint operations once in wire order. Only a document without a root layout runs it: AndroidX
  /// lays out a layout document's first frame from it alone, as Swift's first walk is.
  func applyDataPass() {
    // Nil: `RUN_ACTION` is a paint operation, which the DATA pass skips.
    var noFrameActions: FrameActions?
    for step in document.resolutionSteps {
      switch step {
      case .draw, .paintData, .imageSize, .colorAttribute, .timeAttribute, .runAction: continue
      default:
        try? applyStep(
          step, in: .wireOrder(.values(animated: false)), frameActions: &noFrameActions)
      }
    }
  }

  /// An event's walk: a walk of values again at the same instant, without `beginFrame`, so no
  /// settle walk and canvas reads only in a document that draws at its root. It runs no
  /// `RUN_ACTION`, as a walk of values has no `FrameActions`.
  func reapplyResolutionSteps() throws {
    try walkSettledThenInWireOrder(.values(animated: true))
  }

  /// Runs `accepted`'s walk again from its start with `shownValues` stored (`RUN_ACTION` once, no
  /// effects), then `paint`; the session's state is given back after. The pass reads the frame's
  /// own state alone: its clock, its animations where it left them, its particles and impulses.
  func withPaintPass<Painted>(
    of accepted: AcceptedFrame, showing shownValues: [(valueID: Int, size: Float, moves: Bool)],
    _ paint: () throws -> Painted
  ) throws -> Painted {
    try computing(from: accepted.start) {
      for (valueID, size, _) in shownValues { storeComponentValue(valueID, size) }
      try walkSettledThenInWireOrder(.paint)
      return try paint()
    }.result
  }

  /// The document's settle walk before a walk of `kind`, each step reading the writes it sees in
  /// wire order: what runs in wire order leave once nothing moves. A step that throws keeps its
  /// values; a walk that settles draws, so it reads every canvas step.
  private func applySettleWalk(before kind: WalkKind, frameActions: inout FrameActions?) {
    let settleWalk = document.settleWalk
    let resolutionSteps = document.resolutionSteps
    guard !settleWalk.steps.isEmpty else { return }

    var keptWrites = [ValuesAtID?](repeating: nil, count: settleWalk.slotCount)
    for step in settleWalk.steps {
      for (valueID, slot) in step.restoredReads {
        keptWrites[slot]?.store(at: valueID, in: &liveState.walk.tables)
      }
      try? applyStep(resolutionSteps[step.index], in: .settle(kind), frameActions: &frameActions)
      for (valueID, slot) in step.keptWrites {
        keptWrites[slot] = ValuesAtID(valueID, in: liveState.walk.tables)
      }
    }
    for (valueID, slot) in settleWalk.restoredEnds {
      keptWrites[slot]?.store(at: valueID, in: &liveState.walk.tables)
    }
  }

  /// A conformance read outside a frame, by what it does to the accepted frame.
  enum ReadOutsideAFrame {
    /// Reads values only: no input change, so the next request at the accepted instant is the same
    /// frame.
    case valueProbe
    /// Steps particles too: a change, so the next request is a new frame.
    case particleQuery
  }

  /// For a conformance read: reuses the last wall clock and measurements so the read does not
  /// disturb the document; a throw leaves the session as it was.
  func resolveUnlessResolved(at timeSeconds: TimeInterval, for read: ReadOutsideAFrame) throws {
    guard !liveState.isResolved(at: timeSeconds) else { return }

    let measuredComponents = accepted?.measuredComponents ?? [:]
    let (resolved, _) = try computing(from: liveState) {
      try resolveFrame(
        timeSeconds: timeSeconds, wallClock: liveState.frameWallClock,
        measuredComponents: measuredComponents, kind: .values(animated: true))
    }
    commitWalkOutsideAFrame(resolved, at: timeSeconds, for: read)
  }

  /// Commits `walked`, a walk outside a frame resolved at `timeSeconds`: the resolution of that
  /// instant, and a revision only when `read` changes the accepted frame.
  func commitWalkOutsideAFrame(
    _ walked: FrameState, at timeSeconds: TimeInterval, for read: ReadOutsideAFrame
  ) {
    liveState = walked
    if read == .particleQuery { liveState.revision += 1 }
    liveState.recordResolution(at: timeSeconds)
  }

  /// `RcPlayerState.beginFrame`: `texts` becomes the document's with `textOverrides` applied, by
  /// restoring only the ids written since the last frame rather than copying the whole table.
  func beginFrame(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) {
    restoreTextsWrittenSinceFrameStart()
    loadSystemVariables(timeSeconds: timeSeconds, wallClock: wallClock)
  }

  /// `RcPlayerState.loadSystemVariables`. Without a wall clock the calendar is unset and
  /// `CONTINUOUS_SEC` falls back to the animation clock, so documents animating off it still move.
  private func loadSystemVariables(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) {
    typealias System = NativeSwiftSystemVariables
    let animationTime = Float(timeSeconds)
    let fields = wallClock?.fields
    for variableID in Self.calendarVariableIDs {
      let calendarValue = Self.wallClockValue(of: variableID, wallClock: wallClock, fields: fields)
      liveState.walk.loadSystem(variableID, calendarValue.map(Float.init))
    }
    let continuousSeconds = Self.wallClockValue(
      of: System.continuousSeconds, wallClock: wallClock, fields: fields)
    liveState.walk.loadSystem(
      System.continuousSeconds, continuousSeconds.map(Float.init) ?? animationTime)
    liveState.walk.loadSystem(System.animationTime, animationTime)
    liveState.walk.loadHostDensity()
    // An integer the player owns, so both views; unset without a wall clock, like the calendar.
    if let epochSeconds = Self.wallClockValue(
      of: System.epochSecond, wallClock: wallClock, fields: fields)
    {
      if !liveState.walk.claimedSystemIDs.contains(System.epochSecond) {
        liveState.walk.setInteger(System.epochSecond, Int(epochSeconds))
      }
    } else {
      liveState.walk.loadSystem(System.epochSecond, nil)
    }
  }

  /// The wall-clock system variables loaded as floats, unset without a wall clock.
  private static let calendarVariableIDs = [
    NativeSwiftSystemVariables.timeInSeconds, NativeSwiftSystemVariables.timeInMinutes,
    NativeSwiftSystemVariables.timeInHours, NativeSwiftSystemVariables.calendarMonth,
    NativeSwiftSystemVariables.offsetToUTC, NativeSwiftSystemVariables.weekDay,
    NativeSwiftSystemVariables.dayOfMonth, NativeSwiftSystemVariables.dayOfYear,
    NativeSwiftSystemVariables.year,
  ]

  /// What `wallClock` (with its `fields`) gives the wall-clock system variable `variableID`; nil
  /// without a wall clock or for another id.
  static func wallClockValue(
    of variableID: Int, wallClock: NativeSwiftWallClock?, fields: NativeSwiftWallClock.Fields?
  ) -> Double? {
    typealias System = NativeSwiftSystemVariables
    guard let wallClock, let fields else { return nil }

    return switch variableID {
    case System.continuousSeconds:
      Double(Float(fields.secondOfHour) + Float(fields.millisOfSecond) * floatSecondsPerMillisecond)
    case System.timeInSeconds: Double(fields.secondOfHour)
    case System.timeInMinutes: Double(fields.hour * minutesPerHour + fields.minute)
    case System.timeInHours: Double(fields.hour)
    case System.calendarMonth: Double(fields.month)
    case System.offsetToUTC: Double(wallClock.offsetSeconds)
    case System.weekDay: Double(fields.isoDayOfWeek)
    case System.dayOfMonth: Double(fields.dayOfMonth)
    case System.dayOfYear: Double(fields.dayOfYear)
    case System.year: Double(fields.year)
    case System.epochSecond:
      Double(NativeSwiftWallClock.floorDiv(wallClock.epochMillis, millisecondsPerSecond))
    default: nil
    }
  }

  /// What a frame at `timeSeconds` and `wallClock` reads of the clock: each wall-clock variable
  /// the document reads, and each time attribute's value.
  func wallClockReading(
    _ wallClock: NativeSwiftWallClock?, timeSeconds: TimeInterval
  ) -> WallClockReading {
    let fields = document.wallClockIDsRead.isEmpty ? nil : wallClock?.fields
    return WallClockReading(
      variables: document.wallClockIDsRead.map {
        Self.wallClockValue(of: $0, wallClock: wallClock, fields: fields)
      },
      timeAttributes: document.timeAttributes.map {
        timeAttribute($0, timeSeconds: timeSeconds, wallClock: wallClock)?.bitPattern
      },
      // Without a clock an unread time attribute is unset rather than kept (`applyTimeAttribute`).
      hasWallClockForTimeAttributes: !document.timeAttributes.isEmpty && wallClock != nil)
  }

  /// What a frame reads of its wall clock; two frames at one animation time and an equal reading
  /// are one instant.
  struct WallClockReading: Equatable {
    /// Each of `document.wallClockIDsRead`'s values.
    let variables: [Double?]
    /// Each of `document.timeAttributes`' value, as bits; nil where it has none.
    let timeAttributes: [UInt32?]
    let hasWallClockForTimeAttributes: Bool
  }

  /// `RcPlayerState.applyContentStateOperation`, except that a missing lookup target keeps the
  /// output and a text index clamps (Kotlin refuses both), and `THEME` markers scope nothing.
  /// PaintData and draw steps write `framePaints` and `frameDraws`. A `RUN_ACTION` runs with the
  /// walk's `frameActions`, not at all without one; the settle walk runs it for its values only.
  func applyStep(
    _ step: ParsedResolutionStep, in mode: CallMode, frameActions: inout FrameActions?
  ) throws {
    let resolveAnimatedValues = mode.resolvesAnimatedValues
    switch step {
    case .floatExpression(let expression):
      try applyFloatExpression(expression, resolveAnimatedValues: resolveAnimatedValues)
    case .integerExpression(let outputID, let expression):
      guard !liveState.walk.overriddenIntegers.contains(outputID) else { return }
      liveState.walk.setInteger(outputID, try evaluateInteger(expression))
    case .colorExpression(let expression):
      if let color = color(of: expression) { liveState.walk.setColor(expression.outputID, color) }
    case .colorTheme(let outputID, let light, let dark):
      // Kotlin's `applyColorTheme` picks dark for anything but light; an unspecified theme stays
      // light here (see `setRequestedTheme`).
      liveState.walk.setColor(
        outputID, liveState.walk.requestedTheme == NativeSwiftTheme.dark ? dark : light)
    case .colorAttribute(let attribute):
      let color = liveState.walk.tables.colors[attribute.colorID] ?? 0
      liveState.walk.setFloat(
        attribute.outputID, NativeSwiftColorMath.colorAttribute(attribute.type, of: color))
    case .imageSize(let outputID, let size):
      liveState.walk.setFloat(outputID, size)
    case .idLookup(let lookup):
      guard let listedIDs = document.idLists[lookup.listID] else { return }
      let position = NativeSwiftFloatExpression.resolve(
        lookup.index, values: liveState.walk.tables.floats)
      let index = nativeSwiftClampedInt(position)
      if listedIDs.indices.contains(index) {
        liveState.walk.setInteger(lookup.outputID, listedIDs[index])
      }
    case .dataMapLookup(let lookup):
      try applyDataMapLookup(lookup)
    case .text(let operation):
      applyTextOperation(operation)
    case .textLength(let length):
      // An unproduced text reads as empty, as in Kotlin.
      liveState.walk.setFloat(
        length.outputID, Float(liveState.walk.tables.texts[length.textID]?.utf16.count ?? 0))
    case .timeAttribute(let attribute):
      applyTimeAttribute(attribute)
    case .matrixVectorMath(let operation):
      applyMatrixVectorMath(operation)
    case .paintData(let step):
      liveState.framePaints[step.ordinal] = Result {
        guard var paint = try step.previous.flatMap({ liveState.framePaints[$0] })?.get() else {
          return step.paint
        }
        try ParsedPaint.apply(bundle: step.words, to: &paint, offset: step.offset)
        return paint
      }.map {
        $0.fixed(
          values: liveState.walk.tables.floats, colors: liveState.walk.tables.colors,
          matrices: liveState.walk.tables.matrices)
      }
    case .matrixExpression(let expression):
      liveState.walk.tables.matrices[expression.id] = NativeSwiftMatrixExpression.evaluate4x4(
        expression, values: liveState.walk.tables.floats)
    case .constant(let constant):
      applyCanvasConstant(constant)
    case .draw(let draw):
      liveState.frameDraws[draw.ordinal] = Result {
        try resolvedDrawCommand(
          draw.commandIndex, of: draw.node, values: liveState.walk.tables.floats,
          colors: liveState.walk.tables.colors)
      }
    case .runAction(let index, let actions):
      try runFrameAction(index, actions, in: mode, frameActions: &frameActions)
    }
  }

  /// Runs `actions`, `document.runActions[index]`, from the values before its first run in the walk
  /// `frameActions` belongs to, so it acts once a frame; a float write that is not finite is
  /// skipped, as `run` skips it. A run that throws leaves its targets as it found them.
  private func runFrameAction(
    _ index: Int, _ actions: [ParsedAction], in mode: CallMode,
    frameActions: inout FrameActions?
  ) throws {
    // Nil `frameActions`: a walk that runs no `RUN_ACTION`. Taken, so the run mutates it in place.
    guard var walkActions = frameActions.take() else { return }

    defer { frameActions = walkActions }

    let firstRunStart = walkActions.startRun(index, writing: actions, in: &liveState.walk)
    do {
      let effects = try run(actions, in: mode)
      walkActions.finishRun(index, firstRunStart: firstRunStart, effects: effects)
    } catch {
      walkActions.abandonRun(index, firstRunStart: firstRunStart, in: &liveState.walk)
      throw error
    }
  }

  /// Kept out of `applyStep`: the wall clock's `TimeZone` has a run-time size, so inlining would
  /// make every step's stack frame dynamically sized.
  @inline(never)
  private func applyTimeAttribute(_ attribute: ParsedTimeAttribute) {
    if let interval = timeAttribute(
      attribute, timeSeconds: liveState.frameTimeSeconds, wallClock: liveState.frameWallClock)
    {
      liveState.walk.setFloat(attribute.outputID, interval)
    } else if liveState.frameWallClock == nil {
      // No wall clock: unset, like the calendar.
      liveState.walk.tables.floats[attribute.outputID] = nil
      liveState.walk.tables.integers[attribute.outputID] = nil
    }
  }

  /// `RcPlayerState.applyFloatExpression`: an id a document action wrote is left as written. A
  /// result that is not finite keeps the id's value, 0 if it has none, where AndroidX stores it.
  private func applyFloatExpression(
    _ expression: ParsedFloatExpression, resolveAnimatedValues: Bool
  ) throws {
    guard !liveState.walk.overriddenFloats.contains(expression.id) else { return }

    let result = try evaluatedFloat(expression, resolveAnimatedValues: resolveAnimatedValues)
    if result.isFinite {
      liveState.walk.setFloat(expression.id, result)
    } else if liveState.walk.tables.floats[expression.id] == nil {
      liveState.walk.setFloat(expression.id, 0)
    }
  }

  /// The value `expression` gives now, eased by its animation when it has a finite target. Without
  /// `resolveAnimatedValues` it gives the value last eased to (FloatExpression.java:206-207).
  func evaluatedFloat(_ expression: ParsedFloatExpression, resolveAnimatedValues: Bool)
    throws -> Float
  {
    let isAnimated = expression.animationWords != nil
    if isAnimated, !resolveAnimatedValues,
      let eased = liveState.floatAnimationRuntimes[expression.id]?.lastEasedValue
    {
      return eased
    }
    let target = try NativeSwiftFloatExpression.evaluateResult(
      expression.words, values: liveState.walk.tables.floats, opcode: expression.opcode,
      offset: expression.offset)
    guard resolveAnimatedValues, isAnimated, target.isFinite else { return target }
    if liveState.floatAnimationRuntimes[expression.id] == nil {
      liveState.floatAnimationRuntimes[expression.id] = try NativeSwiftFloatAnimationRuntime(
        animationWords: expression.animationWords ?? [], offset: expression.offset)
    }
    let time = Float(liveState.frameTimeSeconds)
    return liveState.floatAnimationRuntimes[expression.id]?.evaluate(target: target, at: time)
      ?? target
  }

  /// `RcPlayerState.applyDataOperation` for a data-map lookup; a missing key or map keeps the
  /// output.
  private func applyDataMapLookup(_ lookup: ParsedDataMapLookup) throws {
    guard let key = liveState.walk.tables.texts[lookup.keyTextID],
      let entry = document.dataMaps[lookup.mapID]?[key]
    else { return }
    switch entry.type {
    case NativeSwiftDataMapType.string:
      if let mappedText = liveState.walk.tables.texts[entry.valueID] {
        liveState.walk.writeText(textID: lookup.outputID, text: mappedText)
      }
    case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
      liveState.walk.setInteger(
        lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
    case NativeSwiftDataMapType.float:
      liveState.walk.storeFloat(lookup.outputID, liveState.walk.tables.floats[entry.valueID] ?? 0)
    default:
      throw NativeSwiftCoreError.malformed(offset: lookup.offset, reason: "Unknown data-map type")
    }
  }

  /// `RcPlayerState.applyMatrixVectorMath`; a perspective divide by zero keeps the outputs.
  /// Allocates four arrays of at most four floats per step.
  private func applyMatrixVectorMath(_ operation: ParsedMatrixVectorMath) {
    guard let matrix = resolvedMatrix(operation.matrixID, values: liveState.walk.tables.floats)
    else {
      return
    }
    // `matrix` is a row-major 4x4.
    func entry(_ row: Int, _ column: Int) -> Float { matrix[row * 4 + column] }
    let input = operation.inputWords.map {
      NativeSwiftFloatExpression.resolve($0, values: liveState.walk.tables.floats)
    }
    var output = [Float](repeating: 0, count: operation.outputIDs.count)
    if operation.type == NativeSwiftMatrixVectorMathType.multiply {
      for row in output.indices {
        var transformed = entry(row, 3)
        for column in input.indices { transformed += entry(row, column) * input[column] }
        output[row] = transformed
      }
    } else {
      var input4 = [Float](repeating: 0, count: 4)
      input4[3] = 1
      for index in input.indices { input4[index] = input[index] }
      var output4 = [Float](repeating: 0, count: 4)
      for row in 0..<4 {
        for column in 0..<4 { output4[row] += entry(row, column) * input4[column] }
      }
      guard output4[3] != 0 else { return }
      for index in output.indices { output[index] = output4[index] / output4[3] }
    }
    for (outputID, value) in zip(operation.outputIDs, output) {
      liveState.walk.setFloat(outputID, value)
    }
  }

  /// `RcPlayerState.publishComponentValues`: the host's measurement, else this core's estimate,
  /// stored only when it moved. Returns whether any moved.
  func publishComponentValues(
    _ measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) -> Bool {
    var changed = false
    // Estimates are shared across bindings for one `floats` table; when a layout word reads a bound
    // value, each binding's write invalidates them: O(bindings x subtree) on an unmeasured frame.
    var estimates: [NativeSwiftEstimateKey: Float] = [:]
    for (index, binding) in document.componentValues.enumerated() {
      // The decoder accepts only width and height.
      let isWidth = binding.type == NativeSwiftComponentValueType.width
      let documentSize = Float(isWidth ? document.width : document.height)
      let componentSize: Float
      if let measuredSize = Self.measuredSize(of: binding, in: measuredComponents) {
        componentSize = measuredSize
      } else if let node = document.nodes[binding.componentID] {
        if document.layoutReadsComponentValues { estimates.removeAll(keepingCapacity: true) }
        componentSize = estimatedDimension(
          of: node.parent ?? node, type: binding.type, available: documentSize,
          values: liveState.walk.tables.floats,
          estimates: &estimates)
      } else {
        // As in Kotlin: an unknown component resolves to the document's size, not unset.
        componentSize = documentSize
      }
      liveState.publishedComponentValues[index] = componentSize
      changed = storeComponentValue(binding.valueID, componentSize) || changed
    }
    return changed
  }

  /// What a paint pass of `accepted` writes at each binding its start did not override: a shown
  /// component's shown size, any other's what the frame's `publishComponentValues` gave it, not an
  /// estimate from the frame's final values. `moves` tells a size other than the frame published.
  func shownComponentValues(
    _ shownComponents: [Int: NativeSwiftMeasuredSize], of accepted: AcceptedFrame
  ) -> [(valueID: Int, size: Float, moves: Bool)] {
    zip(document.componentValues, accepted.start.publishedComponentValues).compactMap {
      binding, published in
      guard !accepted.start.walk.overriddenFloats.contains(binding.valueID),
        let size = Self.measuredSize(of: binding, in: shownComponents) ?? published
      else { return nil }

      return (binding.valueID, size, size.bitPattern != published?.bitPattern)
    }
  }

  /// Stores the layout's sizes before a walk, which then needs no second walk for them.
  private func storeMeasuredSizes(_ measuredComponents: [Int: NativeSwiftMeasuredSize]) {
    for binding in document.componentValues {
      if let size = Self.measuredSize(of: binding, in: measuredComponents) {
        storeComponentValue(binding.valueID, size)
      }
    }
  }

  /// The dimension `binding` reads from its component's size in `sizes`; nil when absent, or
  /// non-finite or negative, which would stick in the live store.
  static func measuredSize(
    of binding: ParsedComponentValue, in sizes: [Int: NativeSwiftMeasuredSize]
  ) -> Float? {
    guard let size = sizes[binding.componentID] else { return nil }

    let dimension = binding.type == NativeSwiftComponentValueType.width ? size.width : size.height
    return dimension.isFinite && dimension >= 0 ? dimension : nil
  }

  /// Stores a component value unless `valueID` already holds its bits; returns whether it moved.
  @discardableResult
  func storeComponentValue(_ valueID: Int, _ value: Float) -> Bool {
    guard liveState.walk.tables.floats[valueID]?.bitPattern != value.bitPattern else {
      return false
    }
    liveState.walk.storeFloat(valueID, value)
    return true
  }

  private func resolvedMatrix(_ id: Int, values: [Int: Float]) -> [Float]? {
    if let constant = document.matrixConstants[id] {
      if constant.values.count == 16 { return constant.values }
      guard constant.values.count == 9 else { return nil }
      let v = constant.values
      return [v[0], v[1], 0, v[2], v[3], v[4], 0, v[5], v[6], v[7], v[8], 0, 0, 0, 0, 1]
    }
    // Read before its step first ran (a forward read on the first walk): evaluated here.
    return liveState.walk.tables.matrices[id]
      ?? document.matrixExpressions[id].flatMap {
        NativeSwiftMatrixExpression.evaluate4x4($0, values: values)
      }
  }

  /// A data constant in canvas content, re-applied as AndroidX's `apply` does each paint, unless a
  /// host or an action has written the id since.
  private func applyCanvasConstant(_ constant: ParsedCanvasConstant) {
    switch constant {
    case .float(let floatID, let constantValue):
      guard !liveState.walk.writtenFloatIDs.contains(floatID),
        !liveState.walk.overriddenFloats.contains(floatID)
      else { return }
      liveState.walk.writeFloatViews(variableID: floatID, value: constantValue)
    case .integer(let integerID, let constantValue):
      guard !liveState.walk.writtenIntegerAndTextIDs.contains(integerID),
        !liveState.walk.overriddenIntegers.contains(integerID)
      else { return }
      liveState.walk.setInteger(integerID, constantValue)
    case .color(let colorID, let argb):
      liveState.walk.setColor(colorID, argb)
    case .text(let textID, let text):
      guard !liveState.walk.writtenIntegerAndTextIDs.contains(textID),
        liveState.walk.textOverrides[textID] == nil
      else { return }
      liveState.walk.writeText(textID: textID, text: text)
    }
  }

  /// Returns whether the systems advanced, when `liveState.particleClock` steps them. A query steps
  /// them only at an instant it has just resolved, a change `resolveUnlessResolved` counted.
  @discardableResult
  func advanceParticles(timeSeconds: TimeInterval, byAFrame: Bool) -> Bool {
    guard !document.particleOperations.isEmpty,
      liveState.particleClock.recordStep(to: timeSeconds, byAFrame: byAFrame)
    else { return false }

    for definition in document.particleDefinitions
    where liveState.particleSystems[definition.id] == nil {
      liveState.particleSystems[definition.id] = NativeSwiftParticleSystemRuntime(
        definition: definition, values: liveState.walk.tables.floats)
    }
    liveState.particleCompareFired = false
    // Wire order, each seeing what the ones before it left; registers go through `setFloat`, as in
    // the reference runtime.
    for operation in document.particleOperations {
      switch operation {
      case .loop(let loop):
        do {
          let baseValues = liveState.walk.tables.floats
          liveState.particleSystems[loop.id]?.advance(loop: loop, baseValues: baseValues)
        }
        guard let system = liveState.particleSystems[loop.id] else { continue }
        // The ordinary resolver sees the latest particle while drawing a loop body. UIKit's loop
        // renderer replaces these for each child; publishing the last value is still the
        // reference's externally observable register state when no loop child is painted.
        for (index, variableID) in system.variableIDs.enumerated() {
          liveState.walk.setFloat(variableID, system.particles.last?[index] ?? 0)
        }
      case .compare(let compare):
        let baseValues = liveState.walk.tables.floats
        guard
          let result = liveState.particleSystems[compare.id]?.compare(
            compare, baseValues: baseValues),
          let system = liveState.particleSystems[compare.id]
        else { continue }
        liveState.particleCompareFired = liveState.particleCompareFired || result.fired
        // As with a loop, the registers keep the last particle the comparison loaded. Its body is
        // drawn once, against them, whether or not anything passed; the reference draws it once
        // per particle (or pair) that passes.
        guard let published = result.published else { continue }
        for (index, variableID) in system.variableIDs.enumerated() {
          liveState.walk.setFloat(variableID, published[index])
        }
      }
    }
    return true
  }

  /// A `TextSubtext` length that takes the rest of the text (`TextSubtext.java:141`).
  private static let subtextToEnd = -1

  /// `RcPlayerState.applyTextOperation`; a text not yet produced reads as empty.
  func applyTextOperation(_ operation: ParsedTextOperation) {
    switch operation {
    case .fromFloat(let conversion):
      let number = NativeSwiftFloatExpression.resolve(
        conversion.value, values: liveState.walk.tables.floats)
      let formatted = NativeSwiftTextFormatter.format(
        number, digitsBefore: conversion.digitsBefore, digitsAfter: conversion.digitsAfter,
        flags: conversion.flags)
      liveState.walk.writeText(textID: conversion.outputID, text: formatted)
    case .merge(let merge):
      liveState.walk.writeText(
        textID: merge.outputID,
        text: (liveState.walk.tables.texts[merge.leftID] ?? "")
          + (liveState.walk.tables.texts[merge.rightID] ?? ""))
    case .lookupInt(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let index = (liveState.walk.tables.integers[lookup.indexID] ?? 0).clamped(to: textIDs.indices)
      liveState.walk.writeText(
        textID: lookup.outputID, text: liveState.walk.tables.texts[textIDs[index]] ?? "")
    case .lookup(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let position = NativeSwiftFloatExpression.resolve(
        lookup.index, values: liveState.walk.tables.floats)
      let index = nativeSwiftClampedInt(position).clamped(to: textIDs.indices)
      liveState.walk.writeText(
        textID: lookup.outputID, text: liveState.walk.tables.texts[textIDs[index]] ?? "")
    case .transform(let transform):
      resolveTextTransform(transform, values: liveState.walk.tables.floats)
    case .subtext(let subtext):
      // O(text length) per resolution.
      let units = Array((liveState.walk.tables.texts[subtext.textID] ?? "").utf16)
      let startPosition = NativeSwiftFloatExpression.resolve(
        subtext.start, values: liveState.walk.tables.floats)
      let start = nativeSwiftClampedInt(startPosition).clamped(to: 0...units.count)
      let lengthValue = NativeSwiftFloatExpression.resolve(
        subtext.length, values: liveState.walk.tables.floats)
      let length = nativeSwiftClampedInt(lengthValue)
      // Clamp against the remaining units before adding, so a saturated length cannot overflow.
      let end =
        length == Self.subtextToEnd
        ? units.count : start + length.clamped(to: 0...(units.count - start))
      liveState.walk.writeText(
        textID: subtext.outputID, text: String(decoding: units[start..<end], as: UTF16.self))
    }
  }

  /// The protocol's slicing coordinates are UTF-16 code-unit offsets, as in Android's String.
  /// Decode the selected units directly instead of stepping Swift character indices, which would
  /// move differently for emoji and combining sequences.
  private func resolveTextTransform(_ transform: ParsedTextTransform, values: [Int: Float]) {
    let source = liveState.walk.tables.texts[transform.textID] ?? ""
    let units = Array(source.utf16)
    let start = max(
      0, nativeSwiftClampedInt(NativeSwiftFloatExpression.resolve(transform.start, values: values)))
    let requestedLength = nativeSwiftClampedInt(
      NativeSwiftFloatExpression.resolve(transform.length, values: values))
    let startOffset = min(start, units.count)
    let remaining = units.count - startOffset
    let length = requestedLength <= 0 ? remaining : min(requestedLength, remaining)
    let selected = String(decoding: units[startOffset..<(startOffset + length)], as: UTF16.self)
    switch transform.operation {
    case NativeSwiftTextTransformOperation.lowercase:
      liveState.walk.writeText(textID: transform.outputID, text: selected.lowercased())
    case NativeSwiftTextTransformOperation.uppercase:
      liveState.walk.writeText(textID: transform.outputID, text: selected.uppercased())
    case NativeSwiftTextTransformOperation.trim:
      liveState.walk.writeText(
        textID: transform.outputID, text: selected.trimmingCharacters(in: .whitespacesAndNewlines))
    case NativeSwiftTextTransformOperation.capitalizeWords:
      var startsWord = true
      let capitalized = selected.reduce(into: "") { result, character in
        result += startsWord ? String(character).uppercased() : String(character)
        startsWord = character.isWhitespace
      }
      liveState.walk.writeText(textID: transform.outputID, text: capitalized)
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
      liveState.walk.writeText(textID: transform.outputID, text: result)
    default: liveState.walk.writeText(textID: transform.outputID, text: selected)
    }
  }

  /// `RcPlayerState.applyColorExpression`; nil for a mode the decoder would have refused.
  private func color(of expression: ParsedColorExpression) -> UInt32? {
    typealias Mode = NativeSwiftColorExpressionMode
    let mode = expression.mode
    func float(_ word: Int) -> Float {
      NativeSwiftFloatExpression.resolve(
        UInt32(bitPattern: Int32(word)), values: liveState.walk.tables.floats)
    }
    switch mode {
    case Mode.colorColorInterpolate...Mode.idIDInterpolate:
      // The interpolation modes are two bits: `idColorInterpolate` marks the first colour an id,
      // `colorIDInterpolate` the second, and `idIDInterpolate` both.
      func colorOperand(_ word: Int, isID: Bool) -> UInt32 {
        isID ? liveState.walk.tables.colors[word] ?? 0 : UInt32(bitPattern: Int32(word))
      }
      let first = colorOperand(expression.first, isID: mode & Mode.idColorInterpolate != 0)
      let second = colorOperand(expression.second, isID: mode & Mode.colorIDInterpolate != 0)
      return NativeSwiftColorMath.interpolateColor(first, second, tween: float(expression.third))
    case Mode.hsv...Mode.idARGB:
      let alpha: Float =
        switch mode {
        case Mode.hsv: Float(expression.alphaField) / AndroidXColorMath.maximum
        case Mode.argb: Float(expression.alphaField) / AndroidXColorMath.argbAlphaScale
        default:
          NativeSwiftFloatExpression.resolve(
            expression.alphaReferenceWord, values: liveState.walk.tables.floats)
        }
      let (first, second, third) =
        (float(expression.first), float(expression.second), float(expression.third))
      return mode == Mode.hsv
        ? NativeSwiftColorMath.hsvColor(
          alpha: alpha, hue: first, saturation: second, brightness: third)
        : NativeSwiftColorMath.argbColor(alpha: alpha, red: first, green: second, blue: third)
    default: return nil
    }
  }
}
