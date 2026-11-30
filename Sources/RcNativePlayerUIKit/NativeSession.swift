#if canImport(Foundation)
  import Foundation
  #if canImport(RcNativePlayerCore)
    @_spi(RemoteComposeController) import RcNativePlayerCore
  #endif

  public enum RemoteComposeNativePlayerActionValue: Equatable, Sendable {
    case none
    case float(Float)
    case integer(Int)
    case text(String)
    case floatList([Float])
  }

  public enum RemoteComposeNativePlayerEvent: Equatable, Sendable {
    case action(id: Int)
    case actionWithMetadata(id: Int, metadata: String)
    case namedAction(name: String, value: RemoteComposeNativePlayerActionValue)
    case haptic(type: Int)
    case playSound(id: Int, data: Data)
    case debug(message: String, value: Float, flags: Int)
  }

  extension RemoteComposeNativeNamedValue {
    /// This value as the core reads and writes it.
    var coreValue: NativeSwiftNamedValue {
      switch self {
      case .text(let value): .text(value)
      case .float(let value): .float(value)
      case .integer(let value): .integer(value)
      case .color(let argb): .color(argb)
      case .long(let value): .long(value)
      case .floatArray(let values): .floatArray(values)
      }
    }
  }

  /// The name the frame model and the sample harnesses know the engine's frame type by.
  typealias NativeSnapshotSessionHandle = NativePlayerEngine

  /// Serial owner of one open document: the retained pure-Swift session, the time of the frame the
  /// host last presented, and the application of host input against that time.
  ///
  /// Every method is synchronous inside the actor, so no two operations on the session interleave.
  /// Ordering between operations is the caller's: the UIKit player feeds frames and input to one
  /// engine from a single serial pump, and never has more than one call outstanding.
  actor NativePlayerEngine {
    /// One unit of host input, applied at the engine's presented frame time.
    enum Input: Sendable {
      var isScrollLayout: Bool {
        if case .scrollLayout = self { true } else { false }
      }

      /// This input and `next` as one, when both are scroll layouts, so queued layouts cost one
      /// apply; see `NativeScrollLayoutHandOff.followed(by:)`.
      func coalescing(_ next: Input) -> Input? {
        guard case .scrollLayout(let earlier) = self, case .scrollLayout(let later) = next else {
          return nil
        }
        return .scrollLayout(earlier.followed(by: later))
      }

      /// A host's write of a named variable.
      case setNamed(String, value: RemoteComposeNativeNamedValue)
      /// A host's clear of a named variable: back to the document's value.
      case clearNamed(String)
      case gesture(NativeSwiftGestureKind, componentID: Int, sample: NativeSwiftPointerSample?)
      case clickAreas(x: Float, y: Float)
      case customFloat(Float, componentID: Int, propertyID: Int)
      case customText(String, componentID: Int, propertyID: Int)
      /// A settled scroll layout a document view handed over.
      case scrollLayout(NativeScrollLayoutHandOff)
    }

    struct Frame: Sendable {
      let snapshot: NativeSwiftDocumentSnapshot
      let effects: [RemoteComposeNativePlayerEvent]
      /// The host's absolute time at the instant this frame was resolved, so a refinement of the
      /// frame resolves its calendar fields against the same instant rather than a later one.
      let wallClock: NativeSwiftWallClock?

      /// The session as this frame left it, for re-resolving the frame once the host knows its
      /// real geometry; copied only when a refinement runs (see `NativeFrameSessionCopy`).
      ///
      /// Carried per frame rather than held once because its state is frozen at the frame, and a
      /// document's state moves — a gesture, a set value, the clock. Nil when the document binds no
      /// component geometry and reads no scroll extent, which is almost all of them.
      let sessionCopy: NativeFrameSessionCopy?
      /// The scroll layout the session held when it resolved this frame: a layout that measures
      /// the same extents changes nothing a refinement would load.
      let heldScrollLayout: [Int: NativeSwiftScrollMeasurement]

      /// - Parameter engineInvalidatesCopy: whether the caller tells the copy before it changes
      ///   `session` (`liveSessionWillChange`), so it can be made lazily. Otherwise, and for a
      ///   document refined every frame because it binds a component size, it is made now.
      init(
        session: NativeSwiftDocumentSession, snapshot: NativeSwiftDocumentSnapshot,
        wallClock: NativeSwiftWallClock?,
        heldScrollLayout: [Int: NativeSwiftScrollMeasurement] = [:],
        workCount: NativeSessionWorkCount = NativeSessionWorkCount(),
        engineInvalidatesCopy: Bool = false
      ) {
        self.snapshot = snapshot
        effects = session.takeFrameEffects().map(remoteComposeNativeEvent)
        self.wallClock = wallClock
        self.heldScrollLayout = heldScrollLayout
        let copiesNow = !engineInvalidatesCopy || !snapshot.sizeBoundComponents.isEmpty
        sessionCopy =
          snapshot.boundComponents.isEmpty
          ? nil
          : NativeFrameSessionCopy(of: session, workCount: workCount, copiesNow: copiesNow)
      }
    }

    struct Update: Sendable {
      let accepted: Bool
      /// Nil only for a scroll layout that loaded nothing new into a frame the view shows.
      let frame: Frame?
      let events: [RemoteComposeNativePlayerEvent]
      /// The document time `frame` was resolved at.
      let timeSeconds: TimeInterval
    }

    /// The open document's state. Read through `changingSession()` by anything that may change
    /// it, so the latest frame's copy is taken first when its view may still need it.
    private let liveSession: NativeSwiftDocumentSession
    /// The latest frame's copy of the session, until the session next changes.
    private var latestFrameCopy: NativeFrameSessionCopy?
    /// The scroll layout the live session last loaded, which its frames carry.
    private var heldScrollLayout: [Int: NativeSwiftScrollMeasurement] = [:]
    /// The whole-document resolves and session copies this engine's frames cost, its own and its
    /// frames' refinements. Internal: tests and measurements read it.
    nonisolated let workCount: NativeSessionWorkCount
    /// The host's wall clock, as of the last frame. Input updates re-resolve the document, and a
    /// geometry that reads a calendar field has to resolve against the same instant a frame did.
    private var wallClock: NativeSwiftWallClock?
    /// The time of the frame the host last presented. Input resolves against it, so the frame an
    /// input produces continues the one on screen rather than one the host resolved but dropped.
    private(set) var frameTime: TimeInterval = 0

    private init(
      session: NativeSwiftDocumentSession, wallClock: NativeSwiftWallClock?,
      workCount: NativeSessionWorkCount, firstFrameCopy: NativeFrameSessionCopy?
    ) {
      liveSession = session
      self.wallClock = wallClock
      self.workCount = workCount
      latestFrameCopy = firstFrameCopy
    }

    /// Decodes `data` once, for one or more sessions to open over it. Asynchronous so the decode,
    /// which is proportional to the document, runs off the caller's actor.
    static func prepare(data: Data, maximumDocumentBytes: Int) async throws
      -> NativeSwiftPreparedDocument
    {
      guard data.count <= maximumDocumentBytes, data.count <= Int(Int32.max) else {
        throw RemoteComposeNativeLimitError.documentTooLarge(
          actual: data.count, maximum: min(maximumDocumentBytes, Int(Int32.max)))
      }
      do {
        try Task.checkCancellation()
        return try NativeSwiftPreparedDocument.decode(data: data)
      } catch is CancellationError {
        throw CancellationError()
      } catch let error as NativeSwiftCoreError {
        throw RemoteComposeNativePlayerError.decode(error.description)
      } catch {
        throw RemoteComposeNativePlayerError.decode(error.localizedDescription)
      }
    }

    /// Decodes `data` and opens a session over it; see `open(prepared:...)`.
    static func open(
      data: Data, maximumDocumentBytes: Int, hostDensity: Float = 1, hostFontScale: Float = 1,
      wallClock: NativeSwiftWallClock? = nil, visibilityAnimations: Bool = true,
      namedValues: [(name: String, value: NativeSwiftNamedValue)] = []
    ) async throws -> (NativePlayerEngine, Frame) {
      try await open(
        prepared: await prepare(data: data, maximumDocumentBytes: maximumDocumentBytes),
        hostDensity: hostDensity, hostFontScale: hostFontScale, wallClock: wallClock,
        visibilityAnimations: visibilityAnimations, namedValues: namedValues)
    }

    /// - Parameters:
    ///   - hostDensity: what a deferred-density capture resolves against. Supplied at open rather
    ///     than set afterwards because the first frame is produced here, and a document that reads
    ///     `ID_DENSITY` would otherwise resolve its very first geometry against the wrong value and
    ///     only correct itself on the next frame.
    ///   - wallClock: the host's absolute time, for the first frame. See `NativeSwiftWallClock`.
    ///   - visibilityAnimations: whether custom visibility animations play; see
    ///     `NativeSwiftDocumentSession.setVisibilityAnimationsEnabled`.
    ///   - namedValues: named values applied, in order, before the first frame is resolved, so
    ///     that frame already shows them, each to the variable the document declares under exactly
    ///     that name (`restoreNamedValue`). One the document does not declare, or that does not
    ///     fit its variable, is skipped, as a declined write is; one that breaks a limit fails the
    ///     first frame, and the caller opens again without it.
    static func open(
      prepared: NativeSwiftPreparedDocument, hostDensity: Float = 1, hostFontScale: Float = 1,
      wallClock: NativeSwiftWallClock? = nil, visibilityAnimations: Bool = true,
      namedValues: [(name: String, value: NativeSwiftNamedValue)] = []
    ) async throws -> (NativePlayerEngine, Frame) {
      do {
        try Task.checkCancellation()
        let session = NativeSwiftDocumentSession.open(prepared: prepared)
        session.setHostDensity(hostDensity, fontScale: hostFontScale)
        session.setVisibilityAnimationsEnabled(visibilityAnimations)
        for (name, value) in namedValues { session.restoreNamedValue(value, forDeclaredName: name) }
        let workCount = NativeSessionWorkCount()
        let snapshot = try session.snapshot(wallClock: wallClock)
        workCount.recordResolve()
        let frame = Frame(
          session: session, snapshot: snapshot, wallClock: wallClock, workCount: workCount,
          engineInvalidatesCopy: true)
        try Task.checkCancellation()
        return (
          NativePlayerEngine(
            session: session, wallClock: wallClock, workCount: workCount,
            firstFrameCopy: frame.sessionCopy),
          frame
        )
      } catch is CancellationError {
        throw CancellationError()
      } catch let error as NativeSwiftCoreError {
        throw RemoteComposeNativePlayerError.decode(error.description)
      } catch {
        throw RemoteComposeNativePlayerError.decode(error.localizedDescription)
      }
    }

    /// What a host may write by name; immutable, so it is read without the actor.
    nonisolated var declarations: NativeSwiftNamedVariableDeclarations {
      liveSession.namedVariableDeclarations
    }

    /// The named values a write set since this session opened — the host's or the document's own
    /// — for the session that replaces it to start from. See `writtenNamedValues` on the core.
    func writtenNamedValues() -> [(name: String, value: NativeSwiftNamedValue)] {
      liveSession.writtenNamedValues()
    }

    /// Forwards the host's density to the retained document; see `setHostDensity` on the core.
    func setHostDensity(_ density: Float, fontScale: Float) {
      changingSession().setHostDensity(density, fontScale: fontScale)
    }

    /// - Parameter visibilityAnimations: whether custom visibility animations play from this frame
    ///   on: a host stops them when it stops advancing frames for Reduce Motion.
    func frame(
      at timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
      visibilityAnimations: Bool = true
    ) async throws -> Frame {
      do {
        self.wallClock = wallClock
        changingSession().setVisibilityAnimationsEnabled(visibilityAnimations)
        return try resolvedFrame(at: timeSeconds)
      } catch {
        throw RemoteComposeNativePlayerError.decode(error.localizedDescription)
      }
    }

    /// Record that the host presented the frame it resolved at `timeSeconds`.
    func present(frameTime timeSeconds: TimeInterval) {
      frameTime = timeSeconds
    }

    /// Apply one host input at the presented frame time and resolve the resulting frame.
    func apply(_ input: Input) throws -> Update {
      let time = frameTime
      switch input {
      case .setNamed(let name, .float(let value)):
        return try setFloat(value, for: name, at: time)
      case .setNamed(let name, .text(let value)):
        return try setString(value, for: name, at: time)
      case .setNamed(let name, .color(let argb)):
        return try setColor(argb, for: name, at: time)
      case .setNamed(let name, .integer(let value)):
        return try setInteger(value, for: name, at: time)
      case .setNamed(let name, .long(let value)):
        return try update(
          accepted: changingSession().setLong(value, for: name), timeSeconds: time)
      case .setNamed(let name, .floatArray(let values)):
        return try update(
          accepted: changingSession().setFloatArray(values, for: name), timeSeconds: time)
      case .clearNamed(let name):
        return try update(
          accepted: changingSession().clearNamedValue(name), timeSeconds: time)
      case .gesture(let kind, let componentID, let sample):
        return try gesture(kind, componentID: componentID, sample: sample, at: time)
      case .clickAreas(let x, let y):
        return try clickAreas(x: x, y: y, at: time)
      case .customFloat(let value, let componentID, let propertyID):
        return try returnCustomFloat(
          value, componentID: componentID, propertyID: propertyID, at: time)
      case .customText(let value, let componentID, let propertyID):
        return try returnCustomText(
          value, componentID: componentID, propertyID: propertyID, at: time)
      case .scrollLayout(let handOff):
        return try applyScrollLayout(handOff, at: time)
      }
    }

    func click(componentID: Int, at timeSeconds: TimeInterval) throws -> Update {
      guard
        let nativeEvents = try changingSession().click(
          componentID: componentID, timeSeconds: timeSeconds)
      else { return try unchangedUpdate(timeSeconds: timeSeconds) }
      return try eventUpdate(nativeEvents, timeSeconds: timeSeconds)
    }

    func gesture(
      _ kind: NativeSwiftGestureKind, componentID: Int,
      sample: NativeSwiftPointerSample? = nil, at timeSeconds: TimeInterval
    ) throws -> Update {
      guard
        let nativeEvents = try changingSession().gesture(
          kind, componentID: componentID, sample: sample, timeSeconds: timeSeconds)
      else { return try unchangedUpdate(timeSeconds: timeSeconds) }
      return try eventUpdate(nativeEvents, timeSeconds: timeSeconds)
    }

    func clickAreas(x: Float, y: Float, at timeSeconds: TimeInterval) throws -> Update {
      guard let events = try changingSession().clickAreas(x: x, y: y, timeSeconds: timeSeconds)
      else {
        return try unchangedUpdate(timeSeconds: timeSeconds)
      }
      return try eventUpdate(events, timeSeconds: timeSeconds)
    }

    private func eventUpdate(
      _ nativeEvents: [NativeSwiftEvent], timeSeconds: TimeInterval
    ) throws -> Update {
      let events = nativeEvents.map(remoteComposeNativeEvent)
      let frame = try resolvedFrame(at: timeSeconds)
      return Update(
        accepted: true,
        frame: frame,
        events: events + frame.effects,
        timeSeconds: timeSeconds)
    }

    func setFloat(_ value: Float, for name: String, at timeSeconds: TimeInterval) throws -> Update {
      return try update(
        accepted: changingSession().setFloat(value, for: name), timeSeconds: timeSeconds)
    }

    func setString(_ value: String, for name: String, at timeSeconds: TimeInterval) throws -> Update
    {
      return try update(
        accepted: changingSession().setString(value, for: name), timeSeconds: timeSeconds)
    }

    func setColor(_ argb: UInt32, for name: String, at timeSeconds: TimeInterval) throws -> Update {
      return try update(
        accepted: changingSession().setColor(argb, for: name), timeSeconds: timeSeconds)
    }

    func setInteger(_ value: Int, for name: String, at timeSeconds: TimeInterval) throws -> Update {
      return try update(
        accepted: changingSession().setInteger(value, for: name), timeSeconds: timeSeconds)
    }

    func returnCustomFloat(
      _ value: Float, componentID: Int, propertyID: Int, at timeSeconds: TimeInterval
    ) throws -> Update {
      let accepted = changingSession().returnCustomFloat(
        value, componentID: componentID, propertyID: propertyID)
      return try update(accepted: accepted, timeSeconds: timeSeconds)
    }

    func returnCustomText(
      _ value: String, componentID: Int, propertyID: Int, at timeSeconds: TimeInterval
    ) throws -> Update {
      let accepted = changingSession().returnCustomText(
        value, componentID: componentID, propertyID: propertyID)
      return try update(accepted: accepted, timeSeconds: timeSeconds)
    }

    private func unchangedUpdate(timeSeconds: TimeInterval = 0) throws -> Update {
      try update(accepted: false, timeSeconds: timeSeconds)
    }

    /// Loads a scroll layout a document view handed over. A layout that changes the session's
    /// extents is resolved into a frame, so the player installs it as it does any input's.
    private func applyScrollLayout(
      _ handOff: NativeScrollLayoutHandOff, at timeSeconds: TimeInterval
    ) throws -> Update {
      let unchanged = Update(accepted: false, frame: nil, events: [], timeSeconds: timeSeconds)
      if handOff.isShown, handOff.measurements == heldScrollLayout { return unchanged }
      let loadedNewExtents = changingSession().publishScrollLayout(handOff.measurements)
      heldScrollLayout = handOff.latestMeasurements
      guard loadedNewExtents || !handOff.isShown else { return unchanged }
      return try update(accepted: loadedNewExtents, timeSeconds: timeSeconds)
    }

    /// The live session, for a call that may change it. The latest frame's copy is taken first
    /// unless its view laid the frame out without one, so a refinement still sees that frame.
    private func changingSession() -> NativeSwiftDocumentSession {
      latestFrameCopy?.liveSessionWillChange()
      latestFrameCopy = nil
      return liveSession
    }

    /// The live session resolved at `timeSeconds`, as a frame.
    private func resolvedFrame(at timeSeconds: TimeInterval) throws -> Frame {
      let session = changingSession()
      // A write since (a host's, an action's) may have replaced an extent the layout loads; AndroidX's
      // next layout pass loads it again. Changes nothing when the extents still hold.
      session.publishScrollLayout(heldScrollLayout)
      let snapshot = try session.snapshot(timeSeconds: timeSeconds, wallClock: wallClock)
      workCount.recordResolve()
      let frame = Frame(
        session: liveSession, snapshot: snapshot, wallClock: wallClock,
        heldScrollLayout: heldScrollLayout, workCount: workCount, engineInvalidatesCopy: true)
      latestFrameCopy = frame.sessionCopy
      return frame
    }

    private func update(accepted: Bool, timeSeconds: TimeInterval) throws -> Update {
      let frame = try resolvedFrame(at: timeSeconds)
      return Update(
        accepted: accepted,
        frame: frame,
        events: frame.effects,
        timeSeconds: timeSeconds)
    }
  }

  private func remoteComposeNativeEvent(_ event: NativeSwiftEvent)
    -> RemoteComposeNativePlayerEvent
  {
    switch event {
    case .namedAction(let name, let value):
      let publicValue: RemoteComposeNativePlayerActionValue
      switch value {
      case .none: publicValue = .none
      case .float(let value): publicValue = .float(value)
      case .integer(let value): publicValue = .integer(value)
      case .text(let value): publicValue = .text(value)
      }
      return .namedAction(name: name, value: publicValue)
    case .action(let id): return .action(id: id)
    case .actionWithMetadata(let id, let metadata):
      return .actionWithMetadata(id: id, metadata: metadata)
    case .haptic(let type): return .haptic(type: type)
    case .playSound(let id, let data): return .playSound(id: id, data: data)
    }
  }

  /// A settled scroll layout a document view hands its live session.
  struct NativeScrollLayoutHandOff: Equatable, Sendable {
    /// What the layout measured of each scroll whose extents the document reads.
    let measurements: [Int: NativeSwiftScrollMeasurement]
    /// Whether the view shows a frame resolved from these extents; one it does not show (its
    /// refinement was refused, or the player asked again) gets a frame even if nothing changed.
    let isShown: Bool
    /// The last merged layout's own measurements: what the view measures now, which the session
    /// holds, without a scroll an earlier layout measured and this one did not (one gone since).
    let latestMeasurements: [Int: NativeSwiftScrollMeasurement]

    init(measurements: [Int: NativeSwiftScrollMeasurement], isShown: Bool) {
      self.init(measurements: measurements, isShown: isShown, latestMeasurements: measurements)
    }

    private init(
      measurements: [Int: NativeSwiftScrollMeasurement], isShown: Bool,
      latestMeasurements: [Int: NativeSwiftScrollMeasurement]
    ) {
      self.measurements = measurements
      self.isShown = isShown
      self.latestMeasurements = latestMeasurements
    }

    /// This layout and a later one as one: each scroll's latest measurement, shown only if both
    /// were. Bounded by the number of measured scrolls however many layouts merge.
    func followed(by later: NativeScrollLayoutHandOff) -> NativeScrollLayoutHandOff {
      NativeScrollLayoutHandOff(
        measurements: measurements.merging(later.measurements) { _, latest in latest },
        isShown: isShown && later.isShown, latestMeasurements: later.latestMeasurements)
    }
  }

  /// The live session as one frame left it, copied only when a refinement of that frame needs it.
  ///
  /// The view copies it when it first refines; otherwise the engine copies it just before it next
  /// changes the session, unless the view waived it. Most frames need no refinement, so no copy.
  final class NativeFrameSessionCopy: @unchecked Sendable {
    private let lock = NSLock()
    /// The live session while it still holds this frame's state; nil once the engine changed it.
    private var unchangedLiveSession: NativeSwiftDocumentSession?
    /// The copy, once made.
    private var copy: NativeSwiftDocumentSession?
    /// Whether the view laid the frame out without refining it, so the engine need not copy it.
    private var isWaived = false
    private let workCount: NativeSessionWorkCount

    /// - Parameter copiesNow: make the copy at once, on the caller's thread.
    init(
      of session: NativeSwiftDocumentSession, workCount: NativeSessionWorkCount, copiesNow: Bool
    ) {
      unchangedLiveSession = session
      self.workCount = workCount
      if copiesNow { _ = makeCopy() }
    }

    /// The frame re-resolved against `measuredComponents` at its own instant, or nil when the
    /// session changed before the view asked and after it waived the copy. The view refines on the
    /// main actor only, so the copy is never resolved concurrently.
    func refinedSnapshot(
      timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
      measuredComponents: [Int: NativeSwiftMeasuredSize]
    ) throws -> NativeSwiftDocumentSnapshot? {
      guard let session = locked({ copy ?? makeCopy() }) else { return nil }
      workCount.recordResolve()
      return try session.snapshot(
        timeSeconds: timeSeconds, wallClock: wallClock, measuredComponents: measuredComponents)
    }

    /// The view laid the frame out without refining it: the engine changes the session without
    /// copying it first. A later refinement still gets a copy while the session is unchanged.
    func waive() { locked { isWaived = true } }

    /// The engine is about to change the live session: the copy is made now unless it was waived.
    func liveSessionWillChange() {
      locked {
        if copy == nil, !isWaived { _ = makeCopy() }
        unchangedLiveSession = nil
      }
    }

    /// A copy of the unchanged live session, kept; nil once it changed. Called with the lock held.
    private func makeCopy() -> NativeSwiftDocumentSession? {
      guard let unchangedLiveSession else { return nil }
      let made = unchangedLiveSession.detachedCopy()
      workCount.recordCopy()
      copy = made
      return made
    }

    private func locked<Result>(_ body: () -> Result) -> Result {
      lock.lock()
      defer { lock.unlock() }
      return body()
    }
  }

  /// How many whole-document resolves and session copies a document's frames cost.
  ///
  /// Counted from the engine's actor and from the main actor's refinements, so it is locked; with
  /// an iOS 13 floor that is an `NSLock`, as in `RemoteComposeNativeInputAvailability`.
  final class NativeSessionWorkCount: @unchecked Sendable {
    private let lock = NSLock()
    private var resolveTotal = 0
    private var copyTotal = 0

    /// Snapshots taken: the engine's of its live session, and refinements of a frame's copy.
    var resolves: Int { locked { resolveTotal } }
    /// Detached copies of the live session made for refinements.
    var copies: Int { locked { copyTotal } }

    func recordResolve() { locked { resolveTotal += 1 } }
    func recordCopy() { locked { copyTotal += 1 } }

    private func locked<Result>(_ body: () -> Result) -> Result {
      lock.lock()
      defer { lock.unlock() }
      return body()
    }
  }

  /// A first-in, first-out queue that refuses elements beyond a fixed capacity.
  ///
  /// The UIKit player holds pending host input here instead of chaining a retained `Task` per
  /// input, so a burst of gestures or `set*` calls costs one slot each and cannot grow unbounded.
  struct NativeBoundedQueue<Element> {
    let capacity: Int
    private var storage: [Element] = []
    private var head = 0

    init(capacity: Int) {
      precondition(capacity > 0, "a bounded queue needs room for at least one element")
      self.capacity = capacity
    }

    var count: Int { storage.count - head }
    var isEmpty: Bool { count == 0 }

    /// Appends `element`, or replaces the last element with `merge`'s combination of the two when
    /// it gives one, which needs no room. Returns false and leaves the queue unchanged when it is
    /// full and nothing merged.
    @discardableResult
    mutating func append(
      _ element: Element, mergingWithLast merge: (_ last: Element, _ next: Element) -> Element?
    ) -> Bool {
      if count > 0, let merged = merge(storage[storage.count - 1], element) {
        storage[storage.count - 1] = merged
        return true
      }
      return append(element)
    }

    func contains(where predicate: (Element) -> Bool) -> Bool {
      storage[head...].contains(where: predicate)
    }

    /// Appends `element`, or returns false and leaves the queue unchanged when it is full.
    @discardableResult
    mutating func append(_ element: Element) -> Bool {
      guard count < capacity else { return false }
      storage.append(element)
      return true
    }

    mutating func popFirst() -> Element? {
      guard head < storage.count else { return nil }
      let element = storage[head]
      head += 1
      if head == storage.count {
        storage.removeAll(keepingCapacity: true)
        head = 0
      } else if head >= capacity {
        storage.removeFirst(head)
        head = 0
      }
      return element
    }

    /// Empties the queue, returning what it held in arrival order.
    mutating func removeAll() -> [Element] {
      let remaining = Array(storage[head...])
      storage.removeAll()
      head = 0
      return remaining
    }
  }
#endif
