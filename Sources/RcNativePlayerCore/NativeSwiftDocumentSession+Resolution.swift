import Foundation

extension NativeSwiftDocumentSession {
  // MARK: - Resolution (`RcPlayerState.beginFrame` + `applyLayoutContentStateOperations`)

  /// AndroidX `CoreDocument.paint` (eea249910d72 :2403-2489): every step in wire order, then the
  /// paint on a copy. A throw leaves the session as it was; a frame counts once `accept`ed.
  @discardableResult
  func resolveFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize],
    resolveAnimatedValues: Bool = true, runsDocument: Bool = false
  ) throws -> ResolvedFrame {
    // A frame at the accepted frame's instant (AppKit refining its measurements, a probe) replays
    // it from its start with the host's changes since, so it steps nothing twice.
    let repeatStart = runsDocument ? repeatedFrameStart(at: timeSeconds) : nil
    if runsDocument, repeatStart == nil { acceptedFrameEnd = nil }
    let before = WalkState(of: self)
    let runtimesBefore = FrameRuntimes(of: self)
    frameTimeSeconds = timeSeconds
    frameWallClock = wallClock
    // Only a resolution that finished counts for `resolveUnlessResolved`.
    resolvedFrameTime = nil
    if let repeatStart { restore(repeatStart, keepingParticles: particleVariableValues()) }
    beginFrame(timeSeconds: timeSeconds, wallClock: wallClock)
    let start = WalkState(of: self)
    frameActions =
      runsDocument ? FrameActions(of: document, producesEffects: repeatStart == nil) : nil
    defer { frameActions = nil }
    do {
      try walkFrame(
        from: start, measuredComponents: measuredComponents,
        resolveAnimatedValues: resolveAnimatedValues, runsDocument: runsDocument)
    } catch {
      before.restore(into: self)
      runtimesBefore.restore(into: self)
      throw error
    }
    return ResolvedFrame(
      timeSeconds: timeSeconds, before: before, runtimesBefore: runtimesBefore,
      start: runsDocument ? start : nil, actions: frameActions)
  }

  /// The start of the accepted frame at `timeSeconds` with what changed since it ended; nil when
  /// the last accepted frame was at another instant.
  private func repeatedFrameStart(at timeSeconds: TimeInterval) -> WalkState? {
    guard let frameStart, let acceptedFrameEnd, acceptedFrameEnd.time == timeSeconds else {
      return nil
    }

    return frameStart.replaying(changesFrom: acceptedFrameEnd.state, to: WalkState(of: self))
  }

  /// `resolveFrame`'s walks from `start`, and its paint at the laid-out sizes when it
  /// `runsDocument`.
  private func walkFrame(
    from start: WalkState, measuredComponents: [Int: NativeSwiftMeasuredSize],
    resolveAnimatedValues: Bool, runsDocument: Bool
  ) throws {
    let valuesBeforeTheWalk = document.readsALaterWrite ? ValueTables(of: self) : nil
    // A step reading an unmeasured component or a later step's output can divide by zero; it
    // keeps its last value, and the rerun throws if it still fails.
    let bindsComponentValues = !document.componentValues.isEmpty
    let mayWait = bindsComponentValues || document.floatExpressionsReadForward
    var stepFailedWaiting = false
    try applyResolutionSteps(resolveAnimatedValues: resolveAnimatedValues) { error in
      guard mayWait else { throw error }
      stepFailedWaiting = true
    }
    // A settle pass, as Kotlin's `RcSettledLayout` runs on first layout; after it, a moved
    // component value reruns only its readers, as AndroidX re-applies the dirty operations.
    let isFirstLayout = publishedComponentValues.contains(nil)
    let componentValueMoved = bindsComponentValues && publishComponentValues(measuredComponents)
    if isFirstLayout && componentValueMoved || stepFailedWaiting {
      try rewalk(from: start, resolveAnimatedValues: resolveAnimatedValues)
    } else if componentValueMoved {
      for index in document.componentValueReaders {
        guard walkApplies(document.resolutionSteps[index]) else { continue }
        try applyStep(document.resolutionSteps[index], resolveAnimatedValues: resolveAnimatedValues)
      }
    }
    if runsDocument, advanceParticles(timeSeconds: frameTimeSeconds) {
      try reapplyResolutionSteps()
    }
    lastWalkMovedAValue = valuesBeforeTheWalk.map { $0 != ValueTables(of: self) } ?? false
    if runsDocument, document.componentPaintPlan.paintsAfterTheWalk {
      let pass = paintPass(from: start, showing: [:])
      (framePaints, frameDraws) = (pass.framePaints, pass.frameDraws)
    }
    if resolveAnimatedValues { resolvedFrameTime = frameTimeSeconds }
  }

  /// The frame's walk again from `start` with the frame's component values: the settle walk, then
  /// every step in wire order, so a forward read and a counter show what one walk gives.
  private func rewalk(from start: WalkState, resolveAnimatedValues: Bool) throws {
    start.restore(into: self)
    storePublishedComponentValues()
    if let frameActions {
      self.frameActions = FrameActions(of: document, producesEffects: frameActions.producesEffects)
    }
    applySettleWalk(document.componentPaintPlan.settleWalk) { index in
      let step = document.resolutionSteps[index]
      guard walkApplies(step) else { return }
      // The wire-order walk after it throws if the step still fails.
      try? applyStep(step, resolveAnimatedValues: resolveAnimatedValues)
    }
    try reapplyResolutionSteps(resolveAnimatedValues: resolveAnimatedValues)
  }

  /// What the particle systems last published to their variables.
  private func particleVariableValues() -> [(variableID: Int, values: TableValues)] {
    particleSystems.values.flatMap { system in
      system.variableIDs.map { ($0, TableValues(of: $0, in: self)) }
    }
  }

  /// Gives the session `state` with the particle variables `particles`: the particle runtimes
  /// advance once an instant, outside the walk.
  private func restore(
    _ state: WalkState, keepingParticles particles: [(variableID: Int, values: TableValues)]
  ) {
    state.restore(into: self)
    for particle in particles { particle.values.store(at: particle.variableID, in: self) }
  }

  /// Stores what the frame's `publishComponentValues` gave each binding.
  private func storePublishedComponentValues() {
    for (binding, published) in zip(document.componentValues, publishedComponentValues) {
      if let published { storeComponentValue(binding.valueID, published) }
    }
  }

  /// Makes `frame` the session's: paint passes and a repeat of its instant start from its start
  /// state, and its first runs of `RUN_ACTION` and their effects count.
  func accept(_ frame: ResolvedFrame) {
    guard let start = frame.start else { return }

    frameStart = start
    acceptedFrameEnd = (frame.timeSeconds, WalkState(of: self))
    guard let actions = frame.actions, actions.producesEffects else { return }

    pendingFrameEffects = actions.effects
  }

  /// Gives the session back the walk state and runtimes before `frame`, which it does not keep:
  /// its snapshot failed, or the walk only read values for a host call.
  func reject(_ frame: ResolvedFrame) {
    frame.before.restore(into: self)
    frame.runtimesBefore.restore(into: self)
    invalidateResolution()
  }

  /// AndroidX's load-time DATA pass (eea249910d72 CoreDocument.java:1596-1621): every step once in
  /// wire order except paint operations, which do nothing outside PAINT mode
  /// (PaintOperation.java:33). A step that fails keeps its value, as the first frame reruns it.
  func applyDataPass() {
    for step in document.resolutionSteps {
      switch step {
      case .draw, .paintData, .imageSize, .colorAttribute, .timeAttribute, .runAction: continue
      default: try? applyStep(step, resolveAnimatedValues: false)
      }
    }
  }

  /// Every step again at the same instant, without `beginFrame`, as Kotlin's settle pass does. A
  /// walk outside a frame (an event's) runs no `RUN_ACTION`, as no `frameActions` exists then.
  func reapplyResolutionSteps(resolveAnimatedValues: Bool = true) throws {
    try applyResolutionSteps(resolveAnimatedValues: resolveAnimatedValues) { throw $0 }
  }

  /// Every step once in wire order but canvas draws and `PaintData`, which the paint passes
  /// resolve.
  private func applyResolutionSteps(
    resolveAnimatedValues: Bool, onFailure: (any Error) throws -> Void
  ) rethrows {
    // Indices into a local array: a `for in` copies each step, 10% of a 1000-step walk.
    let steps = document.resolutionSteps
    for index in steps.indices {
      guard walkApplies(steps[index]) else { continue }
      do {
        try applyStep(steps[index], resolveAnimatedValues: resolveAnimatedValues)
      } catch {
        try onFailure(error)
      }
    }
  }

  /// Whether a walk applies `step`: all but the canvas draws and `PaintData` that the paint passes
  /// resolve, unless the document draws at its root.
  private func walkApplies(_ step: ParsedResolutionStep) -> Bool {
    document.drawsAtRoot || !step.isCanvasRead
  }

  /// A copy of the session at `start` with `showing`'s sizes, after the frame's walk ran again on
  /// it (settle walk, then wire order; `RUN_ACTION` once, no effects). It never touches `self`.
  func paintPass(
    from start: WalkState, showing shownComponents: [Int: NativeSwiftMeasuredSize]
  ) -> NativeSwiftDocumentSession {
    let pass = NativeSwiftDocumentSession(copying: self, detachingParticles: false)
    pass.restore(start, keepingParticles: particleVariableValues())
    for (valueID, size) in pass.shownComponentValues(shownComponents) {
      pass.storeComponentValue(valueID, size)
    }
    pass.frameActions = FrameActions(of: document, producesEffects: false)
    let steps = document.resolutionSteps
    pass.applySettleWalk(document.componentPaintPlan.settleWalk) {
      pass.applyPaintStep(steps[$0])
    }
    for index in steps.indices { pass.applyPaintStep(steps[index]) }
    return pass
  }

  /// `walk`'s steps through `apply`, each reading the writes it sees in wire order: what runs in
  /// wire order leave once nothing moves.
  func applySettleWalk(_ walk: ParsedDependencyOrderWalk, apply: (Int) -> Void) {
    guard !walk.steps.isEmpty else { return }
    var keptWrites = [TableValues?](repeating: nil, count: walk.slotCount)
    for step in walk.steps {
      for (valueID, slot) in step.restoredReads { keptWrites[slot]?.store(at: valueID, in: self) }
      apply(step.index)
      for (valueID, slot) in step.keptWrites {
        keptWrites[slot] = TableValues(of: valueID, in: self)
      }
    }
    for (valueID, slot) in walk.restoredEnds { keptWrites[slot]?.store(at: valueID, in: self) }
  }

  /// A step of a paint pass, animations held still. A throw keeps the value the step had: the frame
  /// ran the step without one, so the shown size caused it, as Swift refuses a non-finite result
  /// AndroidX stores.
  func applyPaintStep(_ step: ParsedResolutionStep) {
    try? applyStep(step, resolveAnimatedValues: false)
  }

  /// Called after any write the steps read (host, action, theme, density): both caches are stale.
  func invalidateResolution() {
    staticSnapshotCache = nil
    resolvedFrameTime = nil
  }

  /// For a conformance read: reuses the last wall clock and measurements so the read does not
  /// disturb the document.
  func resolveUnlessResolved(at timeSeconds: TimeInterval) throws {
    guard resolvedFrameTime != timeSeconds else { return }
    try resolveFrame(
      timeSeconds: timeSeconds, wallClock: frameWallClock,
      measuredComponents: lastMeasuredComponents)
    staticSnapshotCache = nil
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
    loadSystem(System.continuousSeconds, secondsWithinHour ?? animationTime)
    loadSystem(System.timeInSeconds, fields.map { Float($0.secondOfHour) })
    loadSystem(
      System.timeInMinutes, fields.map { Float($0.hour * Self.minutesPerHour + $0.minute) })
    loadSystem(System.timeInHours, fields.map { Float($0.hour) })
    loadSystem(System.calendarMonth, fields.map { Float($0.month) })
    loadSystem(System.offsetToUTC, wallClock.map { Float($0.offsetSeconds) })
    loadSystem(System.weekDay, fields.map { Float($0.isoDayOfWeek) })
    loadSystem(System.dayOfMonth, fields.map { Float($0.dayOfMonth) })
    loadSystem(System.dayOfYear, fields.map { Float($0.dayOfYear) })
    loadSystem(System.year, fields.map { Float($0.year) })
    loadSystem(System.animationTime, animationTime)
    loadHostDensity()
    // An integer the player owns, so both views; unset without a wall clock, like the calendar.
    if let wallClock {
      if !claimedSystemIDs.contains(System.epochSecond) {
        let epochSeconds = NativeSwiftWallClock.floorDiv(
          wallClock.epochMillis, Self.millisecondsPerSecond)
        setInteger(System.epochSecond, Int(epochSeconds))
      }
    } else {
      loadSystem(System.epochSecond, nil)
    }
  }

  /// `RcPlayerState.loadHostDensity`: always set, as an unset density reads 0 and a
  /// `RemoteDensity.Host` document divides by it.
  func loadHostDensity() {
    typealias System = NativeSwiftSystemVariables
    loadSystem(System.density, hostDensity)
    loadSystem(System.fontSize, System.defaultFontSizeSp * hostFontScale * hostDensity)
  }

  /// `RcPlayerState.loadSystem`: a float only; a claimed id is left alone.
  private func loadSystem(_ id: Int, _ value: Float?) {
    guard !claimedSystemIDs.contains(id) else { return }
    floats[id] = value
    integers.removeValue(forKey: id)
  }

  /// `RcPlayerState.applyContentStateOperation`, except that a missing lookup target keeps the
  /// output and a text index clamps (Kotlin refuses both), and `THEME` markers scope nothing.
  /// PaintData and draw steps write `framePaints` and `frameDraws`.
  func applyStep(_ step: ParsedResolutionStep, resolveAnimatedValues: Bool = true) throws {
    switch step {
    case .floatExpression(let expression):
      try applyFloatExpression(expression, resolveAnimatedValues: resolveAnimatedValues)
    case .integerExpression(let outputID, let expression):
      guard !overriddenIntegers.contains(outputID) else { return }
      setInteger(outputID, try evaluateInteger(expression))
    case .colorExpression(let expression):
      if let color = color(of: expression) { setColor(expression.outputID, color) }
    case .colorTheme(let outputID, let light, let dark):
      // Kotlin's `applyColorTheme` picks dark for anything but light; an unspecified theme stays
      // light here (see `setRequestedTheme`).
      setColor(outputID, requestedTheme == NativeSwiftTheme.dark ? dark : light)
    case .colorAttribute(let attribute):
      let color = colors[attribute.colorID] ?? 0
      setFloat(attribute.outputID, NativeSwiftColorMath.colorAttribute(attribute.type, of: color))
    case .imageSize(let outputID, let size):
      setFloat(outputID, size)
    case .idLookup(let lookup):
      guard let listedIDs = document.idLists[lookup.listID] else { return }
      let position = NativeSwiftFloatExpression.resolve(lookup.index, values: floats)
      let index = nativeSwiftClampedInt(position)
      if listedIDs.indices.contains(index) { setInteger(lookup.outputID, listedIDs[index]) }
    case .dataMapLookup(let lookup):
      try applyDataMapLookup(lookup)
    case .text(let operation):
      applyTextOperation(operation)
    case .textLength(let length):
      // An unproduced text reads as empty, as in Kotlin.
      setFloat(length.outputID, Float(texts[length.textID]?.utf16.count ?? 0))
    case .timeAttribute(let attribute):
      applyTimeAttribute(attribute)
    case .matrixVectorMath(let operation):
      applyMatrixVectorMath(operation)
    case .paintData(let step):
      framePaints[step.ordinal] = Result {
        guard var paint = try step.previous.flatMap({ framePaints[$0] })?.get() else {
          return step.paint
        }
        try ParsedPaint.apply(bundle: step.words, to: &paint, offset: step.offset)
        return paint
      }.map { $0.fixed(values: floats, colors: colors, matrices: matrixValues) }
    case .matrixExpression(let expression):
      matrixValues[expression.id] = NativeSwiftMatrixExpression.evaluate4x4(
        expression, values: floats)
    case .constant(let constant):
      applyCanvasConstant(constant)
    case .draw(let draw):
      frameDraws[draw.ordinal] = Result {
        try resolvedDrawCommand(draw.commandIndex, of: draw.node, values: floats, colors: colors)
      }
    case .runAction(let index, let actions):
      try runFrameAction(
        at: index, actions, of: step, resolveAnimatedValues: resolveAnimatedValues)
    }
  }

  /// Runs `RUN_ACTION` `index` while `frameActions` exists. A rerun in the same walk starts from
  /// the values before the first run and adds no effects, as AndroidX runs it once a paint; a run
  /// that throws leaves no writes.
  private func runFrameAction(
    at index: Int, _ actions: [ParsedAction], of step: ParsedResolutionStep,
    resolveAnimatedValues: Bool
  ) throws {
    guard let frameActions else { return }
    let writesOfFinishedRun = frameActions.writesBeforeFirstRun[index]
    let before = writesOfFinishedRun ?? RunActionWrites(of: step, in: self)
    if writesOfFinishedRun != nil { before.restore(into: self) }
    do {
      let events = try run(
        actions, resolveAnimatedValues: resolveAnimatedValues,
        producesEffects: frameActions.producesEffects && writesOfFinishedRun == nil)
      guard writesOfFinishedRun == nil else { return }
      self.frameActions?.effects += events
      self.frameActions?.writesBeforeFirstRun[index] = before
    } catch {
      before.restore(into: self)
      throw error
    }
  }

  /// Kept out of `applyStep`: the wall clock's `TimeZone` has a run-time size, so inlining would
  /// make every step's stack frame dynamically sized.
  @inline(never)
  private func applyTimeAttribute(_ attribute: ParsedTimeAttribute) {
    if let interval = timeAttribute(
      attribute, timeSeconds: frameTimeSeconds, wallClock: frameWallClock)
    {
      setFloat(attribute.outputID, interval)
    } else if frameWallClock == nil {
      // No wall clock: unset, like the calendar.
      floats[attribute.outputID] = nil
      integers[attribute.outputID] = nil
    }
  }

  /// `RcPlayerState.applyFloatExpression`: an id a document action wrote is left as written.
  private func applyFloatExpression(
    _ expression: ParsedFloatExpression, resolveAnimatedValues: Bool = true
  ) throws {
    guard !overriddenFloats.contains(expression.id) else { return }
    setFloat(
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
      let eased = floatAnimationRuntimes[expression.id]?.lastEasedValue
    {
      return eased
    }
    let target = try NativeSwiftFloatExpression.evaluate(
      expression.words, values: floats, opcode: expression.opcode, offset: expression.offset)
    guard resolveAnimatedValues, isAnimated else { return target }
    return try animationRuntime(for: expression).evaluate(
      target: target, at: Float(frameTimeSeconds))
  }

  /// `RcPlayerState.applyDataOperation` for a data-map lookup; a missing key or map keeps the
  /// output.
  private func applyDataMapLookup(_ lookup: ParsedDataMapLookup) throws {
    guard let key = texts[lookup.keyTextID], let entry = document.dataMaps[lookup.mapID]?[key]
    else { return }
    switch entry.type {
    case NativeSwiftDataMapType.string:
      if let mappedText = texts[entry.valueID] {
        writeText(textID: lookup.outputID, text: mappedText)
      }
    case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
      setInteger(lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
    case NativeSwiftDataMapType.float:
      storeFloat(lookup.outputID, floats[entry.valueID] ?? 0)
    default:
      throw NativeSwiftCoreError.malformed(offset: lookup.offset, reason: "Unknown data-map type")
    }
  }

  /// `RcPlayerState.applyMatrixVectorMath`; a perspective divide by zero keeps the outputs.
  /// Allocates four arrays of at most four floats per step.
  private func applyMatrixVectorMath(_ operation: ParsedMatrixVectorMath) {
    guard let matrix = resolvedMatrix(operation.matrixID, values: floats) else { return }
    // `matrix` is a row-major 4x4.
    func entry(_ row: Int, _ column: Int) -> Float { matrix[row * 4 + column] }
    let input = operation.inputWords.map { NativeSwiftFloatExpression.resolve($0, values: floats) }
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
    for (outputID, value) in zip(operation.outputIDs, output) { setFloat(outputID, value) }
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
      let measuredSize = measuredComponents[binding.componentID].map {
        isWidth ? $0.width : $0.height
      }
      if let measuredSize, Self.isSize(measuredSize) {
        // A non-finite or negative measurement would stick in the live store, so it is ignored.
        componentSize = measuredSize
      } else if let node = document.nodes[binding.componentID] {
        if document.layoutReadsComponentValues { estimates.removeAll(keepingCapacity: true) }
        componentSize = estimatedDimension(
          of: node.parent ?? node, type: binding.type, available: documentSize, values: floats,
          estimates: &estimates)
      } else {
        // As in Kotlin: an unknown component resolves to the document's size, not unset.
        componentSize = documentSize
      }
      publishedComponentValues[index] = componentSize
      changed = storeComponentValue(binding.valueID, componentSize) || changed
    }
    return changed
  }

  /// What a paint pass writes at each binding: a shown component's shown size, any other's what
  /// the frame's `publishComponentValues` gave it, not an estimate from this frame's final values;
  /// an id an action wrote keeps its value.
  func shownComponentValues(
    _ shownComponents: [Int: NativeSwiftMeasuredSize]
  ) -> [(valueID: Int, size: Float)] {
    zip(document.componentValues, publishedComponentValues).compactMap { binding, published in
      guard !overriddenFloats.contains(binding.valueID) else { return nil }

      let shownDimension = shownComponents[binding.componentID].map {
        binding.type == NativeSwiftComponentValueType.width ? $0.width : $0.height
      }
      let shownSize = shownDimension.flatMap { Self.isSize($0) ? $0 : nil }
      return (shownSize ?? published).map { (binding.valueID, $0) }
    }
  }

  /// Stores a component value unless `valueID` already holds its bits; returns whether it moved.
  @discardableResult
  func storeComponentValue(_ valueID: Int, _ value: Float) -> Bool {
    guard floats[valueID]?.bitPattern != value.bitPattern else { return false }
    storeFloat(valueID, value)
    return true
  }

  /// Whether a measured dimension is finite and not negative.
  static func isSize(_ dimension: Float) -> Bool { dimension.isFinite && dimension >= 0 }

  private func resolvedMatrix(_ id: Int, values: [Int: Float]) -> [Float]? {
    if let constant = document.matrixConstants[id] {
      if constant.values.count == 16 { return constant.values }
      guard constant.values.count == 9 else { return nil }
      let v = constant.values
      return [v[0], v[1], 0, v[2], v[3], v[4], 0, v[5], v[6], v[7], v[8], 0, 0, 0, 0, 1]
    }
    // Read before its step first ran (a forward read on the first walk): evaluated here.
    return matrixValues[id]
      ?? document.matrixExpressions[id].flatMap {
        NativeSwiftMatrixExpression.evaluate4x4($0, values: values)
      }
  }

  /// A data constant in canvas content, re-applied as AndroidX's `apply` does each paint, unless a
  /// host or an action has written the id since.
  private func applyCanvasConstant(_ constant: ParsedCanvasConstant) {
    switch constant {
    case .float(let floatID, let constantValue):
      guard !writtenFloatIDs.contains(floatID), !overriddenFloats.contains(floatID) else { return }
      writeFloatViews(variableID: floatID, value: constantValue)
    case .integer(let integerID, let constantValue):
      guard !writtenIntegerAndTextIDs.contains(integerID), !overriddenIntegers.contains(integerID)
      else { return }
      setInteger(integerID, constantValue)
    case .color(let colorID, let argb):
      setColor(colorID, argb)
    case .text(let textID, let text):
      guard !writtenIntegerAndTextIDs.contains(textID), textOverrides[textID] == nil else { return }
      writeText(textID: textID, text: text)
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

  /// Returns whether the systems advanced, which they do once per frame instant.
  @discardableResult
  func advanceParticles(timeSeconds: TimeInterval) -> Bool {
    guard !document.particleOperations.isEmpty, lastParticleFrameTime != timeSeconds else {
      return false
    }
    lastParticleFrameTime = timeSeconds
    for definition in document.particleDefinitions where particleSystems[definition.id] == nil {
      particleSystems[definition.id] = NativeSwiftParticleSystemRuntime(
        definition: definition, values: floats)
    }
    particleCompareFired = false
    // Wire order, each seeing what the ones before it left; registers go through `setFloat`, as in
    // the reference runtime.
    for operation in document.particleOperations {
      switch operation {
      case .loop(let loop):
        guard let system = particleSystems[loop.id] else { continue }
        system.advance(loop: loop, baseValues: floats)
        // The ordinary resolver sees the latest particle while drawing a loop body. UIKit's loop
        // renderer replaces these for each child; publishing the last value is still the
        // reference's externally observable register state when no loop child is painted.
        for (index, variableID) in system.variableIDs.enumerated() {
          setFloat(variableID, system.particles.last?[index] ?? 0)
        }
      case .compare(let compare):
        guard let system = particleSystems[compare.id] else { continue }
        let result = system.compare(compare, baseValues: floats)
        particleCompareFired = particleCompareFired || result.fired
        // As with a loop, the registers keep the last particle the comparison loaded. Its body is
        // drawn once, against them, whether or not anything passed; the reference draws it once
        // per particle (or pair) that passes.
        guard let published = result.published else { continue }
        for (index, variableID) in system.variableIDs.enumerated() {
          setFloat(variableID, published[index])
        }
      }
    }
    staticSnapshotCache = nil
    return true
  }

  /// A `TextSubtext` length that takes the rest of the text (`TextSubtext.java:141`).
  private static let subtextToEnd = -1

  /// `RcPlayerState.applyTextOperation`; a text not yet produced reads as empty.
  func applyTextOperation(_ operation: ParsedTextOperation) {
    switch operation {
    case .fromFloat(let conversion):
      let number = NativeSwiftFloatExpression.resolve(conversion.value, values: floats)
      let formatted = NativeSwiftTextFormatter.format(
        number, digitsBefore: conversion.digitsBefore, digitsAfter: conversion.digitsAfter,
        flags: conversion.flags)
      writeText(textID: conversion.outputID, text: formatted)
    case .merge(let merge):
      writeText(
        textID: merge.outputID, text: (texts[merge.leftID] ?? "") + (texts[merge.rightID] ?? ""))
    case .lookupInt(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let index = (integers[lookup.indexID] ?? 0).clamped(to: textIDs.indices)
      writeText(textID: lookup.outputID, text: texts[textIDs[index]] ?? "")
    case .lookup(let lookup):
      guard let textIDs = document.idLists[lookup.listID], !textIDs.isEmpty else { return }
      let position = NativeSwiftFloatExpression.resolve(lookup.index, values: floats)
      let index = nativeSwiftClampedInt(position).clamped(to: textIDs.indices)
      writeText(textID: lookup.outputID, text: texts[textIDs[index]] ?? "")
    case .transform(let transform):
      resolveTextTransform(transform, values: floats)
    case .subtext(let subtext):
      // O(text length) per resolution.
      let units = Array((texts[subtext.textID] ?? "").utf16)
      let startPosition = NativeSwiftFloatExpression.resolve(subtext.start, values: floats)
      let start = nativeSwiftClampedInt(startPosition).clamped(to: 0...units.count)
      let lengthValue = NativeSwiftFloatExpression.resolve(subtext.length, values: floats)
      let length = nativeSwiftClampedInt(lengthValue)
      // Clamp against the remaining units before adding, so a saturated length cannot overflow.
      let end =
        length == Self.subtextToEnd
        ? units.count : start + length.clamped(to: 0...(units.count - start))
      writeText(
        textID: subtext.outputID, text: String(decoding: units[start..<end], as: UTF16.self))
    }
  }

  /// The protocol's slicing coordinates are UTF-16 code-unit offsets, as in Android's String.
  /// Decode the selected units directly instead of stepping Swift character indices, which would
  /// move differently for emoji and combining sequences.
  private func resolveTextTransform(_ transform: ParsedTextTransform, values: [Int: Float]) {
    let source = texts[transform.textID] ?? ""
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
      writeText(textID: transform.outputID, text: selected.lowercased())
    case NativeSwiftTextTransformOperation.uppercase:
      writeText(textID: transform.outputID, text: selected.uppercased())
    case NativeSwiftTextTransformOperation.trim:
      writeText(
        textID: transform.outputID, text: selected.trimmingCharacters(in: .whitespacesAndNewlines))
    case NativeSwiftTextTransformOperation.capitalizeWords:
      var startsWord = true
      let capitalized = selected.reduce(into: "") { result, character in
        result += startsWord ? String(character).uppercased() : String(character)
        startsWord = character.isWhitespace
      }
      writeText(textID: transform.outputID, text: capitalized)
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
      writeText(textID: transform.outputID, text: result)
    default: writeText(textID: transform.outputID, text: selected)
    }
  }

  /// `RcPlayerState.applyColorExpression`; nil for a mode the decoder would have refused.
  private func color(of expression: ParsedColorExpression) -> UInt32? {
    typealias Mode = NativeSwiftColorExpressionMode
    let mode = expression.mode
    func float(_ word: Int) -> Float {
      NativeSwiftFloatExpression.resolve(UInt32(bitPattern: Int32(word)), values: floats)
    }
    switch mode {
    case Mode.colorColorInterpolate...Mode.idIDInterpolate:
      // The interpolation modes are two bits: `idColorInterpolate` marks the first colour an id,
      // `colorIDInterpolate` the second, and `idIDInterpolate` both.
      func colorOperand(_ word: Int, isID: Bool) -> UInt32 {
        isID ? colors[word] ?? 0 : UInt32(bitPattern: Int32(word))
      }
      let first = colorOperand(expression.first, isID: mode & Mode.idColorInterpolate != 0)
      let second = colorOperand(expression.second, isID: mode & Mode.colorIDInterpolate != 0)
      return NativeSwiftColorMath.interpolateColor(first, second, tween: float(expression.third))
    case Mode.hsv...Mode.idARGB:
      let alpha: Float =
        switch mode {
        case Mode.hsv: Float(expression.alphaField) / AndroidXColorMath.maximum
        case Mode.argb: Float(expression.alphaField) / AndroidXColorMath.argbAlphaScale
        default: NativeSwiftFloatExpression.resolve(expression.alphaReferenceWord, values: floats)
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
