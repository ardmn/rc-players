import Foundation

/// What a host's write of a float, and the resolution after it, replaced: enough to put back the
/// state before the write when its frame is refused. The storage is kept until the next frame.
struct NativeSwiftFloatWriteUndo {
  /// The written variable and the instant, as they were.
  struct Before {
    let variableID: Int
    let isOverridden: Bool
    let isClaimed: Bool
    let isWrittenFloat: Bool
    let isWrittenInteger: Bool
    let wallClock: NativeSwiftWallClock?
    let timeSeconds: TimeInterval
    let measuredComponents: [Int: NativeSwiftMeasuredSize]
    let firstPaintSeconds: TimeInterval?
    let scrollSettles: NativeSwiftSettlingScrolls
    let resolvedFrameTime: TimeInterval?
    /// The next frame shows this again: to resolve once more may change what reads ahead.
    let staticSnapshotCache: NativeSwiftDocumentSession.StaticSnapshotCache?
  }

  /// From the write until its resolution ends.
  private(set) var isRecording = false
  private var isEmpty = true
  private(set) var before: Before?
  /// Oldest first, so they are put back from the end.
  private(set) var numbers: [(id: Int, float: Float?, integer: Int?)] = []
  /// Those that the resolution before the write had worked out.
  private(set) var texts: [(id: Int, text: String?)] = []
  /// Whether the resolution began; a write of the value already held shows the last snapshot.
  private(set) var hasResetTexts = false
  private(set) var colors: [(id: Int, color: UInt32?)] = []
  private(set) var motions:
    [(runtime: NativeSwiftFloatAnimationRuntime, motion: NativeSwiftFloatAnimationRuntime.Motion)] =
      []
  /// The animations that did not run before.
  private(set) var startedAnimationIDs: [Int] = []
  /// A nil track is of a component that no frame had shown yet.
  private(set) var tracks: [(id: Int, track: NativeSwiftVisibilityTracker.Track?)] = []
  private(set) var claimedSystemIDs: [Int] = []

  mutating func start(_ before: consuming Before) {
    clear()
    self.before = before
    (isRecording, isEmpty) = (true, false)
  }

  /// Keeps the storage: a refused write is often followed by the next one.
  mutating func clear() {
    before = nil
    (isRecording, hasResetTexts) = (false, false)
    numbers.removeAll(keepingCapacity: true)
    texts.removeAll(keepingCapacity: true)
    colors.removeAll(keepingCapacity: true)
    motions.removeAll(keepingCapacity: true)
    startedAnimationIDs.removeAll(keepingCapacity: true)
    tracks.removeAll(keepingCapacity: true)
    claimedSystemIDs.removeAll(keepingCapacity: true)
  }

  mutating func stopRecording() { isRecording = false }

  mutating func forget() {
    if !isEmpty { self = Self() }
  }

  @inline(__always) mutating func replaced(number id: Int, float: Float?, integer: Int?) {
    if isRecording { numbers.append((id, float, integer)) }
  }

  @inline(__always) mutating func replaced(text id: Int, _ text: String?) {
    if isRecording { texts.append((id, text)) }
  }

  mutating func resetTexts() {
    if isRecording { hasResetTexts = true }
  }

  @inline(__always) mutating func replaced(color id: Int, _ color: UInt32?) {
    if isRecording { colors.append((id, color)) }
  }

  @inline(__always) mutating func willMove(_ runtime: NativeSwiftFloatAnimationRuntime) {
    if isRecording { motions.append((runtime, runtime.motion)) }
  }

  mutating func started(animation id: Int) {
    if isRecording { startedAnimationIDs.append(id) }
  }

  mutating func replaced(track id: Int, _ track: NativeSwiftVisibilityTracker.Track?) {
    if isRecording { tracks.append((id, track)) }
  }

  mutating func claimed(systemID: Int) {
    if isRecording { claimedSystemIDs.append(systemID) }
  }
}

extension NativeSwiftDocumentSession {
  /// Called with `stateLock` held, before the write.
  func startUndoableWrite(of variableID: Int) {
    writeUndo.start(
      NativeSwiftFloatWriteUndo.Before(
        variableID: variableID, isOverridden: overriddenFloats.contains(variableID),
        isClaimed: claimedSystemIDs.contains(variableID),
        isWrittenFloat: writtenFloatIDs.contains(variableID),
        isWrittenInteger: writtenIntegerAndTextIDs.contains(variableID),
        wallClock: frameWallClock, timeSeconds: frameTimeSeconds,
        measuredComponents: lastMeasuredComponents, firstPaintSeconds: firstPaintSeconds,
        scrollSettles: scrollSettles, resolvedFrameTime: resolvedFrameTime,
        staticSnapshotCache: staticSnapshotCache))
  }

  /// The host keeps the last undoable write: what it replaced is let go.
  @_spi(RemoteComposeController) public func keepNamedFloatWrite() {
    stateLock.lock()
    defer { stateLock.unlock() }
    writeUndo.clear()
  }

  /// Puts back the state before the last undoable write, if nothing changed the session after that
  /// write's resolution. Returns false when the last named write was not of a float.
  @_spi(RemoteComposeController) public func undoNamedFloatWrite() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    guard let before = writeUndo.before else { return false }
    writeUndo.stopRecording()
    for number in writeUndo.numbers.reversed() {
      floats[number.id] = number.float
      integers[number.id] = number.integer
    }
    if writeUndo.hasResetTexts { putBackTexts(writeUndo.texts) }
    for replaced in writeUndo.colors.reversed() { colors[replaced.id] = replaced.color }
    for (runtime, motion) in writeUndo.motions.reversed() { runtime.motion = motion }
    for id in writeUndo.startedAnimationIDs { floatAnimationRuntimes[id] = nil }
    claimedSystemIDs.subtract(writeUndo.claimedSystemIDs)
    (frameTimeSeconds, frameWallClock) = (before.timeSeconds, before.wallClock)
    putBack(before)
    for replaced in writeUndo.tracks.reversed() {
      visibilityTracker.putBack(replaced.track, of: replaced.id)
    }
    writeUndo.clear()
    return true
  }

  private func putBack(_ before: NativeSwiftFloatWriteUndo.Before) {
    let variableID = before.variableID
    func setMembership(of ids: inout Set<Int>, to isMember: Bool) {
      if isMember { ids.insert(variableID) } else { ids.remove(variableID) }
    }
    setMembership(of: &overriddenFloats, to: before.isOverridden)
    setMembership(of: &claimedSystemIDs, to: before.isClaimed)
    setMembership(of: &writtenFloatIDs, to: before.isWrittenFloat)
    setMembership(of: &writtenIntegerAndTextIDs, to: before.isWrittenInteger)
    lastMeasuredComponents = before.measuredComponents
    firstPaintSeconds = before.firstPaintSeconds
    scrollSettles = before.scrollSettles
    resolvedFrameTime = before.resolvedFrameTime
    staticSnapshotCache = before.staticSnapshotCache
  }
}
