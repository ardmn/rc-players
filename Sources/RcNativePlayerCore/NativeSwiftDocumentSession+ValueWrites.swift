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

  /// `RcPlayerState.setNamedValue`: holds until the document writes it; claims a system id.
  mutating func storeHostValue(_ value: NativeSwiftNamedValue, at variableID: Int) {
    switch value {
    case .float(let float):
      setFloat(variableID, float)
      writtenFloatIDs.insert(variableID)
    case .text(let text):
      setText(variableID, text)
      hostTextIDs.insert(variableID)
    case .color(let argb):
      tables.colors[variableID] = argb
      hostSetColors.insert(variableID)
    case .integer(let integer, let carriedFloat):
      writtenIntegerAndTextIDs.insert(variableID)
      claimIfSystem(variableID)
      if let carriedFloat {
        // A carried value restores both views exactly as the previous session left them.
        endSettleOnFloatOverride(of: variableID, value: carriedFloat)
        tables.integers[variableID] = integer
        tables.floats[variableID] = carriedFloat
        writtenFloatIDs.insert(variableID)
      } else if setInteger(variableID, integer) {
        writtenFloatIDs.remove(variableID)
      }
    case .long(let long):
      longOverrides[variableID] = long
    case .floatArray(let array):
      floatArrayOverrides[variableID] = array
    }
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

// A host's writes between frames, as data applied alike to the live state and the repeat start.
extension NativeSwiftDocumentSession {
  /// One write a host (or a host-driven action) makes between frames.
  enum HostWrite {
    /// A host's value by name or id (`RcPlayerState.setNamedValue`).
    case hostValue(NativeSwiftNamedValue, at: Int)
    /// An action's float write: the id's expression stops running (`overrideFloat`).
    case actionFloat(Float, at: Int)
    /// An action's integer write: the id's expression stops running (`overrideInteger`).
    case actionInteger(Int, at: Int)
    /// An action's text write: the id is no longer the host's, even when it copies a host string.
    case actionText(String, at: Int)
    /// Gives a named variable back the document's value (`clearNamedValue`).
    case clear(ParsedNamedVariable)
    case theme(Int)
    /// The playback density and font scale; a non-finite or non-positive one is ignored.
    case density(Float, fontScale: Float)
    case firstPaint(TimeInterval)
    case visibilityAnimations(enabled: Bool)
    /// A layout's measured scroll extents (`updateFloat`), under any host override.
    case layoutFloats([Int: Float])
    /// The scroll settles, and the positions a settle, a catch or a layout moved.
    case scroll(settles: NativeSwiftSettlingScrolls, positions: [Int: Float])
  }

  /// Applies `write` to `target`; returns false for a `clear` of a type no host writes or an
  /// empty `layoutFloats`. Reads only the session's constants, so `target` may be `state`.
  @discardableResult
  func apply(_ write: HostWrite, to target: inout FrameState) -> Bool {
    switch write {
    case .hostValue(let namedValue, let valueID):
      target.walk.storeHostValue(namedValue, at: valueID)
    case .actionFloat(let float, let valueID): target.walk.overrideFloat(valueID, float)
    case .actionInteger(let integer, let valueID):
      target.walk.overrideInteger(
        valueID, integer, isFloatConstant: floatConstantIDs.contains(valueID))
    case .actionText(let text, let textID):
      target.walk.setText(textID, text)
      target.walk.hostTextIDs.remove(textID)
    case .clear(let variable): return clear(variable, in: &target.walk)
    case .theme(let theme): target.walk.requestedTheme = theme
    case .density(let density, let fontScale):
      if density.isFinite, density > 0 { target.walk.hostDensity = density }
      if fontScale.isFinite, fontScale > 0 { target.walk.hostFontScale = fontScale }
      // Published now (`RcPlayerState.setHostDensity`) so input before the next frame sees it.
      target.walk.loadHostDensity()
    case .firstPaint(let seconds): target.firstPaintSeconds = seconds
    case .visibilityAnimations(let enabled): target.visibilityTracker.animationsEnabled = enabled
    case .layoutFloats(let floatsByID): return target.walk.loadLayoutFloats(floatsByID)
    case .scroll(let settles, let positions):
      target.walk.scrollSettles = settles
      _ = target.walk.loadLayoutFloats(positions)
    }
    return true
  }

  /// Applies `write` to the live state and records it for a repeat of the accepted instant, which
  /// shows it as the next frame would; returns what the live state's gave.
  @discardableResult
  func writeAsHost(_ write: HostWrite) -> Bool {
    let applied = apply(write, to: &state)
    history.hostWrite(write) { apply($0, to: &$1) }
    return applied
  }

  /// The state a frame at `timeSeconds` and `wallClock` starts from when it repeats the accepted
  /// frame's instant; nil for a new frame.
  func repeatStart(at timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) -> FrameState? {
    history.startForRepeat(at: timeSeconds, wallClock: wallClock) { apply($0, to: &$1) }
  }
}

// The host's writes since the accepted frame, one entry per target, for a repeat to replay.
extension NativeSwiftDocumentSession.HostWrite {
  /// What a write targets; a later write with the same target and kind can take its entry.
  enum Target: Hashable {
    case hostFloat(Int)
    case hostInteger(Int)
    case hostText(Int)
    case hostColor(Int)
    case hostLong(Int)
    case hostFloatArray(Int)
    case actionFloat(Int)
    case actionInteger(Int)
    case actionText(Int)
    case clear(Int)
    case theme, density, firstPaint, visibilityAnimations, layoutFloats, scroll
  }

  var target: Target {
    switch self {
    case .hostValue(let namedValue, let valueID):
      switch namedValue {
      case .float: .hostFloat(valueID)
      case .integer: .hostInteger(valueID)
      case .text: .hostText(valueID)
      case .color: .hostColor(valueID)
      case .long: .hostLong(valueID)
      case .floatArray: .hostFloatArray(valueID)
      }
    case .actionFloat(_, let valueID): .actionFloat(valueID)
    case .actionInteger(_, let valueID): .actionInteger(valueID)
    case .actionText(_, let textID): .actionText(textID)
    case .clear(let variable): .clear(variable.id)
    case .theme: .theme
    case .density: .density
    case .firstPaint: .firstPaint
    case .visibilityAnimations: .visibilityAnimations
    case .layoutFloats: .layoutFloats
    case .scroll: .scroll
    }
  }

  /// Calls `body` with each id whose value or record the write reads or changes; density loads
  /// two system ids. Builds no list, as every host write walks them.
  func forEachTouchedID(_ body: (Int) -> Void) {
    switch self {
    case .hostValue(_, let valueID), .actionFloat(_, let valueID), .actionInteger(_, let valueID):
      body(valueID)
    case .actionText(_, let textID): body(textID)
    case .clear(let variable): body(variable.id)
    case .density:
      body(NativeSwiftSystemVariables.density)
      body(NativeSwiftSystemVariables.fontSize)
    case .layoutFloats(let floatsByID): floatsByID.keys.forEach(body)
    case .scroll(_, let positions): positions.keys.forEach(body)
    case .theme, .firstPaint, .visibilityAnimations: break
    }
  }

  /// Whether the write can end a scroll settle (a float write) or sets them all (`scroll`).
  var touchesScrollSettles: Bool {
    switch self {
    case .hostValue(.float, _), .hostValue(.integer, _), .actionFloat, .clear, .scroll: true
    default: false
    }
  }

  /// Whether replaying this write after one of the same target with `earlier`'s value meets a
  /// changed value: a float or integer write then ends a settle or drops a written float.
  func changesTheValue(of earlier: Self) -> Bool {
    switch (earlier, self) {
    case (.hostValue(let earlierValue, _), .hostValue(let laterValue, _)):
      earlierValue != laterValue
    case (.actionFloat(let earlierFloat, _), .actionFloat(let laterFloat, _)):
      earlierFloat != laterFloat
    case (.actionInteger(let earlierInteger, _), .actionInteger(let laterInteger, _)):
      earlierInteger != laterInteger
    default: false
    }
  }

  /// This write in place of `earlier`, a write of the same target: the later density keeps an
  /// earlier valid value it ignores; layout and scroll positions merge, the later winning.
  func merged(over earlier: Self) -> Self {
    switch (earlier, self) {
    case (.density(let earlierDensity, let earlierScale), .density(let density, let fontScale)):
      .density(
        density.isFinite && density > 0 ? density : earlierDensity,
        fontScale: fontScale.isFinite && fontScale > 0 ? fontScale : earlierScale)
    case (.layoutFloats(let earlierFloats), .layoutFloats(let floatsByID)):
      .layoutFloats(earlierFloats.merging(floatsByID) { $1 })
    case (.scroll(_, let earlierPositions), .scroll(let settles, let positions)):
      .scroll(settles: settles, positions: earlierPositions.merging(positions) { $1 })
    default: self
    }
  }
}

extension NativeSwiftDocumentSession {
  /// The host's writes since the accepted frame in order, at most one entry per target: a write
  /// takes the entry of an earlier one with its target unless a write between them touches the
  /// same ids or settles, so the list is bounded by the targets written, not by the writes.
  struct PendingHostWrites {
    /// A target's latest write, after the most recent earlier write of a different value: the
    /// two replay the value changes every write of the target made.
    struct Entry {
      var write: HostWrite
      var differingEarlier: HostWrite?
    }

    private(set) var entries: [Entry] = []
    private var entryIndexByTarget: [HostWrite.Target: Int] = [:]
    /// The last entry touching each id, and the last touching the scroll settles.
    private var lastEntryTouchingID: [Int: Int] = [:]
    private var lastEntryTouchingSettles: Int?

    var isEmpty: Bool { entries.isEmpty }

    /// Adds `write`, into its target's entry when nothing written since stands between them;
    /// false when the target has an entry it cannot take, for the caller to flush first.
    mutating func add(_ write: HostWrite) -> Bool {
      let newIndex = entries.count
      let index = Self.valueAfterInserting(&entryIndexByTarget[write.target, default: newIndex])
      guard index != newIndex else {
        entries.append(Entry(write: write))
        record(write, at: newIndex)
        return true
      }
      guard !isTouchedAfter(index, by: write) else { return false }

      let earlier = entries[index].write
      entries[index].write = write.merged(over: earlier)
      if write.changesTheValue(of: earlier) { entries[index].differingEarlier = earlier }
      record(write, at: index)
      return true
    }

    /// Whether an entry after `index` touches an id or the settles `write` touches.
    private func isTouchedAfter(_ index: Int, by write: HostWrite) -> Bool {
      if write.touchesScrollSettles, let settlesIndex = lastEntryTouchingSettles,
        settlesIndex > index
      {
        return true
      }
      var isTouchedLater = false
      write.forEachTouchedID {
        isTouchedLater = isTouchedLater || lastEntryTouchingID[$0, default: index] > index
      }
      return isTouchedLater
    }

    /// Marks `index` as the last entry touching `write`'s ids and settles; no later entry
    /// touches them, or `add` would not have put the write there.
    private mutating func record(_ write: HostWrite, at index: Int) {
      write.forEachTouchedID { lastEntryTouchingID[$0] = index }
      if write.touchesScrollSettles { lastEntryTouchingSettles = index }
    }

    /// The value a `subscript(_:default:)` access stored: one hash lookup finds or inserts it.
    private static func valueAfterInserting(_ value: inout Int) -> Int { value }

    /// Drops every entry, keeping the storage a host writing every tick fills again.
    mutating func removeAll() {
      entries.removeAll(keepingCapacity: true)
      entryIndexByTarget.removeAll(keepingCapacity: true)
      lastEntryTouchingID.removeAll(keepingCapacity: true)
      lastEntryTouchingSettles = nil
    }

    /// Replays the entries on `state` through `apply`, in order.
    func replay(on state: inout FrameState, _ apply: (HostWrite, inout FrameState) -> Void) {
      for entry in entries {
        if let differingEarlier = entry.differingEarlier { apply(differingEarlier, &state) }
        apply(entry.write, &state)
      }
    }
  }
}
