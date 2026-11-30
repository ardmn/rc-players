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

      /// A host's write of a named variable.
      case setNamed(String, value: RemoteComposeNativeNamedValue)
      /// A host's clear of a named variable: back to the document's value.
      case clearNamed(String)
      case gesture(NativeSwiftGestureKind, componentID: Int, sample: NativeSwiftPointerSample?)
      case clickAreas(x: Float, y: Float)
      case customFloat(Float, componentID: Int, propertyID: Int)
      case customText(String, componentID: Int, propertyID: Int)
      /// What the host's layout measured of the scrolls whose extents the document reads.
      case scrollLayout([Int: NativeSwiftScrollMeasurement])
    }

    struct Frame: Sendable {
      let snapshot: NativeSwiftDocumentSnapshot
      let effects: [RemoteComposeNativePlayerEvent]
      /// The host's absolute time at the instant this frame was resolved, so a refinement of the
      /// frame resolves its calendar fields against the same instant rather than a later one.
      let wallClock: NativeSwiftWallClock?

      /// A detached session for re-resolving this frame once the host knows its real geometry.
      ///
      /// Carried per frame rather than held once because its state is frozen when taken, and a
      /// document's state moves — a gesture, a set value, the clock. Nil when the document binds no
      /// component geometry and reads no scroll extent, which is almost all of them, so the copy is
      /// not paid for unnecessarily.
      let refiner: NativeSwiftDocumentSession?
      /// Where the resolves and copies of this frame's session are counted.
      let workCount: NativeSessionWorkCount

      init(
        session: NativeSwiftDocumentSession, snapshot: NativeSwiftDocumentSnapshot,
        wallClock: NativeSwiftWallClock?, workCount: NativeSessionWorkCount = NativeSessionWorkCount()
      ) {
        self.snapshot = snapshot
        effects = session.takeFrameEffects().map(remoteComposeNativeEvent)
        self.wallClock = wallClock
        self.workCount = workCount
        if snapshot.boundComponents.isEmpty {
          refiner = nil
        } else {
          refiner = session.detachedCopy()
          workCount.recordCopy()
        }
      }
    }

    struct Update: Sendable {
      let accepted: Bool
      let frame: Frame
      let events: [RemoteComposeNativePlayerEvent]
      /// The document time `frame` was resolved at.
      let timeSeconds: TimeInterval
    }

    private let session: NativeSwiftDocumentSession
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
      workCount: NativeSessionWorkCount
    ) {
      self.session = session
      self.wallClock = wallClock
      self.workCount = workCount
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
          session: session, snapshot: snapshot, wallClock: wallClock, workCount: workCount)
        try Task.checkCancellation()
        return (
          NativePlayerEngine(session: session, wallClock: wallClock, workCount: workCount), frame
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
      session.namedVariableDeclarations
    }

    /// The named values a write set since this session opened — the host's or the document's own
    /// — for the session that replaces it to start from. See `writtenNamedValues` on the core.
    func writtenNamedValues() -> [(name: String, value: NativeSwiftNamedValue)] {
      session.writtenNamedValues()
    }

    /// Forwards the host's density to the retained document; see `setHostDensity` on the core.
    func setHostDensity(_ density: Float, fontScale: Float) {
      session.setHostDensity(density, fontScale: fontScale)
    }

    /// - Parameter visibilityAnimations: whether custom visibility animations play from this frame
    ///   on: a host stops them when it stops advancing frames for Reduce Motion.
    func frame(
      at timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock?,
      visibilityAnimations: Bool = true
    ) async throws -> Frame {
      do {
        self.wallClock = wallClock
        session.setVisibilityAnimationsEnabled(visibilityAnimations)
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
        return try update(accepted: session.setLong(value, for: name), timeSeconds: time)
      case .setNamed(let name, .floatArray(let values)):
        return try update(accepted: session.setFloatArray(values, for: name), timeSeconds: time)
      case .clearNamed(let name):
        return try update(accepted: session.clearNamedValue(name), timeSeconds: time)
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
      case .scrollLayout(let measured):
        return try update(accepted: session.publishScrollLayout(measured), timeSeconds: time)
      }
    }

    func click(componentID: Int, at timeSeconds: TimeInterval) throws -> Update {
      guard
        let nativeEvents = try session.click(
          componentID: componentID, timeSeconds: timeSeconds)
      else { return try unchangedUpdate(timeSeconds: timeSeconds) }
      return try eventUpdate(nativeEvents, timeSeconds: timeSeconds)
    }

    func gesture(
      _ kind: NativeSwiftGestureKind, componentID: Int,
      sample: NativeSwiftPointerSample? = nil, at timeSeconds: TimeInterval
    ) throws -> Update {
      guard
        let nativeEvents = try session.gesture(
          kind, componentID: componentID, sample: sample, timeSeconds: timeSeconds)
      else { return try unchangedUpdate(timeSeconds: timeSeconds) }
      return try eventUpdate(nativeEvents, timeSeconds: timeSeconds)
    }

    func clickAreas(x: Float, y: Float, at timeSeconds: TimeInterval) throws -> Update {
      guard let events = try session.clickAreas(x: x, y: y, timeSeconds: timeSeconds) else {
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
        accepted: session.setFloat(value, for: name), timeSeconds: timeSeconds)
    }

    func setString(_ value: String, for name: String, at timeSeconds: TimeInterval) throws -> Update
    {
      return try update(
        accepted: session.setString(value, for: name), timeSeconds: timeSeconds)
    }

    func setColor(_ argb: UInt32, for name: String, at timeSeconds: TimeInterval) throws -> Update {
      return try update(
        accepted: session.setColor(argb, for: name), timeSeconds: timeSeconds)
    }

    func setInteger(_ value: Int, for name: String, at timeSeconds: TimeInterval) throws -> Update {
      return try update(
        accepted: session.setInteger(value, for: name), timeSeconds: timeSeconds)
    }

    func returnCustomFloat(
      _ value: Float, componentID: Int, propertyID: Int, at timeSeconds: TimeInterval
    ) throws -> Update {
      let accepted = session.returnCustomFloat(
        value, componentID: componentID, propertyID: propertyID)
      return try update(accepted: accepted, timeSeconds: timeSeconds)
    }

    func returnCustomText(
      _ value: String, componentID: Int, propertyID: Int, at timeSeconds: TimeInterval
    ) throws -> Update {
      let accepted = session.returnCustomText(
        value, componentID: componentID, propertyID: propertyID)
      return try update(accepted: accepted, timeSeconds: timeSeconds)
    }

    private func unchangedUpdate(timeSeconds: TimeInterval = 0) throws -> Update {
      try update(accepted: false, timeSeconds: timeSeconds)
    }

    /// The live session resolved at `timeSeconds`, as a frame.
    private func resolvedFrame(at timeSeconds: TimeInterval) throws -> Frame {
      let snapshot = try session.snapshot(timeSeconds: timeSeconds, wallClock: wallClock)
      workCount.recordResolve()
      return Frame(session: session, snapshot: snapshot, wallClock: wallClock, workCount: workCount)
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
