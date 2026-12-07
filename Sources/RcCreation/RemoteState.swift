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
public struct RemoteState<Value: RemoteSlotValue>: Sendable {
  let storage: RemoteStateStorage
  private let read: @Sendable (RemoteStateSlot) -> Value

  private init(storage: RemoteStateStorage, read: @escaping @Sendable (RemoteStateSlot) -> Value) {
    self.storage = storage
    self.read = read
  }

  /// The value at this view's insertion, as the player reads it.
  public var wrappedValue: Value { read(RemoteStateInstallations.current?.slot(for: storage)) }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> { RemoteBinding(ownerValue: wrappedValue) }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    let storage = RemoteStateStorage(.init(wrappedValue.int), declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { slot in
      RemoteBool(int: RemoteInt(node: RemoteInt.Node(slot, of: storage)))
    }
  }

  public init(initialValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    self.init(wrappedValue: initialValue, fileID: fileID, line: line)
  }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    let storage = RemoteStateStorage(.init(wrappedValue), declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { slot in RemoteInt(node: RemoteInt.Node(slot, of: storage)) }
  }

  public init(initialValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    self.init(wrappedValue: initialValue, fileID: fileID, line: line)
  }
}

extension RemoteState where Value == RemoteFloat {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: RemoteFloat, fileID: String = #fileID, line: Int = #line) {
    let initial: RemoteStateStorage.Initial =
      wrappedValue.constant.map { .float($0) } ?? .notConstant
    let storage = RemoteStateStorage(initial, declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { slot in RemoteFloat(node: RemoteFloat.Node(slot, of: storage)) }
  }

  @_disfavoredOverload
  public init(initialValue: RemoteFloat, fileID: String = #fileID, line: Int = #line) {
    self.init(wrappedValue: initialValue, fileID: fileID, line: line)
  }
}

extension RemoteState where Value == RemoteString {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: RemoteString, fileID: String = #fileID, line: Int = #line) {
    let initial: RemoteStateStorage.Initial =
      if case .constant(let text) = wrappedValue.node { .string(text) } else { .notConstant }
    let storage = RemoteStateStorage(initial, declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { slot in
      RemoteString(node: RemoteString.Node(slot, of: storage))
    }
  }

  public init(initialValue: RemoteString, fileID: String = #fileID, line: Int = #line) {
    self.init(wrappedValue: initialValue, fileID: fileID, line: line)
  }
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
public struct RemoteBinding<Value: RemoteSlotValue>: Hashable, Sendable {
  /// The owner's value, as the player reads it.
  public var wrappedValue: Value { ownerValue }

  /// This binding, as `$isOn` in a view that received it.
  public var projectedValue: RemoteBinding<Value> { self }

  private let ownerValue: Value

  init(ownerValue: Value) { self.ownerValue = ownerValue }

  /// The binding a view received as `$isOn`, as SwiftUI's `Binding.init(projectedValue:)`.
  public init(projectedValue: RemoteBinding<Value>) { self = projectedValue }
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) { self.init(ownerValue: RemoteBool(variable)) }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) { self.init(ownerValue: RemoteInt(variable)) }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) { self.init(ownerValue: RemoteFloat(variable)) }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) { self.init(ownerValue: RemoteString(variable)) }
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

  public static func set(_ binding: RemoteBinding<RemoteString>, to value: RemoteString)
    -> RemoteAction
  {
    RemoteAction(kind: .setString(binding.wrappedValue.node, value))
  }
}

/// A value a ``RemoteState`` slot holds and a ``RemoteBinding`` writes: ``RemoteBool``,
/// ``RemoteInt``, ``RemoteFloat`` or ``RemoteString``.
public protocol RemoteSlotValue: Hashable, Sendable {}

extension RemoteBool: RemoteSlotValue {}
extension RemoteInt: RemoteSlotValue {}
extension RemoteFloat: RemoteSlotValue {}
extension RemoteString: RemoteSlotValue {}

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
  /// Where the property is declared, `file:line`, for errors about it.
  let declaredAt: String

  init(_ initial: Initial, declaredAt: String) {
    self.initial = initial
    self.declaredAt = declaredAt
  }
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
    let key = ObjectIdentifier(storage)
    slots[key]?.removeLast()
    if slots[key]?.isEmpty == true { slots[key] = nil }
  }
}

extension RemoteWriter {
  /// Gives each ``RemoteState`` that `view` holds a slot for this insertion, as SwiftUI installs a
  /// view's state where it is inserted: a new data id holding the initial value.
  func installStates(of view: some RemoteView) throws(RemoteEncodingError)
    -> [RemoteStateStorage]
  {
    // Keyed by the view's own type: a forwarding view's type names its owner's type too.
    let viewType = ObjectIdentifier(type(of: view))
    if statelessViewTypes.contains(viewType) { return [] }
    let owner: Any = (view as? any RemoteStateForwarding)?.forwardedStateOwner ?? view
    let mirror = Mirror(reflecting: owner)
    // Only a stored `RemoteState` is installed: `as?` alone also opens an optional, and then
    // whether a type holds state would depend on its value.
    let properties = mirror.children.compactMap { child in
      type(of: child.value) is any RemoteStateInstallable.Type
        ? (child.value as? any RemoteStateInstallable).map { (child.label, $0.installableStorage) }
        : nil
    }
    // An enum's cases hold different properties, so one stateless value says nothing of its type.
    if properties.isEmpty, mirror.displayStyle != .enum { statelessViewTypes.insert(viewType) }
    // Every initial value is checked before any slot is pushed, so a refusal leaves no slot pushed.
    let slotIDs = try properties.map { (label, storage) throws(RemoteEncodingError) in
      let slotID = newDataID()
      switch storage.initial {
      case .integer(let integer):
        declare(.integerConstant(IntegerConstant(id: slotID, value: try Self.int32(integer))))
      case .float(let float):
        declare(.floatConstant(FloatConstant(id: slotID, value: try Self.finite(float))))
      case .string(let text):
        declare(.textData(TextData(textId: slotID, text: text)))
      case .notConstant:
        // The wrapper's stored property is `_name`; the error names the declared `name`.
        let name = label.map { String($0.drop { $0 == "_" }) } ?? "?"
        throw RemoteEncodingError.nonConstantInitialState(property: "\(type(of: owner)).\(name)")
      }
      return slotID
    }
    for ((_, storage), slotID) in zip(properties, slotIDs) {
      stateInstallations.push(slotID, for: storage)
    }
    return properties.map(\.1)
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
  init(_ slot: RemoteStateSlot, of storage: RemoteStateStorage) {
    self = slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}

extension RemoteFloat.Node {
  init(_ slot: RemoteStateSlot, of storage: RemoteStateStorage) {
    self = slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}

extension RemoteString.Node {
  init(_ slot: RemoteStateSlot, of storage: RemoteStateStorage) {
    self = slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}
