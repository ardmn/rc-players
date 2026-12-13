import Foundation

extension NativeSwiftDocumentSession {
  // MARK: - Resolution (`RcPlayerState.beginFrame` + `applyLayoutContentStateOperations`)

  /// Every step once in wire order, as Kotlin: a step reading a later step's output sees the last
  /// resolution's value. O(steps + expression words); rerun once when a component value moved or
  /// a step failed waiting on one or on a later step.
  func resolveFrame(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
    measuredComponents: [Int: NativeSwiftMeasuredSize],
    resolveAnimatedValues: Bool = true
  ) throws {
    frameTimeSeconds = timeSeconds
    frameWallClock = wallClock
    // Only a resolution that finished counts for `resolveUnlessResolved`.
    resolvedFrameTime = nil
    beginFrame(timeSeconds: timeSeconds, wallClock: wallClock)
    // A step reading an unmeasured component or a later step's output can divide by zero; it
    // keeps its last value, and the rerun throws if it still fails.
    let bindsComponentValues = !document.componentValues.isEmpty
    let mayWait = bindsComponentValues || document.floatExpressionsReadForward
    var stepFailedWaiting = false
    for step in document.resolutionSteps {
      do {
        try applyStep(step, resolveAnimatedValues: resolveAnimatedValues)
      } catch {
        guard mayWait else { throw error }
        stepFailedWaiting = true
      }
    }
    // A settle pass, as Kotlin's `RcSettledLayout` runs on first layout, on any frame where a
    // component value moved or a step failed waiting.
    let componentValueMoved = bindsComponentValues && publishComponentValues(measuredComponents)
    if componentValueMoved || stepFailedWaiting {
      try reapplyResolutionSteps(resolveAnimatedValues: resolveAnimatedValues)
    }
    if resolveAnimatedValues { resolvedFrameTime = timeSeconds }
  }

  /// Resolves, then runs `RUN_ACTION` bodies and particles, each followed by a step rerun so
  /// derived values are this frame's: up to four times the steps' cost per frame.
  func resolveFrameAndRunDocument(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?
  ) throws {
    try resolveFrame(
      timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: lastMeasuredComponents)
    if try runFrameActions(timeSeconds: timeSeconds) { try reapplyResolutionSteps() }
    if advanceParticles(timeSeconds: timeSeconds) { try reapplyResolutionSteps() }
  }

  /// Every step again at the same instant, without `beginFrame`, as Kotlin's settle pass does.
  func reapplyResolutionSteps(resolveAnimatedValues: Bool = true) throws {
    for step in document.resolutionSteps {
      try applyStep(step, resolveAnimatedValues: resolveAnimatedValues)
    }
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
  private func applyStep(_ step: ParsedResolutionStep, resolveAnimatedValues: Bool = true) throws {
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
    }
  }

  /// Kept out of `applyStep`: the wall clock's `TimeZone` has a run-time size, so inlining would
  /// make every step's stack frame dynamically sized.
  @inline(never)
  private func applyTimeAttribute(_ attribute: ParsedTimeAttribute) {
    guard !overriddenFloats.contains(attribute.outputID) else { return }
    if let interval = timeAttribute(
      attribute, timeSeconds: frameTimeSeconds, wallClock: frameWallClock)
    {
      writeFloatClaimingSystem(attribute.outputID, interval)
    } else if frameWallClock == nil {
      // No wall clock: unset, like the calendar.
      floats[attribute.outputID] = nil
      integers[attribute.outputID] = nil
    }
  }

  /// `RcPlayerState.applyFloatExpression`: a float override also stops its animation.
  private func applyFloatExpression(
    _ expression: ParsedFloatExpression, resolveAnimatedValues: Bool = true
  ) throws {
    guard !overriddenFloats.contains(expression.id) else { return }
    writeFloatClaimingSystem(
      expression.id, try evaluatedFloat(expression, resolveAnimatedValues: resolveAnimatedValues))
  }

  /// The value `expression` gives now, eased by its animation when it has one.
  func evaluatedFloat(_ expression: ParsedFloatExpression, resolveAnimatedValues: Bool = true)
    throws -> Float
  {
    let target = try NativeSwiftFloatExpression.evaluate(
      expression.words, values: floats, opcode: expression.opcode, offset: expression.offset)
    guard resolveAnimatedValues, expression.animationWords != nil else { return target }
    return try animationRuntime(for: expression).evaluate(
      target: target, at: Float(frameTimeSeconds))
  }

  /// `RcPlayerState.applyDataOperation` for a data-map lookup; a missing key or map keeps the
  /// output.
  private func applyDataMapLookup(_ lookup: ParsedDataMapLookup) throws {
    let entry = texts[lookup.keyTextID].flatMap { document.dataMaps[lookup.mapID]?[$0] }
    if entry?.type == NativeSwiftDataMapType.string
      || document.textInputWriters[lookup.outputID] != nil
    {
      applyTextOperation(.dataMapLookup(lookup))
    }
    guard let entry else { return }
    switch entry.type {
    case NativeSwiftDataMapType.string:
      break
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
  private func publishComponentValues(
    _ measuredComponents: [Int: NativeSwiftMeasuredSize]
  ) -> Bool {
    var changed = false
    // Estimates are shared across bindings for one `floats` table; when a layout word reads a bound
    // value, each binding's write invalidates them: O(bindings x subtree) on an unmeasured frame.
    var estimates: [NativeSwiftEstimateKey: Float] = [:]
    for binding in document.componentValues {
      guard !overriddenFloats.contains(binding.valueID) else { continue }
      // The decoder accepts only width and height.
      let isWidth = binding.type == NativeSwiftComponentValueType.width
      let documentSize = Float(isWidth ? document.width : document.height)
      let componentSize: Float
      let measuredSize = measuredComponents[binding.componentID].map {
        isWidth ? $0.width : $0.height
      }
      if let measuredSize, measuredSize.isFinite, measuredSize >= 0 {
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
      guard floats[binding.valueID]?.bitPattern != componentSize.bitPattern else { continue }
      endSettleOnFloatOverride(of: binding.valueID, value: componentSize)
      writeFloatViews(variableID: binding.valueID, value: componentSize)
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

  func textProducerInputs(_ operation: ParsedTextOperation) -> NativeSwiftTextProducerInputs {
    func bits(of operand: UInt32) -> Int64 {
      Int64(NativeSwiftFloatExpression.resolve(operand, values: floats).bitPattern)
    }
    let numbers: [Int64]
    switch operation {
    case .fromFloat(let conversion): numbers = [bits(of: conversion.value)]
    case .lookup(let lookup):
      return NativeSwiftTextProducerInputs(
        numbers: [bits(of: lookup.index)],
        lookupEntries: textLookupEntriesForEditor(listID: lookup.listID))
    case .dataMapLookup(let lookup):
      let key = texts[lookup.keyTextID]
      return NativeSwiftTextProducerInputs(numbers: [], strings: [key, dataMapText(lookup)])
    case .lookupInt(let lookup):
      // TextLookupInt listens to its index and the dataset ID, not to its individual entries.
      return NativeSwiftTextProducerInputs(numbers: [Int64(integers[lookup.indexID] ?? 0)])
    case .transform(let transform), .subtext(let transform):
      numbers = [bits(of: transform.start), bits(of: transform.length)]
    case .merge: numbers = []
    }
    return NativeSwiftTextProducerInputs(
      numbers: numbers, strings: operation.textInputs(idLists: document.idLists).map { texts[$0] })
  }

  /// `RcPlayerState.applyTextOperation`; a text not yet produced reads as empty.
  func applyTextOperation(_ operation: ParsedTextOperation) {
    let outputID = operation.outputID
    let previousInputs = editedTextProducerInputs[outputID]?[operation.wireOffset]
    if document.textInputWriters[outputID] != nil {
      let inputs = textProducerInputs(operation)
      latestTextProducerInputs[outputID, default: [:]][operation.wireOffset] = inputs
      if let previousInputs {
        // AndroidX CoreDocument paints a producer only when one of its inputs made it dirty.
        let changed = inputs != previousInputs
        if changed || inputs.lookupEntries !== previousInputs.lookupEntries {
          editedTextProducerInputs[outputID]?[operation.wireOffset] = inputs
        }
        guard changed else { return }
      }
    }
    defer {
      // A dirty writer publishes its result to later frames. An unchanged sibling does not
      // replace it on the next resolution just because it is later in wire order.
      if previousInputs != nil { retainEditedTextOutput(textID: outputID) }
    }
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
    case .dataMapLookup(let lookup):
      if let text = dataMapText(lookup) { writeText(textID: lookup.outputID, text: text) }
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

  private func dataMapText(_ lookup: ParsedDataMapLookup) -> String? {
    guard let key = texts[lookup.keyTextID], let entry = document.dataMaps[lookup.mapID]?[key],
      entry.type == NativeSwiftDataMapType.string
    else { return nil }
    return texts[entry.valueID]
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
    let mode = expression.modeAndAlpha & 0xff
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
