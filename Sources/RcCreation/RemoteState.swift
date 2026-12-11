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
/// Each insertion of a struct view or modifier gets its own storage per property, as in SwiftUI;
/// a class or enum holds none. Read the value in a remote condition or expression; pass `$isOn` to
/// ``RemoteAction``s, a toggle or a child's binding.
///
/// The storage has no name, so hosts cannot see it: share host values through ``RemoteVariable``.
@propertyWrapper
public struct RemoteState<Value: RemoteSlotValue>: Sendable {
  let storage: RemoteStateStorage
  private let read: @Sendable (RemoteStateStorage) -> Value

  private init(
    storage: RemoteStateStorage, read: @escaping @Sendable (RemoteStateStorage) -> Value
  ) {
    self.storage = storage
    self.read = read
  }

  /// The value at this view's insertion, as the player reads it.
  public var wrappedValue: Value { read(storage) }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> { RemoteBinding(ownerValue: wrappedValue) }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    let storage = RemoteStateStorage(.init(wrappedValue.int), declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { installed in RemoteBool(int: RemoteInt(node: .init(installed))) }
  }

  public init(initialValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    self.init(wrappedValue: initialValue, fileID: fileID, line: line)
  }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    let storage = RemoteStateStorage(.init(wrappedValue), declaredAt: "\(fileID):\(line)")
    self.init(storage: storage) { installed in RemoteInt(node: .init(installed)) }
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
    self.init(storage: storage) { installed in RemoteFloat(node: .init(installed)) }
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
    self.init(storage: storage) { installed in RemoteString(node: .init(installed)) }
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

/// One ``RemoteState`` property's initial value and, in the copy of a view being written, the slot
/// of that insertion. It is ``RemoteState``'s first stored property, which the writer replaces.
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
  /// The slot's wire id, or `nil` where no insertion of the view is being written: a read outside
  /// `body`, or while a stack looks ahead for flexible children.
  let slot: Int32?

  init(_ initial: Initial, declaredAt: String, slot: Int32? = nil) {
    self.initial = initial
    self.declaredAt = declaredAt
    self.slot = slot
  }
}

extension RemoteWriter {
  /// Gives each ``RemoteState`` stored in `owner` a new slot for this insertion, as SwiftUI installs
  /// a view's state: each field gets storage of its own, found by its offset, so two fields holding
  /// copies of one wrapper stay two states.
  func installStates<Owner>(in owner: inout Owner) throws(RemoteEncodingError) {
    let fields = try stateFields(of: Owner.self)
    if fields.isEmpty { return }
    let storages = withUnsafeBytes(of: &owner) { bytes in
      fields.map { bytes.load(fromByteOffset: $0.offset, as: RemoteStateStorage.self) }
    }
    // Every initial value is checked before any field is written, so a refusal changes nothing.
    let installed = try zip(fields, storages).map {
      (field, storage) throws(RemoteEncodingError) in
      RemoteStateStorage(
        storage.initial, declaredAt: storage.declaredAt,
        slot: try declareSlot(storage.initial, property: "\(Owner.self).\(field.name.dropFirst())"))
    }
    withUnsafeMutableBytes(of: &owner) { bytes in
      guard let base = bytes.baseAddress else { return }
      for (field, storage) in zip(fields, installed) {
        (base + field.offset).assumingMemoryBound(to: RemoteStateStorage.self).pointee = storage
      }
    }
  }

  /// The ``RemoteState`` fields of `type`, read once per type from its metadata.
  private func stateFields(of type: Any.Type) throws(RemoteEncodingError) -> [RemoteStoredField] {
    let key = ObjectIdentifier(type)
    if let cached = stateFieldsByType[key] { return cached }
    let fields: [RemoteStoredField]
    switch RemoteStructLayout(of: type) {
    case .notAStruct: fields = []
    case .withoutFieldMetadata:
      throw RemoteEncodingError.viewWithoutFieldMetadata(type: "\(type)")
    case .fields(let stored): fields = stored.filter(\.isRemoteState)
    }
    stateFieldsByType[key] = fields
    return fields
  }

  /// A new slot holding `initial`; `property` names the declaration (`Type.name`) in an error.
  private func declareSlot(_ initial: RemoteStateStorage.Initial, property: String)
    throws(RemoteEncodingError) -> Int32
  {
    let slotID = newDataID()
    switch initial {
    case .integer(let integer):
      declare(.integerConstant(IntegerConstant(id: slotID, value: try Self.int32(integer))))
    case .float(let float):
      declare(.floatConstant(FloatConstant(id: slotID, value: try Self.finite(float))))
    case .string(let text):
      declare(.textData(TextData(textId: slotID, text: text)))
    case .notConstant:
      throw RemoteEncodingError.nonConstantInitialState(property: property)
    }
    return slotID
  }
}

/// A view whose `body` also reads state owned by another value it holds: a modifier's.
protocol RemoteStateForwarding: RemoteView {
  /// `body`, with the held owner's state installed for this insertion.
  func body(installingStatesWith writer: RemoteWriter) throws(RemoteEncodingError) -> Body
}

extension RemoteInt.Node {
  /// A read of `storage`: its slot, or a refusal naming the declaration.
  init(_ storage: RemoteStateStorage) {
    self = storage.slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}

extension RemoteFloat.Node {
  /// A read of `storage`: its slot, or a refusal naming the declaration.
  init(_ storage: RemoteStateStorage) {
    self = storage.slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}

extension RemoteString.Node {
  /// A read of `storage`: its slot, or a refusal naming the declaration.
  init(_ storage: RemoteStateStorage) {
    self = storage.slot.map { .declared($0) } ?? .stateOutsideView(declaredAt: storage.declaredAt)
  }
}
