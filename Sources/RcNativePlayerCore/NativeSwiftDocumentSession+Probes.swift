import Foundation
#if canImport(RcNumerics)
  import RcNumerics
#endif

// Read-only value probes for the conformance lane.
extension NativeSwiftDocumentSession {
  /// Every value after one resolution at `timeSeconds`, resolved as `snapshot` does without
  /// impulses or frame effects; after a `snapshot` at the same time it is a second pass.
  @_spi(Conformance) public func probeValues(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock? = nil
  ) throws -> NativeSwiftProbeValues {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveFrameAndRunDocument(timeSeconds: timeSeconds, wallClock: wallClock)
    // The resolution changed retained state, so the cached static frame is stale.
    staticSnapshotCache = nil
    return NativeSwiftProbeValues(floats: floats, integers: integers, texts: texts, colors: colors)
  }

  /// Paints the instant `timeSeconds` once more, for a host that paints one frame several times.
  ///
  /// AndroidX's `RunActionOperation` is a paint operation: it runs its actions on every paint, at
  /// whatever instant, and the reference harness paints each `paint` step's `frames` times at one
  /// clock. This session runs them once per frame time (`runFrameActions`), which is what a live
  /// view resolving one frame more than once needs, so a further paint at the same instant is
  /// said explicitly. Nothing else moves: time does not, so animations and particles stay put.
  @_spi(Conformance) public func repaint(timeSeconds: TimeInterval) throws {
    stateLock.lock()
    defer { stateLock.unlock() }
    // A document with no `RUN_ACTION` paints the same thing again.
    guard !document.runActions.isEmpty else { return }
    guard lastRunActionFrameTime == timeSeconds else {
      // Not painted at this instant yet: this is its first paint.
      try resolveFrameAndRunDocument(timeSeconds: timeSeconds, wallClock: frameWallClock)
      staticSnapshotCache = nil
      return
    }
    lastRunActionFrameTime = nil
    if try runFrameActions(timeSeconds: timeSeconds) { try reapplyResolutionSteps() }
    staticSnapshotCache = nil
  }

  /// Every value the session holds now, without resolving.
  @_spi(Conformance) public func currentValues() -> NativeSwiftProbeValues {
    stateLock.lock()
    defer { stateLock.unlock() }
    return NativeSwiftProbeValues(floats: floats, integers: integers, texts: texts, colors: colors)
  }

  /// The long at `id` for conformance state probes: a host's, over the document's `LongConstant`.
  @_spi(Conformance) public func probeLong(id: Int) -> Int64? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return long(id)
  }

  /// Resolves a static or dynamic float list for conformance state probes.
  @_spi(Conformance) public func probeFloatList(
    id: Int, dynamic: Bool, timeSeconds: TimeInterval
  ) throws -> [Float]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveUnlessResolved(at: timeSeconds)
    return floatList(id: id, staticFirst: !dynamic, values: floats)
  }

  /// A float list as `values` resolves it: a static `DataListFloat` (when `staticFirst`) with its
  /// updates applied, or else a `DynamicFloatList`, zero-filled to its length.
  func floatList(id: Int, staticFirst: Bool, values: [Int: Float]) -> [Float]? {
    // A host's float array replaces whatever list the document keeps at the id, static or dynamic,
    // as the Kotlin player's `floatValues` reads its override first.
    if let override = floatArrayOverrides[id] { return override }
    if staticFirst {
      if var result = document.floatLists[id]?.map({
        NativeSwiftFloatExpression.resolve($0, values: values)
      }) {
        for update in document.floatListUpdates[id] ?? [] {
          let index = RcFloatConversion.clampedInt(
            NativeSwiftFloatExpression.resolve(update.index, values: values))
          if result.indices.contains(index) {
            result[index] = NativeSwiftFloatExpression.resolve(update.value, values: values)
          }
        }
        return result
      }
      // The corpus calls both backing forms "data" lists. Fall through to the dynamic allocation
      // form when no literal DataListFloat with this id exists.
    }
    guard let list = document.dynamicFloatLists[id] else { return nil }
    let length = RcFloatConversion.clampedInt(
      NativeSwiftFloatExpression.resolve(list.lengthWord, values: values))
    guard (0...NativeSwiftDocumentDecoder.maximumFloatListValues).contains(length) else {
      return nil
    }
    var result = Array(repeating: Float(0), count: length)
    for update in list.updates {
      let index = RcFloatConversion.clampedInt(
        NativeSwiftFloatExpression.resolve(update.index, values: values))
      if result.indices.contains(index) {
        result[index] = NativeSwiftFloatExpression.resolve(update.value, values: values)
      }
    }
    return result
  }

  /// Returns a matrix in the exact shape the wire declares (nine values for a 3x3 constant,
  /// sixteen for a 4x4 constant or expression).
  @_spi(Conformance)
  public func probeMatrix(id: Int, timeSeconds: TimeInterval) throws -> [Float]? {
    stateLock.lock()
    defer { stateLock.unlock() }
    try resolveUnlessResolved(at: timeSeconds)
    if let constant = document.matrixConstants[id] { return constant.values }
    return document.matrixExpressions[id].flatMap {
      NativeSwiftMatrixExpression.evaluate4x4($0, values: floats)
    }
  }

  /// The slot a document's named variable occupies, or nil when it declared no such name.
  ///
  /// A probe that names a variable the document never declared is genuinely unobservable; one that
  /// addresses a numeric slot the document left empty is an observation, and the caller has to keep
  /// the two apart.
  @_spi(Conformance)
  public func namedVariableID(_ name: String) -> Int? { namedVariable(for: name)?.id }
}
