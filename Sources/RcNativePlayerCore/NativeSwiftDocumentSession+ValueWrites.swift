import Foundation

// The write rules of the live value store, as `RcPlayerState` writes.
extension NativeSwiftDocumentSession {
  // MARK: - Writes (`RcPlayerState.storeFloat`, `setFloat`, `setInteger`, the overrides)

  /// A float write: the float view, and the integer view under the same id, truncated toward zero
  /// and clamped to 32 bits — `RcPlayerState.storeFloat`, as AndroidX
  /// `RemoteComposeState.updateFloat` publishes both. Integer expressions, a state layout's index
  /// and visibility read the integer view.
  func storeFloat(_ id: Int, _ value: Float) {
    floats[id] = value
    integers[id] = nativeSwiftIntegerView(value)
  }

  /// `RcPlayerState.setFloat`: a float write that also claims a system id, so the player's clock
  /// no longer replaces what was written there.
  func setFloat(_ id: Int, _ value: Float) {
    claimIfSystem(id)
    storeFloat(id, value)
  }

  func claimIfSystem(_ id: Int) {
    if NativeSwiftSystemVariables.isSystem(id) { claimedSystemIDs.insert(id) }
  }

  /// An integer write — `RcPlayerState.setInteger`, as AndroidX `RemoteComposeState.updateInteger`:
  /// nothing for the integer the id already holds, else both views, the float being the integer.
  /// Returns whether the id changed.
  @discardableResult
  func setInteger(_ id: Int, _ value: Int) -> Bool {
    guard integers[id] != value else { return false }
    integers[id] = value
    floats[id] = Float(value)
    return true
  }

  /// A document action's float write (`RcPlayerState.overrideFloat`): it sticks, as a float
  /// expression at the id no longer runs.
  func overrideFloat(_ id: Int, _ value: Float) {
    overriddenFloats.insert(id)
    setFloat(id, value)
    writtenFloatIDs.insert(id)
  }

  /// A document action's integer write (`RcPlayerState.overrideInteger`): it sticks, as an integer
  /// expression at the id no longer runs. A float variable at a document float carries it as its
  /// float (`writtenNamedValues`).
  func overrideInteger(_ id: Int, _ value: Int) {
    overriddenIntegers.insert(id)
    writtenIntegerAndTextIDs.insert(id)
    guard setInteger(id, value) else { return }
    if floatConstantIDs.contains(id) {
      writtenFloatIDs.insert(id)
    } else {
      writtenFloatIDs.remove(id)
    }
  }

  /// `RcPlayerState.setText`: a write that outlives the frame, put back over the document's text by
  /// every resolution.
  func setText(_ id: Int, _ value: String) {
    textOverrides[id] = value
    texts[id] = value
    writtenIntegerAndTextIDs.insert(id)
  }

  /// `RcPlayerState.setColor`: a document write, ignored where a host set the colour by name.
  func setColor(_ id: Int, _ argb: UInt32) {
    guard !hostSetColors.contains(id) else { return }
    colors[id] = argb
  }

  /// An integer expression's variable (`RcPlayerState.integerVariable`): the integer view, else an
  /// unclaimed system id's float truncated — the clock and the density are loaded as floats only —
  /// else 0.
  func integerVariable(_ id: Int) -> Int {
    if let value = integers[id] { return value }
    guard NativeSwiftSystemVariables.isSystem(id), !claimedSystemIDs.contains(id),
      let value = floats[id]
    else { return 0 }
    return nativeSwiftIntegerView(value)
  }

  func evaluateInteger(_ expression: ParsedIntegerExpression) throws -> Int {
    try NativeSwiftIntegerExpression.evaluate(
      mask: expression.mask, tokens: expression.tokens, offset: expression.offset,
      variable: integerVariable)
  }

  /// A data-map entry's integer value: a long entry reads the long (a host's included), truncated
  /// to 32 bits as the Kotlin player's `Long.toInt()` is; the others read the integer.
  func dataMapInteger(type: Int, valueID: Int) -> Int {
    guard type == NativeSwiftDataMapType.long else { return integers[valueID] ?? 0 }
    return Int(Int32(truncatingIfNeeded: long(valueID) ?? 0))
  }

  /// The long at `id`: a host's, over the document's `LongConstant`.
  func long(_ id: Int) -> Int64? {
    longOverrides[id] ?? document.longConstants[id]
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
}
