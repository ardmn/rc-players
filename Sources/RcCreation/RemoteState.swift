import RcWireOperations

/// A value a view owns where it is inserted, as SwiftUI's `State`, kept and written by the player.
///
/// ```swift
/// struct WiFiRow: RemoteView {
///   @RemoteState private var isOn = false
///
///   var body: some RemoteView {
///     RemoteVStack {
///       RemoteToggle("Wi-Fi", isOn: $isOn)
///       RemoteIf(isOn) { RemoteText("Connected") }
///     }
///   }
/// }
/// ```
///
/// Each insertion of a view gets its own storage, as in SwiftUI. Read the value in a remote
/// condition or expression; pass `$isOn` to ``RemoteAction``s, a toggle or a child's binding.
///
/// The storage has no name, so hosts cannot see it: share host values through ``RemoteVariable``.
@propertyWrapper
public struct RemoteState<Value: Hashable & Sendable>: Sendable {
  let storage: RemoteStateStorage
  private let read: @Sendable (RemoteStateSlot) -> Value

  private init(storage: RemoteStateStorage, read: @escaping @Sendable (RemoteStateSlot) -> Value) {
    self.storage = storage
    self.read = read
  }

  /// The value at this view's insertion, as the player reads it.
  public var wrappedValue: Value { read(RemoteStateInstallations.current?.slot(for: storage)) }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> { RemoteBinding(read: wrappedValue) }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool) {
    let initial = RemoteStateStorage.Initial(wrappedValue.int)
    self.init(storage: RemoteStateStorage(initial)) { slot in
      RemoteBool(int: RemoteInt(node: RemoteInt.Node(slot)))
    }
  }

  public init(initialValue: RemoteBool) { self.init(wrappedValue: initialValue) }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt) {
    self.init(storage: RemoteStateStorage(.init(wrappedValue))) { slot in
      RemoteInt(node: RemoteInt.Node(slot))
    }
  }

  public init(initialValue: RemoteInt) { self.init(wrappedValue: initialValue) }
}

extension RemoteState where Value == RemoteFloat {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: RemoteFloat) {
    let initial: RemoteStateStorage.Initial =
      wrappedValue.constant.map { .float($0) } ?? .notConstant
    self.init(storage: RemoteStateStorage(initial)) { slot in
      RemoteFloat(node: RemoteFloat.Node(slot))
    }
  }

  @_disfavoredOverload
  public init(initialValue: RemoteFloat) { self.init(wrappedValue: initialValue) }
}

extension RemoteState where Value == RemoteString {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: RemoteString) {
    let initial: RemoteStateStorage.Initial =
      if case .constant(let text) = wrappedValue.node { .string(text) } else { .notConstant }
    self.init(storage: RemoteStateStorage(initial)) { slot in
      RemoteString(node: RemoteString.Node(slot))
    }
  }

  public init(initialValue: RemoteString) { self.init(wrappedValue: initialValue) }
}

/// A view's access to a value it does not own, as SwiftUI's `Binding`: actions write the owner's
/// ``RemoteState`` or the host's ``RemoteVariable``.
///
/// ```swift
/// struct WiFiSwitch: RemoteView {
///   @RemoteBinding var isOn: RemoteBool
///   var body: some RemoteView { RemoteToggle("Wi-Fi", isOn: $isOn) }
/// }
///
/// WiFiSwitch(isOn: $isOn)
/// ```
@propertyWrapper
public struct RemoteBinding<Value: Hashable & Sendable>: Hashable, Sendable {
  /// The owner's value, as the player reads it.
  public var wrappedValue: Value { read }

  /// This binding, as `$isOn` in a view that received it.
  public var projectedValue: RemoteBinding<Value> { self }

  private let read: Value

  init(read: Value) { self.read = read }

  /// The binding a view received as `$isOn`, as SwiftUI's `Binding.init(projectedValue:)`.
  public init(projectedValue: RemoteBinding<Value>) { self = projectedValue }
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) { self.init(read: RemoteBool(variable)) }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) { self.init(read: RemoteInt(variable)) }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) { self.init(read: RemoteFloat(variable)) }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) { self.init(read: RemoteString(variable)) }
}

extension RemoteAction {
  /// Flips `binding`: what a switch does when tapped.
  public static func toggle(_ binding: RemoteBinding<RemoteBool>) -> RemoteAction {
    let current = binding.wrappedValue
    return RemoteAction(kind: .setIntTo(current.int.node, (!current).int))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner.
  public static func set(_ binding: RemoteBinding<RemoteBool>, to value: RemoteBool)
    -> RemoteAction
  {
    RemoteAction(kind: .setIntTo(binding.wrappedValue.int.node, value.int))
  }

  public static func set(_ binding: RemoteBinding<RemoteInt>, to value: RemoteInt)
    -> RemoteAction
  {
    RemoteAction(kind: .setIntTo(binding.wrappedValue.node, value))
  }

  public static func set(_ binding: RemoteBinding<RemoteFloat>, to value: RemoteFloat)
    -> RemoteAction
  {
    RemoteAction(kind: .setFloatTo(binding.wrappedValue.node, value))
  }

  public static func set(_ binding: RemoteBinding<RemoteString>, to value: String)
    -> RemoteAction
  {
    RemoteAction(kind: .setString(binding.wrappedValue.node, value))
  }
}

/// One ``RemoteState`` property's identity and initial value. Copies of a view share it; the writer
/// gives each insertion that holds it a slot of its own.
final class RemoteStateStorage: Sendable {
  /// The value each slot starts with, in the kind of wire constant it needs.
  enum Initial: Sendable {
    case integer(Int)
    case float(Float)
    case string(String)
    /// An initial value the player computes; refused when encoding, as a slot starts from a
    /// constant.
    case notConstant

    init(_ value: RemoteInt) {
      self = if case .constant(let integer) = value.node { .integer(integer) } else { .notConstant }
    }
  }

  let initial: Initial

  init(_ initial: Initial) { self.initial = initial }
}

/// The slot a read resolved to: its wire id, or `nil` when no insertion of the view is being
/// written (a read outside `body`, or while a stack looks ahead for flexible children).
typealias RemoteStateSlot = Int32?

/// The slots of the views being written, innermost insertion last for each storage.
///
/// Confined to the thread that encodes one document: bound for the duration of
/// ``RemoteWriter/writeRoot(_:)`` and read only by the views that writer evaluates.
final class RemoteStateInstallations: @unchecked Sendable {
  @TaskLocal static var current: RemoteStateInstallations?

  private var slots: [ObjectIdentifier: [Int32]] = [:]

  func slot(for storage: RemoteStateStorage) -> Int32? {
    slots[ObjectIdentifier(storage)]?.last
  }

  func push(_ slot: Int32, for storage: RemoteStateStorage) {
    slots[ObjectIdentifier(storage), default: []].append(slot)
  }

  func pop(_ storage: RemoteStateStorage) {
    slots[ObjectIdentifier(storage)]?.removeLast()
  }

  /// The slots a shared insertion allocated on its first write, by scope, and how many of them
  /// the write in progress has reused.
  private var sharedInsertions: [ObjectIdentifier: (slots: [Int32], reused: Int?)] = [:]
  /// The shared insertions being written, innermost last.
  private var activeSharedInsertions: [ObjectIdentifier] = []

  /// Starts a fresh shared insertion for one insertion of the view that owns `scope`.
  func resetSharedInsertion(_ scope: RemoteSharedInsertionScope) {
    sharedInsertions[ObjectIdentifier(scope)] = nil
  }

  /// Writes one copy of a shared insertion: the first copy allocates, later copies reuse the
  /// first copy's slots in the same traversal order.
  func writeSharedCopy(
    _ scope: RemoteSharedInsertionScope, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    let key = ObjectIdentifier(scope)
    if sharedInsertions[key] == nil {
      sharedInsertions[key] = ([], nil)
    } else {
      sharedInsertions[key]?.reused = 0
    }
    activeSharedInsertions.append(key)
    defer { activeSharedInsertions.removeLast() }
    try body()
  }

  /// The next slot a replayed copy reuses, or `nil` when the copy allocates its own.
  func nextReplayedSlot() -> Int32? {
    guard let key = activeSharedInsertions.last, let shared = sharedInsertions[key],
      let reused = shared.reused, shared.slots.indices.contains(reused)
    else { return nil }
    sharedInsertions[key]?.reused = reused + 1
    return shared.slots[reused]
  }

  /// Notes a slot the first copy of the innermost shared insertion allocated.
  func record(_ slot: Int32) {
    guard let key = activeSharedInsertions.last, sharedInsertions[key]?.reused == nil else {
      return
    }
    sharedInsertions[key]?.slots.append(slot)
  }
}

/// The identity of content a built-in view writes more than once while it is one insertion to
/// SwiftUI, such as a toggle's label in each of its on and off rows.
package final class RemoteSharedInsertionScope: Sendable {
  package init() {}
}

/// Marks where one insertion of a view that writes shared content begins.
package struct RemoteSharedInsertionRoot<Content: RemoteView>: RemoteView, RemotePrimitive {
  package typealias Body = Never

  let scope: RemoteSharedInsertionScope
  let content: Content

  package init(_ scope: RemoteSharedInsertionScope, content: Content) {
    self.scope = scope
    self.content = content
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    writer.stateInstallations.resetSharedInsertion(scope)
    try writer.write(content)
  }
}

/// One copy of content shared within a ``RemoteSharedInsertionRoot``: its state is the same slots
/// in every copy.
package struct RemoteSharedInsertionCopy<Content: RemoteView>: RemoteView, RemotePrimitive {
  package typealias Body = Never

  let scope: RemoteSharedInsertionScope
  let content: Content

  package init(_ scope: RemoteSharedInsertionScope, content: Content) {
    self.scope = scope
    self.content = content
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.stateInstallations.writeSharedCopy(scope) { () throws(RemoteEncodingError) in
      try writer.write(content)
    }
  }
}

extension RemoteWriter {
  /// Gives each ``RemoteState`` that `view` holds a slot for this insertion, as SwiftUI installs a
  /// view's state where it is inserted: a new data id holding the initial value.
  func installStates(of view: some RemoteView) throws(RemoteEncodingError)
    -> [RemoteStateStorage]
  {
    let owner: Any = (view as? any RemoteStateForwarding)?.forwardedStateOwner ?? view
    let storages = Mirror(reflecting: owner).children.compactMap {
      ($0.value as? any RemoteStateInstallable)?.installableStorage
    }
    for storage in storages {
      if let replayed = stateInstallations.nextReplayedSlot() {
        stateInstallations.push(replayed, for: storage)
        continue
      }
      let slotID = newDataID()
      switch storage.initial {
      case .integer(let integer):
        declare(.integerConstant(IntegerConstant(id: slotID, value: try Self.int32(integer))))
      case .float(let float):
        declare(.floatConstant(FloatConstant(id: slotID, value: try Self.finite(float))))
      case .string(let text):
        declare(.textData(TextData(textId: slotID, text: text)))
      case .notConstant:
        throw RemoteEncodingError.nonConstantStateInitial
      }
      stateInstallations.record(slotID)
      stateInstallations.push(slotID, for: storage)
    }
    return storages
  }

  /// Runs `body` with this writer's slots visible to the ``RemoteState`` reads it evaluates.
  func withStateInstallations(_ body: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    let result = RemoteStateInstallations.$current.withValue(stateInstallations) {
      () -> Result<Void, RemoteEncodingError> in
      do throws(RemoteEncodingError) {
        return .success(try body())
      } catch {
        return .failure(error)
      }
    }
    try result.get()
  }
}

/// A stored property the writer installs before evaluating its view's `body`.
protocol RemoteStateInstallable {
  var installableStorage: RemoteStateStorage { get }
}

extension RemoteState: RemoteStateInstallable {
  var installableStorage: RemoteStateStorage { storage }
}

/// A view whose `body` also reads state owned by another value it holds: a modifier's.
protocol RemoteStateForwarding {
  var forwardedStateOwner: any Sendable { get }
}

extension RemoteInt.Node {
  init(_ slot: RemoteStateSlot) { self = slot.map { .declared($0) } ?? .stateOutsideView }
}

extension RemoteFloat.Node {
  init(_ slot: RemoteStateSlot) { self = slot.map { .declared($0) } ?? .stateOutsideView }
}

extension RemoteString.Node {
  init(_ slot: RemoteStateSlot) { self = slot.map { .declared($0) } ?? .stateOutsideView }
}
