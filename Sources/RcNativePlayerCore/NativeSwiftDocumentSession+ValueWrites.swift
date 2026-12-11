import Foundation

// The write rules of the live value store, as `RcPlayerState` writes.
extension NativeSwiftDocumentSession.WalkState {
  // MARK: - Writes

  /// Writes the float and its truncated integer, as AndroidX `RemoteComposeState.updateFloat`
  /// publishes both (`RcPlayerState.storeFloat`). It ends the variable's settle.
  mutating func storeFloat(_ id: Int, _ value: Float) {
    endSettleOnFloatOverride(of: id, value: value)
    writeFloatViews(variableID: id, value: value)
  }

  /// Ends the settle of `id` for a float write of `value`, which AndroidX's `overrideFloat` makes
  /// an override, and `apply` adopts, only when it changes the value the id holds.
  mutating func endSettleOnFloatOverride(of id: Int, value: Float?) {
    // Most writes happen with no scroll settling: skip the lookup and the write to the settles.
    if scrollSettles.isSettling, value != tables.floats[id] {
      scrollSettles.end(of: id)
    }
  }

  /// Both numeric views of a float write, without ending a settle: the settle's own writes.
  mutating func writeFloatViews(variableID: Int, value: Float) {
    tables.floats[variableID] = value
    tables.integers[variableID] = nativeSwiftIntegerView(value)
  }

  /// A float write that claims a system id so the clock stops overwriting it
  /// (`RcPlayerState.setFloat`).
  mutating func setFloat(_ id: Int, _ value: Float) {
    claimIfSystem(id)
    storeFloat(id, value)
  }

  mutating func claimIfSystem(_ id: Int) {
    if NativeSwiftSystemVariables.isSystem(id) { claimedSystemIDs.insert(id) }
  }

  /// Writes the integer and its float unless the id already holds it; returns whether it changed
  /// (`RcPlayerState.setInteger`, AndroidX `RemoteComposeState.updateInteger`).
  @discardableResult
  mutating func setInteger(_ id: Int, _ value: Int) -> Bool {
    guard tables.integers[id] != value else { return false }
    tables.integers[id] = value
    tables.floats[id] = Float(value)
    return true
  }

  /// An action's float write; the id's float expression stops running
  /// (`RcPlayerState.overrideFloat`).
  mutating func overrideFloat(_ id: Int, _ value: Float) {
    overriddenFloats.insert(id)
    setFloat(id, value)
    writtenFloatIDs.insert(id)
  }

  /// An action's integer write; the id's integer expression stops running
  /// (`RcPlayerState.overrideInteger`). A document `FloatConstant` at `id` keeps its float written.
  mutating func overrideInteger(_ id: Int, _ value: Int, isFloatConstant: Bool) {
    overriddenIntegers.insert(id)
    writtenIntegerAndTextIDs.insert(id)
    guard setInteger(id, value) else { return }
    if isFloatConstant {
      writtenFloatIDs.insert(id)
    } else {
      writtenFloatIDs.remove(id)
    }
  }

  /// A text write that every resolution re-applies (`RcPlayerState.setText`).
  mutating func setText(_ id: Int, _ value: String) {
    overrideText(textID: id, text: value, documentText: nil)
    writtenIntegerAndTextIDs.insert(id)
  }

  /// A document colour write, skipped where a host set the colour (`RcPlayerState.setColor`).
  mutating func setColor(_ id: Int, _ argb: UInt32) {
    guard !hostSetColors.contains(id) else { return }
    tables.colors[id] = argb
  }

  /// Every write to `texts`: records `textID` so `beginFrame` restores it; nil removes the text.
  mutating func writeText(textID: Int, text: String?) {
    tables.texts[textID] = text
    textIDsWrittenSinceFrameStart.insert(textID)
  }

  /// Every write to `textOverrides`: `text` is re-applied on every resolution; nil drops the
  /// override and gives back `documentText`, the document's text.
  mutating func overrideText(textID: Int, text: String?, documentText: @autoclosure () -> String?) {
    textOverrides[textID] = text
    writeText(textID: textID, text: text ?? documentText())
  }

  /// `RcPlayerState.loadHostDensity`: always set, as an unset density reads 0 and a
  /// `RemoteDensity.Host` document divides by it.
  mutating func loadHostDensity() {
    typealias System = NativeSwiftSystemVariables
    loadSystem(System.density, hostDensity)
    loadSystem(System.fontSize, System.defaultFontSizeSp * hostFontScale * hostDensity)
  }

  /// `RcPlayerState.loadSystem`: a float only; a claimed id is left alone.
  mutating func loadSystem(_ id: Int, _ value: Float?) {
    guard !claimedSystemIDs.contains(id) else { return }
    tables.floats[id] = value
    tables.integers.removeValue(forKey: id)
  }

  /// A layout's `updateFloat` of each variable: both numeric views, not a host write, so a host
  /// override still wins. Returns whether anything was loaded.
  mutating func loadLayoutFloats(_ valuesByVariable: [Int: Float]) -> Bool {
    for (variableID, value) in valuesByVariable {
      writeFloatViews(variableID: variableID, value: value)
    }
    return !valuesByVariable.isEmpty
  }
}

extension NativeSwiftDocumentSession {
  /// An integer expression's input: the integer, else an unclaimed system id's truncated float
  /// (system values load as floats only), else 0 (`RcPlayerState.integerVariable`).
  func integerVariable(_ id: Int) -> Int {
    state.walk.tables.integers[id] ?? unclaimedSystemFloat(id).map(nativeSwiftIntegerView) ?? 0
  }

  /// The float the player loaded at system id `id`, unless the document or a write claimed it.
  private func unclaimedSystemFloat(_ id: Int) -> Float? {
    NativeSwiftSystemVariables.isSystem(id) && !state.walk.claimedSystemIDs.contains(id)
      ? state.walk.tables.floats[id] : nil
  }

  func evaluateInteger(_ expression: ParsedIntegerExpression) throws -> Int {
    try NativeSwiftIntegerExpression.evaluate(
      mask: expression.mask, tokens: expression.tokens, offset: expression.offset,
      variable: integerVariable)
  }

  /// A data-map entry's integer value: a long entry reads the long (a host's included), truncated
  /// to 32 bits as the Kotlin player's `Long.toInt()` is; the others read the integer.
  func dataMapInteger(type: Int, valueID: Int) -> Int {
    guard type == NativeSwiftDataMapType.long else {
      return state.walk.tables.integers[valueID] ?? 0
    }
    return Int(Int32(truncatingIfNeeded: long(valueID) ?? 0))
  }

  /// The long at `id`: a host's, over the document's `LongConstant`.
  func long(_ id: Int) -> Int64? {
    state.walk.longOverrides[id] ?? document.longConstants[id]
  }

  /// Whether a `fromArgument` interval reads its argument as now — the host's long at it was
  /// cleared and the document gives it no `LongConstant` — while its instant is a stated one, so the
  /// value moves with the clock: the Kotlin player counts that a clock read
  /// (`RcPlayerState.applyTimeAttribute`). The decoder cannot know it, as a host's long decides it.
  var measuresFromNowForAMissingArgument: Bool {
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
  func timeAttribute(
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
      if unit == 1 { return Float(delta) * Self.floatSecondsPerMillisecond }
      return Float(Double(delta) * Self.secondsPerMillisecond / unit)
    }
    switch attribute.type {
    case TimeType.fromNowSeconds, TimeType.fromNowMinutes, TimeType.fromNowHours:
      guard let now = wallClock?.epochMillis else { return nil }
      let unit = Self.secondsPerUnit(
        attribute.type, seconds: TimeType.fromNowSeconds, minutes: TimeType.fromNowMinutes)
      return interval(since: now, unit: unit)
    case TimeType.fromArgumentSeconds, TimeType.fromArgumentMinutes, TimeType.fromArgumentHours:
      guard let argumentID = attribute.argumentIDs.first,
        let argument = long(argumentID) ?? wallClock?.epochMillis
      else { return nil }
      let unit = Self.secondsPerUnit(
        attribute.type, seconds: TimeType.fromArgumentSeconds,
        minutes: TimeType.fromArgumentMinutes)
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
      let loadMillis = Double(now) - (timeSeconds * Double(Self.millisecondsPerSecond)).rounded()
      // A Float product, as `delta * 1E-3f` (`TimeAttribute.java:314`); the delta stays Double.
      return Float(Double(selectedMillis) - loadMillis) * Self.floatSecondsPerMillisecond
    case TimeType.dayOfYear: return Float(fields.dayOfYear)
    default: return nil
    }
  }

  static let millisecondsPerSecond: Int64 = 1000
  /// A multiplier, not `/ 1000`: the reference's `* 1E-3f` rounds differently from a division.
  static let secondsPerMillisecond = 0.001
  /// The reference's `1E-3f`, bit-identical to `Float(secondsPerMillisecond)`.
  static let floatSecondsPerMillisecond = Float(secondsPerMillisecond)
  static let minutesPerHour = 60
  private static let secondsPerMinute: Double = 60
  private static let secondsPerHour = secondsPerMinute * Double(minutesPerHour)

  /// Seconds in an interval's unit: its type is the seconds, the minutes or the hours variant.
  private static func secondsPerUnit(_ type: Int, seconds: Int, minutes: Int) -> Double {
    switch type {
    case seconds: 1
    case minutes: secondsPerMinute
    default: secondsPerHour
    }
  }
}
