import Foundation

// One resolution: the system variables, then every resolution step in wire order.
extension NativeSwiftDocumentSession {
  // MARK: - Resolution (`RcPlayerState.beginFrame` + `applyLayoutContentStateOperations`)

  /// One resolution at `timeSeconds`: `beginFrame`, every step once in wire order against the live
  /// store, then the measured component values. No fixed point: a step that reads a later step's
  /// number or colour reads the previous resolution's value, as in Kotlin; a text reads the
  /// document's or a written one.
  ///
  /// Cost: O(steps + the expression words they evaluate), plus the component-value estimates; the
  /// steps run once more when a component value moved or a step failed waiting for a component
  /// value or a later step's output.
  private func resolveFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) throws {
    frameTimeSeconds = timeSeconds
    frameWallClock = wallClock
    // Only a resolution that finished counts for `resolveUnlessResolved`.
    resolvedFrameTime = nil
    beginFrame(timeSeconds: timeSeconds, wallClock: wallClock)
    // A step that reads a not-yet-measured component value or a later step's output can fail on a
    // zero divisor; it keeps its previous value and the second pass throws if it still fails.
    let bindsComponentValues = !document.componentValues.isEmpty
    let mayWait = bindsComponentValues || document.floatExpressionsReadForward
    var stepFailedWaiting = false
    for step in document.resolutionSteps {
      do {
        try applyStep(step)
      } catch {
        guard mayWait else { throw error }
        stepFailedWaiting = true
      }
    }
    if bindsComponentValues {
      // Kotlin's settle pass (`RcSettledLayout`) applies the operations again before drawing; here
      // it runs at once, and only when a measurement moved or a step failed waiting.
      if publishComponentValues(measuredComponents) || stepFailedWaiting {
        try reapplyResolutionSteps()
      }
    } else if stepFailedWaiting {
      try reapplyResolutionSteps()
    }
    resolvedFrameTime = timeSeconds
  }

  /// One resolution against the last measurements, then the `RUN_ACTION` bodies and particles,
  /// each followed by the steps once more so derived values are this frame's. With particles that
  /// is twice the steps' cost every frame, three times with run actions too.
  func resolveFrameAndRunDocument(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) throws {
    try resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: lastMeasuredComponents)
    if try runFrameActions(timeSeconds: timeSeconds) { try reapplyResolutionSteps() }
    if advanceParticles(timeSeconds: timeSeconds) { try reapplyResolutionSteps() }
  }

  /// Every step once more at the same instant, without a new `beginFrame`, as Kotlin's settle and
  /// draw passes apply the operations again after an input moved.
  func reapplyResolutionSteps() throws {
    for step in document.resolutionSteps { try applyStep(step) }
  }

  /// After a write the steps read (a host or action write, a theme, the density): the cached
  /// static frame is stale, and so is the last resolution for `resolveUnlessResolved`.
  func invalidateResolution() {
    staticSnapshotCache = nil
    resolvedFrameTime = nil
  }

  /// Resolves at `timeSeconds` for a conformance read unless the last finished resolution ran
  /// there, reusing the last wall clock and measurements so the read does not disturb the document.
  func resolveUnlessResolved(at timeSeconds: TimeInterval) throws {
    guard resolvedFrameTime != timeSeconds else { return }
    try resolveFrame(
      timeSeconds: timeSeconds, wallClock: frameWallClock,
      measuredComponents: lastMeasuredComponents)
    staticSnapshotCache = nil
  }

  /// `RcPlayerState.beginFrame`: texts reset to the document's plus the written ones, and the
  /// player's variables loaded. The first text write copies the table: O(the document's texts).
  func beginFrame(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) {
    texts = document.texts
    if !textOverrides.isEmpty { texts.merge(textOverrides) { _, written in written } }
    loadSystemVariables(timeSeconds: timeSeconds, wallClock: wallClock)
  }

  /// `RcPlayerState.loadSystemVariables`: each unclaimed system value as a float only, except
  /// `EPOCH_SECOND`, which a wall clock sets in both views.
  ///
  /// The animation clock is the host's logical timeline, which a capture can hold still. Without a
  /// wall clock the calendar is unset and `CONTINUOUS_SEC` falls back to the animation clock, so a
  /// document that animates off it still moves.
  private func loadSystemVariables(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) {
    typealias System = NativeSwiftSystemVariables
    let animationTime = Float(timeSeconds)
    let fields = wallClock?.fields
    let secondsWithinHour = fields.map {
      Float($0.secondOfHour) + Float($0.millisOfSecond) * 0.001
    }
    loadSystem(System.continuousSeconds, secondsWithinHour ?? animationTime)
    loadSystem(System.timeInSeconds, fields.map { Float($0.secondOfHour) })
    loadSystem(System.timeInMinutes, fields.map { Float($0.hour * 60 + $0.minute) })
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
        setInteger(
          System.epochSecond, Int(NativeSwiftWallClock.floorDiv(wallClock.epochMillis, 1000)))
      }
    } else {
      loadSystem(System.epochSecond, nil)
    }
  }

  /// `RcPlayerState.loadHostDensity`: the density and font size, which the player owes because an
  /// unset one reads 0 and a `RemoteDensity.Host` capture's `([33] 14.0 / [27] / 15.0 *)` would
  /// divide by zero.
  func loadHostDensity() {
    typealias System = NativeSwiftSystemVariables
    loadSystem(System.density, hostDensity)
    loadSystem(System.fontSize, System.defaultFontSizeSp * hostFontScale * hostDensity)
  }

  /// `RcPlayerState.loadSystem`: a float only, its integer view removed, unless the id is claimed.
  private func loadSystem(_ id: Int, _ value: Float?) {
    guard !claimedSystemIDs.contains(id) else { return }
    floats[id] = value
    integers.removeValue(forKey: id)
  }

  /// One step, as `RcPlayerState.applyContentStateOperation` applies it, except that a lookup with
  /// a missing list, index, map or key keeps its output and a text lookup clamps its index (Kotlin
  /// refuses the document), and `THEME` markers scope nothing (see `setRequestedTheme`).
  private func applyStep(_ step: ParsedResolutionStep) throws {
    switch step {
    case .floatExpression(let expression):
      try applyFloatExpression(expression)
    case .integerExpression(let id, let expression):
      guard !overriddenIntegers.contains(id) else { return }
      setInteger(id, try evaluateInteger(expression))
    case .colorExpression(let expression):
      if let color = color(of: expression) { setColor(expression.outputID, color) }
    case .colorTheme(let id, let light, let dark):
      // Light unless dark is asked for. Kotlin's `applyColorTheme` picks dark for anything but
      // light; this core keeps an unspecified theme light, a decision `setRequestedTheme` records.
      setColor(id, requestedTheme == NativeSwiftTheme.dark ? dark : light)
    case .colorAttribute(let attribute):
      setFloat(
        attribute.outputID, NativeSwiftColorMath.colorAttribute(attribute.type, of: colors[attribute.colorID] ?? 0))
    case .imageSize(let id, let value):
      setFloat(id, value)
    case .idLookup(let lookup):
      // A list that does not exist, or an index outside it, leaves the slot as it was.
      guard let ids = document.idLists[lookup.listID] else { return }
      let position = NativeSwiftFloatExpression.resolve(lookup.index, values: floats)
      let index = nativeSwiftClampedInt(position)
      if ids.indices.contains(index) { setInteger(lookup.outputID, ids[index]) }
    case .dataMapLookup(let lookup):
      try applyDataMapLookup(lookup)
    case .text(let operation):
      applyTextOperation(operation)
    case .textLength(let length):
      // A text nothing produced reads as empty, as the reference's text operations read it.
      setFloat(length.outputID, Float(texts[length.textID]?.utf16.count ?? 0))
    case .timeAttribute(let attribute):
      applyTimeAttribute(attribute)
    case .matrixVectorMath(let operation):
      applyMatrixVectorMath(operation)
    }
  }

  /// A `TIME_ATTRIBUTE` step, never inlined into `applyStep`: the wall clock holds a `TimeZone`,
  /// whose size Apple's Foundation only knows at run time, so inlined it would make every step's
  /// stack frame dynamically sized.
  @inline(never)
  private func applyTimeAttribute(_ attribute: ParsedTimeAttribute) {
    if let value = timeAttribute(
      attribute, timeSeconds: frameTimeSeconds, wallClock: frameWallClock)
    {
      setFloat(attribute.outputID, value)
    } else if frameWallClock == nil {
      // Nothing to measure from without a wall clock: unset, as the calendar is then.
      floats[attribute.outputID] = nil
      integers[attribute.outputID] = nil
    }
  }

  /// `RcPlayerState.applyFloatExpression`: an id a document action wrote is left as written;
  /// otherwise the expression, eased by its animation when it has one, is the id's value.
  private func applyFloatExpression(_ expression: ParsedFloatExpression) throws {
    guard !overriddenFloats.contains(expression.id) else { return }
    setFloat(expression.id, try evaluatedFloat(expression))
  }

  /// The value `expression` gives now: its words over the live floats, eased by its animation at
  /// the resolution's instant when it has one.
  func evaluatedFloat(_ expression: ParsedFloatExpression) throws -> Float {
    let target = try NativeSwiftFloatExpression.evaluate(
      expression.words, values: floats, opcode: expression.opcode, offset: expression.offset)
    guard expression.animationWords != nil else { return target }
    return try animationRuntime(for: expression).evaluate(
      target: target, at: Float(frameTimeSeconds))
  }

  /// `RcPlayerState.applyDataOperation` for a data-map lookup: the entry the key text names, in its
  /// own type. A key or map that is missing leaves the output as it was.
  private func applyDataMapLookup(_ lookup: ParsedDataMapLookup) throws {
    guard let key = texts[lookup.keyTextID], let entry = document.dataMaps[lookup.mapID]?[key]
    else { return }
    switch entry.type {
    case NativeSwiftDataMapType.string:
      if let value = texts[entry.valueID] { texts[lookup.outputID] = value }
    case NativeSwiftDataMapType.int, NativeSwiftDataMapType.long, NativeSwiftDataMapType.boolean:
      setInteger(lookup.outputID, dataMapInteger(type: entry.type, valueID: entry.valueID))
    case NativeSwiftDataMapType.float:
      storeFloat(lookup.outputID, floats[entry.valueID] ?? 0)
    default:
      throw NativeSwiftCoreError.malformed(offset: lookup.offset, reason: "Unknown data-map type")
    }
  }

  /// `RcPlayerState.applyMatrixVectorMath`. A perspective divide by zero leaves the outputs as
  /// they were. Four small arrays per step and resolution, at most four values each.
  private func applyMatrixVectorMath(_ operation: ParsedMatrixVectorMath) {
    guard let matrix = resolvedMatrix(operation.matrixID, values: floats) else { return }
    // `matrix` is a row-major 4x4.
    func entry(_ row: Int, _ column: Int) -> Float { matrix[row * 4 + column] }
    let input = operation.inputWords.map { NativeSwiftFloatExpression.resolve($0, values: floats) }
    var output = [Float](repeating: 0, count: operation.outputIDs.count)
    if operation.type == NativeSwiftMatrixVectorMathType.multiply {
      for row in output.indices {
        var value = entry(row, 3)
        for column in input.indices { value += entry(row, column) * input[column] }
        output[row] = value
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

  /// Publishes each component value from the host's measurement, or this core's own estimate of
  /// the component when there is none, as `RcPlayerState.publishComponentValues` does: stored only
  /// when it moved. Returns whether any moved.
  private func publishComponentValues(
    _ measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) -> Bool {
    var changed = false
    // Subtree estimates are pure in (node, dimension) for one `floats` table, so they are shared
    // across bindings -- a parent and child both bound, or a width and height binding on one node,
    // walk the same subtree. A binding writes `floats`, though, so when any layout word reads a
    // bound value the table is dropped before each binding's estimate instead.
    var estimates: [NativeSwiftEstimateKey: Float] = [:]
    for binding in document.componentValues {
      // Width and height are the only two types the decoder accepts, and the two a host reports.
      let isWidth = binding.type == NativeSwiftComponentValueType.width
      let documentSize = Float(isWidth ? document.width : document.height)
      let value: Float
      let measuredSize = measuredComponents[binding.componentID].map {
        isWidth ? $0.width : $0.height
      }
      if let measuredSize, measuredSize.isFinite, measuredSize >= 0 {
        // A real measurement wins over any estimate; a non-finite or negative one would stick in
        // the live store, so it is ignored.
        value = measuredSize
      } else if let node = document.nodes[binding.componentID] {
        if document.layoutReadsComponentValues { estimates.removeAll(keepingCapacity: true) }
        value = estimatedDimension(
          of: node.parent ?? node, type: binding.type, available: documentSize, values: floats,
          estimates: &estimates)
      } else {
        // Matching the reference player: a binding to a component this document does not describe
        // resolves to the document's own size, rather than leaving the id unset and taking every
        // expression built on it down with it.
        value = documentSize
      }
      guard floats[binding.valueID]?.bitPattern != value.bitPattern else { continue }
      storeFloat(binding.valueID, value)
      changed = true
    }
    return changed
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
    // Loops and comparisons run in wire order, each seeing what the ones before it left. A
    // particle register is published through `setFloat`, as the reference's runtime does: both
    // numeric views, over whatever an earlier write left there.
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

  /// `RcPlayerState.applyTextOperation`: one text producer against the live store. A text not
  /// (yet) produced reads as empty.
  func applyTextOperation(_ operation: ParsedTextOperation) {
    switch operation {
    case .fromFloat(let conversion):
      let value = NativeSwiftFloatExpression.resolve(conversion.value, values: floats)
      texts[conversion.outputID] = NativeSwiftTextFormatter.format(
        value, digitsBefore: conversion.digitsBefore, digitsAfter: conversion.digitsAfter,
        flags: conversion.flags)
    case .merge(let merge):
      texts[merge.outputID] = (texts[merge.leftID] ?? "") + (texts[merge.rightID] ?? "")
    case .lookupInt(let lookup):
      guard let ids = document.idLists[lookup.listID], !ids.isEmpty else { return }
      let index = (integers[lookup.indexID] ?? 0).clamped(to: ids.indices)
      texts[lookup.outputID] = texts[ids[index]] ?? ""
    case .lookup(let lookup):
      guard let ids = document.idLists[lookup.listID], !ids.isEmpty else { return }
      let position = NativeSwiftFloatExpression.resolve(lookup.index, values: floats)
      let index = nativeSwiftClampedInt(position).clamped(to: ids.indices)
      texts[lookup.outputID] = texts[ids[index]] ?? ""
    case .transform(let transform):
      resolveTextTransform(transform, values: floats)
    case .subtext(let subtext):
      // O(the text's length) per resolution, as the text itself is rebuilt each one.
      let units = Array((texts[subtext.textID] ?? "").utf16)
      let startPosition = NativeSwiftFloatExpression.resolve(subtext.start, values: floats)
      let start = nativeSwiftClampedInt(startPosition).clamped(to: 0...units.count)
      let lengthValue = NativeSwiftFloatExpression.resolve(subtext.length, values: floats)
      let length = nativeSwiftClampedInt(lengthValue)
      // Clamp against the remaining units before adding, so a saturated length cannot overflow.
      let end =
        length == Self.subtextToEnd
        ? units.count : start + length.clamped(to: 0...(units.count - start))
      texts[subtext.outputID] = String(decoding: units[start..<end], as: UTF16.self)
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

  /// `RcPlayerState.applyColorExpression`: the colour an expression computes from the live
  /// colours and floats, or nil for a mode the decoder would have refused.
  private func color(of expression: ParsedColorExpression) -> UInt32? {
    typealias Mode = NativeSwiftColorExpressionMode
    let mode = expression.modeAndAlpha & 0xff
    func float(_ word: Int) -> Float {
      NativeSwiftFloatExpression.resolve(UInt32(bitPattern: Int32(word)), values: floats)
    }
    switch mode {
    case Mode.colorColorInterpolate...Mode.idIDInterpolate:
      // The interpolation modes are two bits: `idColorInterpolate` marks the first colour an id,
      // `colorIDInterpolate` the second, and `idIDInterpolate` both.
      /// The live colour at `word` when `isID`, else `word` as a literal ARGB colour.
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
        ? NativeSwiftColorMath.hsvColor(alpha: alpha, hue: first, saturation: second, brightness: third)
        : NativeSwiftColorMath.argbColor(alpha: alpha, red: first, green: second, blue: third)
    default: return nil
    }
  }
}
