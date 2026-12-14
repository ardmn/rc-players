import Foundation

// Scroll measurements, catches, releases and settles.
extension NativeSwiftDocumentSession {
  /// The variables a layout's scroll measurements change: `NativeSwiftScrollExtents.writes`.
  func scrollExtentWrites(
    _ measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?
  ) -> [Int: Float] {
    guard !document.scrollsWithExtents.isEmpty else { return [:] }

    // A host or action write holds over the layout's value, as AndroidX `overrideFloat` does.
    return NativeSwiftScrollExtents.writes(
      of: document.scrollsWithExtents, measurement: measurement,
      currentFloats: liveState.walk.tables.floats,
      overriddenIDs: liveState.walk.writtenFloatIDs)
  }

  /// Loads a host's layout of its scrolls in place of the previous one, for a host that refines
  /// frames on a copy of this session. Takes the extents of every scroll the host laid out, by
  /// component id: the next request at the accepted instant refines that frame.
  /// Returns whether a value changed.
  @discardableResult
  public func publishScrollLayout(_ measured: [Int: NativeSwiftScrollMeasurement]) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return measureScrollExtents { measured[$0] }
  }

  /// A touch down on a scroll (`TouchExpression.touchDown`): its settle stops where a frame at
  /// `timeSeconds` would show it, and other scrolls keep settling.
  ///
  /// - Returns: the position the settle stopped at, or nil when the scroll was not settling.
  @discardableResult
  public func catchScroll(componentID: Int, timeSeconds: TimeInterval) -> Float? {
    stateLock.lock()
    defer { stateLock.unlock() }
    var settles = liveState.walk.scrollSettles
    guard timeSeconds.isFinite,
      let positionID = document.nodes[componentID]?.scrollTouchExpression?.positionID,
      let caughtPosition = settles.catchSettle(
        of: positionID, at: timeSeconds, resolveRangeBound: valueWithoutFrame)
    else { return nil }

    writeAsHost(.scroll(settles: settles, positions: [positionID: caughtPosition]))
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
    var endedSettles = liveState.walk.scrollSettles
    endedSettles.end(of: touchExpression.positionID)
    // The release measures one scroll; the others, and this one when its measurement is missing
    // or invalid, keep the latest layout's extents.
    let validMeasurement = measurement.flatMap { $0.hasFiniteNonNegativeLengths ? $0 : nil }
    let released = validMeasurement ?? measuredScrollExtents[componentID]
    measureScrollExtents { $0 == componentID ? released : measuredScrollExtents[$0] }
    writeAsHost(.scroll(settles: endedSettles, positions: [:]))
    // The release reads variables, not animations: advancing those here would run them twice. Its
    // walk is undone, so a counter steps only in frames.
    let (_, releasedValues) = try computing(from: liveState) {
      try resolveFrame(
        timeSeconds: timeSeconds, wallClock: wallClock,
        measuredComponents: accepted?.measuredComponents ?? [:],
        kind: .values(animated: false))
      return liveState.walk.tables.floats
    }
    let settle = touchExpression.settle(
      releasedWith: sample, values: releasedValues, at: timeSeconds)
    guard let settle else { return false }

    var settles = liveState.walk.scrollSettles
    settles.start(settle: settle, of: touchExpression.positionID)
    writeAsHost(.scroll(settles: settles, positions: [:]))
    return true
  }

  /// Moves every settling scroll to where its curve is at `timeSeconds` (`TouchExpression.apply`);
  /// a position or a settle that moved is a change outside a frame.
  func advanceScrollSettles(to timeSeconds: TimeInterval) {
    guard liveState.walk.scrollSettles.isSettling, timeSeconds.isFinite else { return }

    var settles = liveState.walk.scrollSettles
    let positions = settles.advance(to: timeSeconds, resolveRangeBound: valueWithoutFrame)
    writeAsHost(.scroll(settles: settles, positions: positions))
  }

  /// An unresolved float's value from the session's variables alone: a constant, or the variable
  /// it names; nil for an expression's output. Other frame-computed ids read their loaded value.
  func valueWithoutFrame(of unresolved: UInt32) -> Float? {
    switch NativeSwiftFloatExpression.referenceID(unresolved) {
    case .some(let variableID)
    where liveState.walk.overriddenFloats.contains(variableID)
      || liveState.walk.writtenFloatIDs.contains(variableID):
      liveState.walk.tables.floats[variableID]
    case .some(let variableID) where document.floatExpressions[variableID] != nil: nil
    case .some(let variableID): liveState.walk.tables.floats[variableID]
    case .none: Float(bitPattern: unresolved)
    }
  }
}
