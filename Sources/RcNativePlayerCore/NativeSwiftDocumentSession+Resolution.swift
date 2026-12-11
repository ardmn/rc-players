import Foundation

extension NativeSwiftDocumentSession {
  // MARK: - Resolution (`RcPlayerState.beginFrame` + `applyLayoutContentStateOperations`)

  /// What a walk is for, which decides what it does.
  enum WalkKind: Equatable {
    /// A frame: it draws and runs `RUN_ACTION` with its effects.
    case frame
    /// A frame at the accepted frame's instant, replayed from that frame's start: no effects, and
    /// the frame's particles.
    case repeatedFrame
    /// A paint of the accepted frame at other sizes, replayed from its start: no effects, and the
    /// animations where the frame left them.
    case paint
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
    var runsActions: Bool { self == .frame || self == .repeatedFrame || self == .paint }
    var producesEffects: Bool { self == .frame }
    var advancesParticles: Bool { self == .frame || self == .probe }
    var resolvesAnimatedValues: Bool {
      switch self {
      case .paint: false
      case .values(let animated): animated
      case .frame, .repeatedFrame, .probe: true
      }
    }
  }

  /// How a step or an action list runs, which decides what it writes and produces.
  enum CallMode: Equatable {
    /// A host's call between frames (a tap, an event): its writes are the host's, logged for a
    /// repeat, and it produces effects.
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
      case .wireOrder(let kind): kind.producesEffects
      case .settle: false
      }
    }
    var writesAsHost: Bool { self == .hostCall }
  }

  /// AndroidX `CoreDocument.paint` (eea249910d72 :2403-2489): the settle walk, then every step in
  /// wire order, drawing as it goes. It walks this session: a caller that must survive a throw
  /// saves its state.
  @discardableResult
  func resolveFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize], kind: WalkKind = .values(animated: true)
  ) throws -> ResolvedFrame {
    state.frameTimeSeconds = timeSeconds
    state.frameWallClock = wallClock
    // Only a resolution that finished counts for `resolveUnlessResolved`.
    state.resolvedFrameTime = nil
    beginFrame(timeSeconds: timeSeconds, wallClock: wallClock)
    if !document.componentValuesRetargetAnAnimation {
      storeMeasuredSizes(measuredComponents)
    }
    let start = state.walk
    let effects = try walkFrame(from: start, measuredComponents: measuredComponents, kind: kind)
    return ResolvedFrame(start: start, runActionEffects: effects)
  }

  /// `body`'s result, run with `frameActions` a fresh walk of `kind`'s and nil again after: the one
  /// owner of its lifetime.
  private func withFrameActions<Result>(
    _ kind: WalkKind, _ body: () throws -> Result
  ) rethrows -> Result {
    frameActions = FrameActions(runActionCount: document.runActions.count, walking: kind)
    defer { frameActions = nil }
    return try body()
  }

  /// `resolveFrame`'s walk from `start`, again when its component values, particles or a waiting
  /// step moved: a counter steps once a frame, and a repeat keeps its particles.
  /// - Returns: the effects of the walk that counts.
  private func walkFrame(
    from start: WalkState, measuredComponents: [Int: NativeSwiftMeasuredSize], kind: WalkKind
  ) throws -> [FrameEffect] {
    let valuesBeforeTheWalk = document.readsALaterWrite ? state.walk.tables : nil
    // A step reading an unmeasured component or a later step's output can divide by zero; it
    // keeps its last value, and the rerun throws if it still fails.
    let bindsComponentValues = !document.componentValues.isEmpty
    let mayWait = bindsComponentValues || document.floatExpressionsReadForward
    var waitingReads: [Int: [HeldValue]] = [:]
    let firstWalkEffects = try withFrameActions(kind) {
      try walkSettledThenInWireOrder(kind) { index, error in
        guard mayWait else { throw error }
        waitingReads[index] = valuesRead(by: document.resolutionSteps[index])
      }
      return frameActions?.effects ?? []
    }
    let laterWrites = waitingReads.mapValues(writtenAfterTheRead)
    let componentValueMoved = bindsComponentValues && publishComponentValues(measuredComponents)
    let particlesMoved =
      kind.advancesParticles
      && advanceParticles(timeSeconds: state.frameTimeSeconds, byAFrame: kind == .frame)
    let rewalks = componentValueMoved || !waitingReads.isEmpty || particlesMoved
    let effects =
      rewalks ? try rewalk(from: start, kind: kind, laterWrites: laterWrites) : firstWalkEffects
    state.lastWalkMovedAValue = valuesBeforeTheWalk.map { $0 != state.walk.tables } ?? false
    if kind.resolvesAnimatedValues { state.resolvedFrameTime = state.frameTimeSeconds }
    return effects
  }

  /// The frame's walk again from `start` with the frame's component values and particles, each
  /// step that failed waiting reading its `laterWrites`; returns its effects.
  private func rewalk(
    from start: WalkState, kind: WalkKind, laterWrites: [Int: [HeldValue]]
  ) throws -> [FrameEffect] {
    state.walk = start.withParticles(particleVariableIDs, from: state.walk.tables)
    storePublishedComponentValues()
    return try withFrameActions(kind) {
      try walkSettledThenInWireOrder(kind, laterWrites: laterWrites) { throw $1 }
      return frameActions?.effects ?? []
    }
  }

  /// One id's values in the walk's tables.
  typealias HeldValue = (valueID: Int, values: TableValues)

  /// The ids `step` reads and does not write, as the walk holds them now.
  private func valuesRead(by step: ParsedResolutionStep) -> [HeldValue] {
    var outputIDs: [Int] = []
    step.forEachOutputID { outputID, _ in outputIDs.append(outputID) }
    var valuesRead: [HeldValue] = []
    step.forEachInputID(
      idLists: document.idLists, dataMaps: document.dataMaps,
      floatExpressions: document.floatExpressions, integerExpressions: document.integerExpressions
    ) { inputID in
      // lint-ok: a failing step's few outputs, once per failure.
      guard !outputIDs.contains(inputID) else { return }

      valuesRead.append((inputID, TableValues(of: inputID, in: state.walk.tables)))
    }
    return valuesRead
  }

  /// Of `valuesRead`, the ids a later step wrote, with the values the walk left them.
  private func writtenAfterTheRead(_ valuesRead: [HeldValue]) -> [HeldValue] {
    valuesRead.compactMap { read in
      let written = TableValues(of: read.valueID, in: state.walk.tables)
      return written == read.values ? nil : (read.valueID, written)
    }
  }

  /// `step` reading `laterWrites` in place of the walk's values, which it gets back after: a later
  /// step's write reaches the step that waited for it, and every other read keeps its lag.
  private func applyStep(
    _ step: ParsedResolutionStep, in mode: CallMode, reading laterWrites: [HeldValue]
  ) throws {
    let held = laterWrites.map { ($0.valueID, TableValues(of: $0.valueID, in: state.walk.tables)) }
    for (valueID, values) in laterWrites { values.store(at: valueID, in: &state.walk.tables) }
    defer {
      for (valueID, values) in held { values.store(at: valueID, in: &state.walk.tables) }
    }
    try applyStep(step, in: mode)
  }

  /// The variables the particle systems publish to.
  var particleVariableIDs: [Int] { state.particleSystems.values.flatMap(\.variableIDs) }

  /// Whether a walk of `kind` settles the forward reads its canvases draw: a walk that draws a
  /// canvas does, a frame or a paint alike; any other walk reads them as the walk before left
  /// them, as Kotlin's single pass does, so a forward read lags alike whether or not it runs again.
  private func settlesForwardReads(in kind: WalkKind) -> Bool {
    kind.draws && document.drawsInCanvases
  }

  /// The settle walk when `kind` settles forward reads, then every step in wire order, canvas
  /// reads only when `kind` draws (or drawn at the root), a step at an index of `laterWrites`
  /// reading them. A step failing in the settle walk keeps its value; the wire-order walk reports
  /// it to `onFailure` with the step's index.
  private func walkSettledThenInWireOrder(
    _ kind: WalkKind, laterWrites: [Int: [HeldValue]] = [:],
    onFailure: (Int, any Error) throws -> Void
  ) rethrows {
    // Indices into a local array: a `for in` copies each step, 10% of a 1000-step walk.
    let steps = document.resolutionSteps
    let readsCanvases = kind.draws || document.drawsAtRoot
    if settlesForwardReads(in: kind) {
      // A walk that settles draws, so it reads every canvas step.
      applySettleWalk { try? applyStep(steps[$0], in: .settle(kind)) }
    }
    for index in steps.indices {
      guard readsCanvases || !steps[index].isCanvasRead else { continue }
      do {
        if !laterWrites.isEmpty, let writes = laterWrites[index] {
          try applyStep(steps[index], in: .wireOrder(kind), reading: writes)
        } else {
          try applyStep(steps[index], in: .wireOrder(kind))
        }
      } catch {
        try onFailure(index, error)
      }
    }
  }

  /// Stores what the frame's `publishComponentValues` gave each binding.
  private func storePublishedComponentValues() {
    for (binding, published) in zip(document.componentValues, state.publishedComponentValues) {
      if let published { storeComponentValue(binding.valueID, published) }
    }
  }

  /// AndroidX's load-time DATA pass (eea249910d72 CoreDocument.java:1596-1621): every step once in
  /// wire order except paint operations, which do nothing outside PAINT mode
  /// (PaintOperation.java:33). A step that fails keeps its value, as the first frame reruns it.
  func applyDataPass() {
    for step in document.resolutionSteps {
      switch step {
      case .draw, .paintData, .imageSize, .colorAttribute, .timeAttribute, .runAction: continue
      default: try? applyStep(step, in: .wireOrder(.values(animated: false)))
      }
    }
  }

  /// An event's walk: every step again in wire order at the same instant, without `beginFrame`,
  /// canvas reads only in a document that draws at its root. It runs no `RUN_ACTION`, as no
  /// `frameActions` exists outside a frame.
  func reapplyResolutionSteps() throws {
    let steps = document.resolutionSteps
    for index in steps.indices where document.drawsAtRoot || !steps[index].isCanvasRead {
      try applyStep(steps[index])
    }
  }

  /// Runs `accepted`'s walk again from its start with `shownValues` stored (`RUN_ACTION` once, no
  /// effects), then `paint`; the session's state is given back after. The pass reads the frame's
  /// own state alone: its clock, its animations where it left them, its particles and impulses.
  func withPaintPass<Painted>(
    of accepted: AcceptedFrame, showing shownValues: [(valueID: Int, size: Float, moves: Bool)],
    _ paint: () throws -> Painted
  ) rethrows -> Painted {
    try transaction(.always) {
      state = accepted.start
      for (valueID, size, _) in shownValues { storeComponentValue(valueID, size) }
      return try withFrameActions(.paint) {
        // A step the shown size makes throw keeps the frame's value, as Swift refuses a
        // non-finite result AndroidX stores.
        walkSettledThenInWireOrder(.paint) { index, _ in
          document.resolutionSteps[index].forEachOutputID { valueID, _ in
            TableValues(of: valueID, in: accepted.endTables).store(
              at: valueID, in: &state.walk.tables)
          }
        }
        return try paint()
      }
    }
  }

  /// The document's settle walk, its steps through `apply`, each reading the writes it sees in
  /// wire order: what runs in wire order leave once nothing moves.
  func applySettleWalk(apply: (Int) -> Void) {
    let settleWalk = document.settleWalk
    guard !settleWalk.steps.isEmpty else { return }
    var keptWrites = [TableValues?](repeating: nil, count: settleWalk.slotCount)
    for step in settleWalk.steps {
      for (valueID, slot) in step.restoredReads {
        keptWrites[slot]?.store(at: valueID, in: &state.walk.tables)
      }
      apply(step.index)
      for (valueID, slot) in step.keptWrites {
        keptWrites[slot] = TableValues(of: valueID, in: state.walk.tables)
      }
    }
    for (valueID, slot) in settleWalk.restoredEnds {
      keptWrites[slot]?.store(at: valueID, in: &state.walk.tables)
    }
  }

  /// For a conformance read: reuses the last wall clock and measurements so the read does not
  /// disturb the document; a throw leaves the session as it was.
  func resolveUnlessResolved(at timeSeconds: TimeInterval) throws {
    guard state.resolvedFrameTime != timeSeconds else { return }
    let measuredComponents = history.frame?.measuredComponents ?? [:]
    try changingOutsideAFrame {
      try transaction(.onThrow) {
        try resolveFrame(
          timeSeconds: timeSeconds, wallClock: state.frameWallClock,
          measuredComponents: measuredComponents)
      }
      return true
    }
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
    let secondsWithinHour = fields.map {
      Float($0.secondOfHour) + Float($0.millisOfSecond) * Self.floatSecondsPerMillisecond
    }
    state.walk.loadSystem(System.continuousSeconds, secondsWithinHour ?? animationTime)
    state.walk.loadSystem(System.timeInSeconds, fields.map { Float($0.secondOfHour) })
    state.walk.loadSystem(
      System.timeInMinutes, fields.map { Float($0.hour * Self.minutesPerHour + $0.minute) })
    state.walk.loadSystem(System.timeInHours, fields.map { Float($0.hour) })
    state.walk.loadSystem(System.calendarMonth, fields.map { Float($0.month) })
    state.walk.loadSystem(System.offsetToUTC, wallClock.map { Float($0.offsetSeconds) })
    state.walk.loadSystem(System.weekDay, fields.map { Float($0.isoDayOfWeek) })
    state.walk.loadSystem(System.dayOfMonth, fields.map { Float($0.dayOfMonth) })
    state.walk.loadSystem(System.dayOfYear, fields.map { Float($0.dayOfYear) })
    state.walk.loadSystem(System.year, fields.map { Float($0.year) })
    state.walk.loadSystem(System.animationTime, animationTime)
    state.walk.loadHostDensity()
    // An integer the player owns, so both views; unset without a wall clock, like the calendar.
    if let wallClock {
      if !state.walk.claimedSystemIDs.contains(System.epochSecond) {
        let epochSeconds = NativeSwiftWallClock.floorDiv(
          wallClock.epochMillis, Self.millisecondsPerSecond)
        state.walk.setInteger(System.epochSecond, Int(epochSeconds))
      }
    } else {
      state.walk.loadSystem(System.epochSecond, nil)
    }
  }

  /// `RcPlayerState.applyContentStateOperation`, except that a missing lookup target keeps the
  /// output and a text index clamps (Kotlin refuses both), and `THEME` markers scope nothing.
  /// PaintData and draw steps write `framePaints` and `frameDraws`. The settle walk runs a
  /// `RUN_ACTION` for its values only.
  func applyStep(
    _ step: ParsedResolutionStep, in mode: CallMode = .wireOrder(.values(animated: true))
  ) throws {
    let resolveAnimatedValues = mode.resolvesAnimatedValues
    switch step {
    case .floatExpression(let expression):
      try applyFloatExpression(expression, resolveAnimatedValues: resolveAnimatedValues)
    case .integerExpression(let outputID, let expression):
      guard !state.walk.overriddenIntegers.contains(outputID) else { return }
      state.walk.setInteger(outputID, try evaluateInteger(expression))
    case .colorExpression(let expression):
      if let color = color(of: expression) { state.walk.setColor(expression.outputID, color) }
    case .colorTheme(let outputID, let light, let dark):
      // Kotlin's `applyColorTheme` picks dark for anything but light; an unspecified theme stays
      // light here (see `setRequestedTheme`).
      state.walk.setColor(
        outputID, state.walk.requestedTheme == NativeSwiftTheme.dark ? dark : light)
    case .colorAttribute(let attribute):
      let color = state.walk.tables.colors[attribute.colorID] ?? 0
      state.walk.setFloat(
        attribute.outputID, NativeSwiftColorMath.colorAttribute(attribute.type, of: color))
    case .imageSize(let outputID, let size):
      state.walk.setFloat(outputID, size)
    case .idLookup(let lookup):
      guard let listedIDs = document.idLists[lookup.listID] else { return }
      let position = NativeSwiftFloatExpression.resolve(
        lookup.index, values: state.walk.tables.floats)
      let index = nativeSwiftClampedInt(position)
      if listedIDs.indices.contains(index) {
        state.walk.setInteger(lookup.outputID, listedIDs[index])
      }
    case .dataMapLookup(let lookup):
      try applyDataMapLookup(lookup)
    case .text(let operation):
      applyTextOperation(operation)
    case .textLength(let length):
      // An unproduced text reads as empty, as in Kotlin.
      state.walk.setFloat(
        length.outputID, Float(state.walk.tables.texts[length.textID]?.utf16.count ?? 0))
    case .timeAttribute(let attribute):
      applyTimeAttribute(attribute)
    case .matrixVectorMath(let operation):
      applyMatrixVectorMath(operation)
    case .paintData(let step):
      state.framePaints[step.ordinal] = Result {
        guard var paint = try step.previous.flatMap({ state.framePaints[$0] })?.get() else {
          return step.paint
        }
        try ParsedPaint.apply(bundle: step.words, to: &paint, offset: step.offset)
        return paint
      }.map {
        $0.fixed(
          values: state.walk.tables.floats, colors: state.walk.tables.colors,
          matrices: state.walk.tables.matrices)
      }
    case .matrixExpression(let expression):
      state.walk.tables.matrices[expression.id] = NativeSwiftMatrixExpression.evaluate4x4(
        expression, values: state.walk.tables.floats)
    case .constant(let constant):
      applyCanvasConstant(constant)
    case .draw(let draw):
      state.frameDraws[draw.ordinal] = Result {
        try resolvedDrawCommand(
          draw.commandIndex, of: draw.node, values: state.walk.tables.floats,
          colors: state.walk.tables.colors)
      }
    case .runAction(let index, let actions):
      try runFrameAction(at: index, actions, of: step, in: mode)
    }
  }

  /// Runs `RUN_ACTION` `index` while `frameActions` exists, a rerun from the values before the
  /// first (AndroidX runs it once a paint); only the wire-order run adds effects, in document order.
  /// A throw gives back its targets and the settles, not texts `currentText` recomputed for it.
  private func runFrameAction(
    at index: Int, _ actions: [ParsedAction], of step: ParsedResolutionStep, in mode: CallMode
  ) throws {
    guard let frameActions else { return }
    let writesOfFinishedRun = frameActions.writesBeforeFirstRun[index]
    let before = writesOfFinishedRun ?? RunActionWrites(of: step, in: state.walk)
    if writesOfFinishedRun != nil { before.restore(into: &state.walk) }
    do {
      let effects = try run(actions, in: mode)
      if mode.producesEffects { self.frameActions?.effects += effects }
      if writesOfFinishedRun == nil { self.frameActions?.writesBeforeFirstRun[index] = before }
    } catch {
      before.restore(into: &state.walk)
      throw error
    }
  }

  /// Kept out of `applyStep`: the wall clock's `TimeZone` has a run-time size, so inlining would
  /// make every step's stack frame dynamically sized.
  @inline(never)
  private func applyTimeAttribute(_ attribute: ParsedTimeAttribute) {
    if let interval = timeAttribute(
      attribute, timeSeconds: state.frameTimeSeconds, wallClock: state.frameWallClock)
    {
      state.walk.setFloat(attribute.outputID, interval)
    } else if state.frameWallClock == nil {
      // No wall clock: unset, like the calendar.
      state.walk.tables.floats[attribute.outputID] = nil
      state.walk.tables.integers[attribute.outputID] = nil
    }
  }

  /// `RcPlayerState.applyFloatExpression`: an id a document action wrote is left as written.
  private func applyFloatExpression(
    _ expression: ParsedFloatExpression, resolveAnimatedValues: Bool = true
  ) throws {
    guard !state.walk.overriddenFloats.contains(expression.id) else { return }
    state.walk.setFloat(
      expression.id, try evaluatedFloat(expression, resolveAnimatedValues: resolveAnimatedValues))
  }

  /// The value `expression` gives now, eased by its animation when it has one. Without
  /// `resolveAnimatedValues` the animation's clock stays still and it gives the value it last eased
  /// to, the value AndroidX's state holds (eea249910d72 FloatExpression.java:206-207).
  func evaluatedFloat(_ expression: ParsedFloatExpression, resolveAnimatedValues: Bool = true)
    throws -> Float
  {
    let isAnimated = expression.animationWords != nil
    if isAnimated, !resolveAnimatedValues,
      let eased = state.floatAnimationRuntimes[expression.id]?.lastEasedValue
    {
      return eased
    }
    let target = try NativeSwiftFloatExpression.evaluate(
      expression.words, values: state.walk.tables.floats, opcode: expression.opcode,
      offset: expression.offset)
    guard resolveAnimatedValues, isAnimated else { return target }
    if state.floatAnimationRuntimes[expression.id] == nil {
      state.floatAnimationRuntimes[expression.id] = try NativeSwiftFloatAnimationRuntime(
        animationWords: expression.animationWords ?? [], offset: expression.offset)
    }
    let time = Float(state.frameTimeSeconds)
    return state.floatAnimationRuntimes[expression.id]?.evaluate(target: target, at: time) ?? target
  }

  /// `RcPlayerState.applyDataOperation` for a data-map lookup; a missing key or map keeps the
  /// output.
  private func applyDataMapLookup(_ lookup: ParsedDataMapLookup) throws {
    guard let key = state.walk.tables.texts[lookup.keyTextID],
      let entry = document.dataMaps[lookup.mapID]?[key]
    else { return }
    switch entry.type {
    case NativeSwiftDataMapType.string:
      if let mappedText = state.walk.tables.texts[entry.valueID] {
        state.walk.writeText(textID: lookup.outputID, text: mappedText)
      }
    case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
      state.walk.setInteger(
        lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
    case NativeSwiftDataMapType.float:
      state.walk.storeFloat(lookup.outputID, state.walk.tables.floats[entry.valueID] ?? 0)
    default:
      throw NativeSwiftCoreError.malformed(offset: lookup.offset, reason: "Unknown data-map type")
    }
  }

  /// `RcPlayerState.applyMatrixVectorMath`; a perspective divide by zero keeps the outputs.
  /// Allocates four arrays of at most four floats per step.
  private func applyMatrixVectorMath(_ operation: ParsedMatrixVectorMath) {
    guard let matrix = resolvedMatrix(operation.matrixID, values: state.walk.tables.floats) else {
      return
    }
    // `matrix` is a row-major 4x4.
    func entry(_ row: Int, _ column: Int) -> Float { matrix[row * 4 + column] }
    let input = operation.inputWords.map {
      NativeSwiftFloatExpression.resolve($0, values: state.walk.tables.floats)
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
      state.walk.setFloat(outputID, value)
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
          values: state.walk.tables.floats,
          estimates: &estimates)
      } else {
        // As in Kotlin: an unknown component resolves to the document's size, not unset.
        componentSize = documentSize
      }
      state.publishedComponentValues[index] = componentSize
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
    guard state.walk.tables.floats[valueID]?.bitPattern != value.bitPattern else { return false }
    state.walk.storeFloat(valueID, value)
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
    return state.walk.tables.matrices[id]
      ?? document.matrixExpressions[id].flatMap {
        NativeSwiftMatrixExpression.evaluate4x4($0, values: values)
      }
  }

  /// A data constant in canvas content, re-applied as AndroidX's `apply` does each paint, unless a
  /// host or an action has written the id since.
  private func applyCanvasConstant(_ constant: ParsedCanvasConstant) {
    switch constant {
    case .float(let floatID, let constantValue):
      guard !state.walk.writtenFloatIDs.contains(floatID),
        !state.walk.overriddenFloats.contains(floatID)
      else { return }
      state.walk.writeFloatViews(variableID: floatID, value: constantValue)
    case .integer(let integerID, let constantValue):
      guard !state.walk.writtenIntegerAndTextIDs.contains(integerID),
        !state.walk.overriddenIntegers.contains(integerID)
      else { return }
      state.walk.setInteger(integerID, constantValue)
    case .color(let colorID, let argb):
      state.walk.setColor(colorID, argb)
    case .text(let textID, let text):
      guard !state.walk.writtenIntegerAndTextIDs.contains(textID),
        state.walk.textOverrides[textID] == nil
      else { return }
      state.walk.writeText(textID: textID, text: text)
    }
  }

  /// Returns whether the systems advanced: once per new frame, and once per instant for a probe or
  /// a particle query, whose advance a frame at that instant takes as its own. A caller outside a
  /// frame marks the accepted frame stale when they did.
  @discardableResult
  func advanceParticles(timeSeconds: TimeInterval, byAFrame: Bool) -> Bool {
    guard !document.particleOperations.isEmpty else { return false }
    if let last = state.lastParticleAdvance, last.timeSeconds == timeSeconds,
      !(byAFrame && last.byAFrame)
    {
      if byAFrame { state.lastParticleAdvance = ParticleAdvance(timeSeconds, byAFrame: true) }
      return false
    }
    state.lastParticleAdvance = ParticleAdvance(timeSeconds, byAFrame: byAFrame)
    for definition in document.particleDefinitions where state.particleSystems[definition.id] == nil
    {
      state.particleSystems[definition.id] = NativeSwiftParticleSystemRuntime(
        definition: definition, values: state.walk.tables.floats)
    }
    state.particleCompareFired = false
    // Wire order, each seeing what the ones before it left; registers go through `setFloat`, as in
    // the reference runtime.
    for operation in document.particleOperations {
      switch operation {
      case .loop(let loop):
        do {
          let baseValues = state.walk.tables.floats
          state.particleSystems[loop.id]?.advance(loop: loop, baseValues: baseValues)
        }
        guard let system = state.particleSystems[loop.id] else { continue }
        // The ordinary resolver sees the latest particle while drawing a loop body. UIKit's loop
        // renderer replaces these for each child; publishing the last value is still the
        // reference's externally observable register state when no loop child is painted.
        for (index, variableID) in system.variableIDs.enumerated() {
          state.walk.setFloat(variableID, system.particles.last?[index] ?? 0)
        }
      case .compare(let compare):
        let baseValues = state.walk.tables.floats
        guard
          let result = state.particleSystems[compare.id]?.compare(compare, baseValues: baseValues),
          let system = state.particleSystems[compare.id]
        else { continue }
        state.particleCompareFired = state.particleCompareFired || result.fired
        // As with a loop, the registers keep the last particle the comparison loaded. Its body is
        // drawn once, against them, whether or not anything passed; the reference draws it once
        // per particle (or pair) that passes.
        guard let published = result.published else { continue }
        for (index, variableID) in system.variableIDs.enumerated() {
          state.walk.setFloat(variableID, published[index])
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
        conversion.value, values: state.walk.tables.floats)
      let formatted = NativeSwiftTextFormatter.format(
        number, digitsBefore: conversion.digitsBefore, digitsAfter: conversion.digitsAfter,
        flags: conversion.flags)
      state.walk.writeText(textID: conversion.outputID, text: formatted)
    case .merge(let merge):
      state.walk.writeText(
        textID: merge.outputID,
        text: (state.walk.tables.texts[merge.leftID] ?? "")
          + (state.walk.tables.texts[merge.rightID] ?? ""))
    case .lookupInt(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let index = (state.walk.tables.integers[lookup.indexID] ?? 0).clamped(to: textIDs.indices)
      state.walk.writeText(
        textID: lookup.outputID, text: state.walk.tables.texts[textIDs[index]] ?? "")
    case .lookup(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let position = NativeSwiftFloatExpression.resolve(
        lookup.index, values: state.walk.tables.floats)
      let index = nativeSwiftClampedInt(position).clamped(to: textIDs.indices)
      state.walk.writeText(
        textID: lookup.outputID, text: state.walk.tables.texts[textIDs[index]] ?? "")
    case .transform(let transform):
      resolveTextTransform(transform, values: state.walk.tables.floats)
    case .subtext(let subtext):
      // O(text length) per resolution.
      let units = Array((state.walk.tables.texts[subtext.textID] ?? "").utf16)
      let startPosition = NativeSwiftFloatExpression.resolve(
        subtext.start, values: state.walk.tables.floats)
      let start = nativeSwiftClampedInt(startPosition).clamped(to: 0...units.count)
      let lengthValue = NativeSwiftFloatExpression.resolve(
        subtext.length, values: state.walk.tables.floats)
      let length = nativeSwiftClampedInt(lengthValue)
      // Clamp against the remaining units before adding, so a saturated length cannot overflow.
      let end =
        length == Self.subtextToEnd
        ? units.count : start + length.clamped(to: 0...(units.count - start))
      state.walk.writeText(
        textID: subtext.outputID, text: String(decoding: units[start..<end], as: UTF16.self))
    }
  }

  /// The protocol's slicing coordinates are UTF-16 code-unit offsets, as in Android's String.
  /// Decode the selected units directly instead of stepping Swift character indices, which would
  /// move differently for emoji and combining sequences.
  private func resolveTextTransform(_ transform: ParsedTextTransform, values: [Int: Float]) {
    let source = state.walk.tables.texts[transform.textID] ?? ""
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
      state.walk.writeText(textID: transform.outputID, text: selected.lowercased())
    case NativeSwiftTextTransformOperation.uppercase:
      state.walk.writeText(textID: transform.outputID, text: selected.uppercased())
    case NativeSwiftTextTransformOperation.trim:
      state.walk.writeText(
        textID: transform.outputID, text: selected.trimmingCharacters(in: .whitespacesAndNewlines))
    case NativeSwiftTextTransformOperation.capitalizeWords:
      var startsWord = true
      let capitalized = selected.reduce(into: "") { result, character in
        result += startsWord ? String(character).uppercased() : String(character)
        startsWord = character.isWhitespace
      }
      state.walk.writeText(textID: transform.outputID, text: capitalized)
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
      state.walk.writeText(textID: transform.outputID, text: result)
    default: state.walk.writeText(textID: transform.outputID, text: selected)
    }
  }

  /// `RcPlayerState.applyColorExpression`; nil for a mode the decoder would have refused.
  private func color(of expression: ParsedColorExpression) -> UInt32? {
    typealias Mode = NativeSwiftColorExpressionMode
    let mode = expression.mode
    func float(_ word: Int) -> Float {
      NativeSwiftFloatExpression.resolve(
        UInt32(bitPattern: Int32(word)), values: state.walk.tables.floats)
    }
    switch mode {
    case Mode.colorColorInterpolate...Mode.idIDInterpolate:
      // The interpolation modes are two bits: `idColorInterpolate` marks the first colour an id,
      // `colorIDInterpolate` the second, and `idIDInterpolate` both.
      func colorOperand(_ word: Int, isID: Bool) -> UInt32 {
        isID ? state.walk.tables.colors[word] ?? 0 : UInt32(bitPattern: Int32(word))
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
            expression.alphaReferenceWord, values: state.walk.tables.floats)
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
