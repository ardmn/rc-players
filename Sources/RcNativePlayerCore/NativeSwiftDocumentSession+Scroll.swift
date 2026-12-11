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
      currentFloats: state.walk.tables.floats,
      overriddenIDs: state.walk.writtenFloatIDs)
  }

  /// Loads what a host's layout measured of its scrolls, for a host that refines frames on a copy
  /// of this session. Returns whether a value changed.
  @discardableResult
  public func publishScrollLayout(_ measured: [Int: NativeSwiftScrollMeasurement]) -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    let layoutWrites = scrollExtentWrites { measured[$0] }
    guard !layoutWrites.isEmpty else { return false }

    writeAsHost(.scroll(settles: state.walk.scrollSettles, positions: layoutWrites))
    invalidateResolution()
    return true
  }

  /// A touch down on a scroll (`TouchExpression.touchDown`): its settle stops where a frame at
  /// `timeSeconds` would show it, and other scrolls keep settling.
  ///
  /// - Returns: the position the settle stopped at, or nil when the scroll was not settling.
  @discardableResult
  public func catchScroll(componentID: Int, timeSeconds: TimeInterval) -> Float? {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard timeSeconds.isFinite,
      let positionID = document.nodes[componentID]?.scrollTouchExpression?.positionID
    else { return nil }
    let caughtPosition = withScrollSettles {
      $0.catchSettle(of: positionID, at: timeSeconds, resolveRangeBound: valueWithoutFrame)
    }
    guard let caughtPosition else { return nil }

    writeAsHost(.scroll(settles: state.walk.scrollSettles, positions: [positionID: caughtPosition]))
    invalidateResolution()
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
    state.walk.scrollSettles.end(of: touchExpression.positionID)
    let layoutWrites = scrollExtentWrites { $0 == componentID ? measurement : nil }
    writeAsHost(.scroll(settles: state.walk.scrollSettles, positions: layoutWrites))
    if !layoutWrites.isEmpty { invalidateResolution() }
    // The release reads variables, not animations: advancing those here would run them twice. Its
    // walk is undone, so a counter steps only in frames.
    let releasedValues = try onScratchState {
      try resolveFrame(
        timeSeconds: timeSeconds, wallClock: wallClock,
        measuredComponents: history.frame?.measuredComponents ?? [:],
        kind: .values(animated: false))
      return state.walk.tables.floats
    }
    let settle = touchExpression.settle(
      releasedWith: sample, values: releasedValues, at: timeSeconds)
    guard let settle else { return false }

    var settles = state.walk.scrollSettles
    settles.start(settle: settle, of: touchExpression.positionID)
    writeAsHost(.scroll(settles: settles, positions: [:]))
    invalidateResolution()
    return true
  }

  /// Moves every settling scroll to where its curve is at `timeSeconds` (`TouchExpression.apply`).
  /// Returns whether a position or a settle moved.
  func advanceScrollSettles(to timeSeconds: TimeInterval) -> Bool {
    guard state.walk.scrollSettles.isSettling, timeSeconds.isFinite else { return false }

    let settlesBefore = state.walk.scrollSettles
    let positions = withScrollSettles {
      $0.advance(to: timeSeconds, resolveRangeBound: valueWithoutFrame)
    }
    let moved =
      state.walk.scrollSettles != settlesBefore
      || positions.contains { state.walk.tables.floats[$0.key]?.bitPattern != $0.value.bitPattern }
    writeAsHost(.scroll(settles: state.walk.scrollSettles, positions: positions))
    return moved
  }

  /// `body` on the scroll settles, moved out of the state while it runs, so `body` may read the
  /// state (`valueWithoutFrame`) without an overlapping access and without copying the settles.
  private func withScrollSettles<Result>(
    _ body: (inout NativeSwiftSettlingScrolls) -> Result
  ) -> Result {
    var settles = NativeSwiftSettlingScrolls()
    swap(&settles, &state.walk.scrollSettles)
    defer { swap(&settles, &state.walk.scrollSettles) }
    return body(&settles)
  }

  /// An unresolved float's value from the session's variables alone: a constant, or the variable
  /// it names; nil for an expression's output. Other frame-computed ids read their loaded value.
  func valueWithoutFrame(of unresolved: UInt32) -> Float? {
    switch NativeSwiftFloatExpression.referenceID(unresolved) {
    case .some(let variableID)
    where state.walk.overriddenFloats.contains(variableID)
      || state.walk.writtenFloatIDs.contains(variableID):
      state.walk.tables.floats[variableID]
    case .some(let variableID) where document.floatExpressions[variableID] != nil: nil
    case .some(let variableID): state.walk.tables.floats[variableID]
    case .none: Float(bitPattern: unresolved)
    }
  }
}
