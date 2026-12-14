import Foundation

// Read-only value probes for the conformance lane.
extension NativeSwiftDocumentSession {
  /// Every value after a frame's walk at `timeSeconds` from what the last walk left, canvas forward
  /// reads settled as in a frame; after a `snapshot` at that time it is a second walk. A probe runs
  /// no `RUN_ACTION`, impulse or frame effect, and a throw changes nothing. The probe keeps its
  /// values, as the Kotlin player's does, but is no change to the accepted frame: the next request
  /// at that frame's instant shows the same frame.
  @_spi(Conformance) public func probeValues(
    timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock? = nil
  ) throws -> NativeSwiftProbeValues {
    stateLock.lock()
    defer { stateLock.unlock() }
    let measuredComponents = accepted?.measuredComponents ?? [:]
    let (probed, _) = try computing(from: liveState) {
      try resolveFrame(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents,
        kind: .probe)
    }
    liveState = probed
    liveState.recordResolution(at: timeSeconds)
    return NativeSwiftProbeValues(
      floats: liveState.walk.tables.floats, integers: liveState.walk.tables.integers,
      texts: liveState.walk.tables.texts.allTexts, colors: liveState.walk.tables.colors)
  }

  /// Every value the session holds now, without resolving.
  @_spi(Conformance) public func currentValues() -> NativeSwiftProbeValues {
    stateLock.lock()
    defer { stateLock.unlock() }
    return NativeSwiftProbeValues(
      floats: liveState.walk.tables.floats, integers: liveState.walk.tables.integers,
      texts: liveState.walk.tables.texts.allTexts, colors: liveState.walk.tables.colors)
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
    return floatList(id: id, staticFirst: !dynamic, values: liveState.walk.tables.floats)
  }

  /// A float list as `values` resolves it: a static `DataListFloat` (when `staticFirst`) with its
  /// updates applied, or else a `DynamicFloatList`, zero-filled to its length.
  func floatList(id: Int, staticFirst: Bool, values: [Int: Float]) -> [Float]? {
    // A host's float array replaces whatever list the document keeps at the id, static or dynamic,
    // as the Kotlin player's `floatValues` reads its override first.
    if let override = liveState.walk.floatArrayOverrides[id] { return override }
    if staticFirst {
      if var result = document.floatLists[id]?.map({
        NativeSwiftFloatExpression.resolve($0, values: values)
      }) {
        for update in document.floatListUpdates[id] ?? [] {
          let index = nativeSwiftClampedInt(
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
    let length = nativeSwiftClampedInt(
      NativeSwiftFloatExpression.resolve(list.lengthWord, values: values))
    guard (0...NativeSwiftDocumentDecoder.maximumFloatListValues).contains(length) else {
      return nil
    }
    var result = Array(repeating: Float(0), count: length)
    for update in list.updates {
      let index = nativeSwiftClampedInt(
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
    // What the player draws with: the value at the matrix's step, not one from frame-end values.
    return liveState.walk.tables.matrices[id]
      ?? document.matrixExpressions[id].flatMap {
        NativeSwiftMatrixExpression.evaluate4x4($0, values: liveState.walk.tables.floats)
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
