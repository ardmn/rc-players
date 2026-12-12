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
  mutating func endSettleOnFloatOverride(of id: Int, value: Float) {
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
  /// override still wins. Returns whether a float's bits moved.
  mutating func loadLayoutFloats(_ valuesByVariable: [Int: Float]) -> Bool {
    var moved = false
    for (variableID, value) in valuesByVariable {
      moved = moved || tables.floats[variableID]?.bitPattern != value.bitPattern
      writeFloatViews(variableID: variableID, value: value)
    }
    return moved
  }
}

extension NativeSwiftDocumentSession {
  /// An integer expression's input: the integer, else an unclaimed system id's truncated float
  /// (system values load as floats only), else 0 (`RcPlayerState.integerVariable`).
  func integerVariable(_ id: Int) -> Int {
    liveState.walk.tables.integers[id] ?? unclaimedSystemFloat(id).map(nativeSwiftIntegerView) ?? 0
  }

  /// The float the player loaded at system id `id`, unless the document or a write claimed it.
  private func unclaimedSystemFloat(_ id: Int) -> Float? {
    NativeSwiftSystemVariables.isSystem(id) && !liveState.walk.claimedSystemIDs.contains(id)
      ? liveState.walk.tables.floats[id] : nil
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
      return liveState.walk.tables.integers[valueID] ?? 0
    }
    return Int(Int32(truncatingIfNeeded: long(valueID) ?? 0))
  }

  /// The long at `id`: a host's, over the document's `LongConstant`.
  func long(_ id: Int) -> Int64? {
    liveState.walk.longOverrides[id] ?? document.longConstants[id]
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

// Value writes as data; a host's apply alike to the live state and the repeat start.
extension NativeSwiftDocumentSession {
  /// One write to the values a frame reads: a host's, or an action's, a `RUN_ACTION`'s included.
  enum ValueWrite {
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

    /// Calls `body` with each id `apply` may change, `settlingBefore` the ids settling before it:
    /// a density write's system ids, and a scroll write's positions and every settle it replaces.
    func forEachValueID(settlingBefore: [Int], _ body: (Int) -> Void) {
      switch self {
      case .hostValue(_, let valueID), .actionFloat(_, let valueID),
        .actionInteger(_, let valueID), .actionText(_, let valueID):
        body(valueID)
      case .clear(let variable): body(variable.id)
      case .density:
        body(NativeSwiftSystemVariables.density)
        body(NativeSwiftSystemVariables.fontSize)
      case .layoutFloats(let floatsByID): floatsByID.keys.forEach(body)
      case .scroll(let settles, let positions):
        Set(positions.keys).union(settles.positionIDs).union(settlingBefore).forEach(body)
      case .theme, .firstPaint, .visibilityAnimations: break
      }
    }

    /// Whether the write changes a setting `HostSettings` holds.
    var setsHostSettings: Bool {
      switch self {
      case .theme, .density, .firstPaint, .visibilityAnimations: true
      default: false
      }
    }

    /// Whether a walk reads what the write changes; the first paint and the visibility animations
    /// change only what a snapshot shows.
    var isReadByAWalk: Bool {
      switch self {
      case .firstPaint, .visibilityAnimations: false
      default: true
      }
    }
  }

  /// The document's values as it opened, which a host write reads besides the state it writes.
  /// Immutable, so `apply` cannot reach the session's state but through its `target`.
  struct DocumentConstants {
    /// System ids the document itself claims; clearing a named value keeps these claimed.
    let claimedSystemIDs: Set<Int>
    /// Ids the document declares as a `FloatConstant`.
    let floatConstantIDs: Set<Int>
    /// Numeric values as the document opened; `clear` restores them.
    let recordedFloats: [Int: Float]
    let recordedIntegers: [Int: Int]
    /// The document's texts and colours, which `clear` gives back.
    let texts: [Int: String]
    let colors: [Int: UInt32]

    /// Applies `write` to `target` and returns whether a frame reads what it changed.
    func apply(_ write: ValueWrite, to target: inout FrameState) -> Bool {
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
      case .clear(let variable):
        guard clear(variable, in: &target.walk) else { return false }
      case .theme(let theme): target.walk.requestedTheme = theme
      case .density(let density, let fontScale):
        if density.isFinite, density > 0 { target.walk.hostDensity = density }
        if fontScale.isFinite, fontScale > 0 { target.walk.hostFontScale = fontScale }
        // Published now (`RcPlayerState.setHostDensity`) so input before the next frame sees it.
        target.walk.loadHostDensity()
      case .firstPaint(let seconds):
        target.firstPaintSeconds = seconds
      case .visibilityAnimations(let enabled):
        target.visibilityTracker.animationsEnabled = enabled
      case .layoutFloats(let floatsByID):
        guard target.walk.loadLayoutFloats(floatsByID) else { return false }
      case .scroll(let settles, let positions):
        let settlesMoved = target.walk.scrollSettles != settles
        target.walk.scrollSettles = settles
        guard target.walk.loadLayoutFloats(positions) || settlesMoved else { return false }
      }
      return true
    }

    /// Gives `variable` back the document's value in `walk`; returns whether its type is one a host
    /// writes.
    func clear(_ variable: ParsedNamedVariable, in walk: inout WalkState) -> Bool {
      let variableID = variable.id
      switch variable.type {
      case NativeSwiftNamedVariableType.float, NativeSwiftNamedVariableType.int:
        // An unclaimed system variable returns to the clock; any other gets its recorded value.
        if NativeSwiftSystemVariables.isSystem(variableID),
          !claimedSystemIDs.contains(variableID)
        {
          walk.claimedSystemIDs.remove(variableID)
        } else if variable.type == NativeSwiftNamedVariableType.float {
          walk.setFloat(variableID, recordedFloats[variableID] ?? 0)
        } else {
          walk.setInteger(variableID, recordedIntegers[variableID] ?? 0)
        }
        walk.writtenFloatIDs.remove(variableID)
        walk.writtenIntegerAndTextIDs.remove(variableID)
      case NativeSwiftNamedVariableType.string:
        // Drop the override instead of writing the text back, so the document can change it again.
        walk.overrideText(
          textID: variableID, text: nil, documentText: texts[variableID])
        walk.writtenIntegerAndTextIDs.remove(variableID)
        walk.hostTextIDs.remove(variableID)
      case NativeSwiftNamedVariableType.color:
        // No longer the host's, so the document's dark palette applies to it again.
        walk.tables.colors[variableID] = colors[variableID]
        walk.hostSetColors.remove(variableID)
      case NativeSwiftNamedVariableType.long:
        walk.longOverrides[variableID] = nil
      case NativeSwiftNamedVariableType.floatArray:
        walk.floatArrayOverrides[variableID] = nil
      default:
        return false
      }
      return true
    }
  }

  /// Applies `write` to `target` (`DocumentConstants.apply`); returns whether a frame reads what
  /// it changed.
  @discardableResult
  func apply(_ write: ValueWrite, to target: inout FrameState) -> Bool {
    constants.apply(write, to: &target)
  }

  /// Applies `write` to the live state, makes stale what it leaves stale, and, unless it changed
  /// nothing a frame reads, records what it left for a repeat of the accepted instant, which
  /// starts from it as the next frame would. Returns whether it changed anything a frame reads.
  @discardableResult
  func writeAsHost(_ write: ValueWrite) -> Bool {
    changingOutsideAFrame(byAHostWrite: true) {
      let settlingBefore =
        if case .scroll = write { Array(liveState.walk.scrollSettles.positionIDs) } else { [Int]() }
      let changedAFrameInput = apply(write, to: &liveState)
      if changedAFrameInput {
        write.forEachValueID(settlingBefore: settlingBefore) { history.recordHostWrite(at: $0) }
        if write.setsHostSettings { history.recordHostWrite(HostSettings(of: liveState)) }
      }
      return switch (changedAFrameInput, write.isReadByAWalk) {
      case (false, _): .nothing
      case (true, false): .acceptedFrame
      case (true, true): .acceptedFrameAndResolution
      }
    } != .nothing
  }

  /// The state a frame at `timeSeconds` and `wallClock` starts from when it repeats the accepted
  /// frame's instant; nil for a new frame.
  func repeatStart(at timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?) -> FrameState? {
    history.startForRepeat(at: timeSeconds, wallClock: wallClock, live: liveState.walk)
  }
}
