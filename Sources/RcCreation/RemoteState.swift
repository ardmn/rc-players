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
/// Each insertion of a struct view gets its own storage per stored `RemoteState` property, as in
/// SwiftUI. One difference: a view the player hides and shows again under ``RemoteIf`` or
/// ``RemoteSwitch`` keeps its value, where SwiftUI resets a removed branch's state. Read the value
/// in a remote condition or expression; pass `$isOn` to ``RemoteAction``s, a toggle or a child's
/// ``RemoteBinding``. The storage has no name, so hosts cannot see it: share host values through
/// ``RemoteVariable``.
///
/// The writer finds state as SwiftUI does, in a struct's stored properties. State it does not
/// find is refused with ``RemoteEncodingError/stateOutsideView(declaredAt:)`` when read. As in
/// SwiftUI, that is state in a class, or inside an optional, tuple, enum or plain struct field.
/// For now, though SwiftUI installs them, it is also state in an enum view's payload, a
/// ``RemoteViewModifier``, a ``RemoteButtonStyle`` or a module built with
/// `-disable-reflection-metadata`.
@propertyWrapper
public struct RemoteState<Value: RemoteBindingValue>: Sendable {
  private let initial: RemoteStateInitial
  /// Where `wrappedValue` reads: this insertion's slot, once the writer installs one.
  private let read: RemoteStateRead
  /// The `Value` that reads a given slot.
  private let makeValue: @Sendable (RemoteStateRead) -> Value

  private init(
    _ initial: RemoteStateInitial, read: RemoteStateRead,
    makeValue: @escaping @Sendable (RemoteStateRead) -> Value
  ) {
    (self.initial, self.read, self.makeValue) = (initial, read, makeValue)
  }

  private init(
    _ initial: RemoteStateInitial, fileID: String, line: Int,
    makeValue: @escaping @Sendable (RemoteStateRead) -> Value
  ) {
    self.init(
      initial, read: RemoteStateRead(declaredAt: "\(fileID):\(line)", slot: nil),
      makeValue: makeValue)
  }

  /// The value at this view's insertion, as the player reads it.
  public var wrappedValue: Value { makeValue(read) }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> { RemoteBinding(ownerValue: wrappedValue) }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    self.init(RemoteStateInitial(wrappedValue.int), fileID: fileID, line: line) { read in
      RemoteBool(int: RemoteInt(node: .state(read)))
    }
  }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    self.init(RemoteStateInitial(wrappedValue), fileID: fileID, line: line) { read in
      RemoteInt(node: .state(read))
    }
  }
}

extension RemoteState where Value == RemoteFloat {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: RemoteFloat, fileID: String = #fileID, line: Int = #line) {
    let initial = wrappedValue.constant.map(RemoteStateInitial.float) ?? .notConstant
    self.init(initial, fileID: fileID, line: line) { read in RemoteFloat(node: .state(read)) }
  }
}

extension RemoteState where Value == RemoteString {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: RemoteString, fileID: String = #fileID, line: Int = #line) {
    let initial: RemoteStateInitial =
      if case .constant(let text) = wrappedValue.node { .string(text) } else { .notConstant }
    self.init(initial, fileID: fileID, line: line) { read in RemoteString(node: .state(read)) }
  }
}

/// A stored property the writer gives a slot in each insertion of its view, found by its type as
/// SwiftUI's `DynamicPropertyCache` finds a `DynamicProperty`.
protocol RemoteStateProperty {
  /// Gives the property at `field` a new slot declared by `writer`.
  static func install(at field: UnsafeMutableRawPointer, by writer: RemoteWriter)
    throws(RemoteEncodingError)
}

extension RemoteState: RemoteStateProperty {
  static func install(at field: UnsafeMutableRawPointer, by writer: RemoteWriter)
    throws(RemoteEncodingError)
  {
    let state = field.assumingMemoryBound(to: Self.self)
    let declaredAt = state.pointee.read.declaredAt
    let initial = state.pointee.initial
    let wireID = try writer.declareStateSlot { (id) throws(RemoteEncodingError) in
      try initial.declaration(id: id, declaredAt: declaredAt)
    }
    let slot = RemoteStateRead.Slot(wireID: wireID, owner: writer.stateOwner)
    state.pointee = Self(
      state.pointee.initial, read: RemoteStateRead(declaredAt: declaredAt, slot: slot),
      makeValue: state.pointee.makeValue)
  }
}

/// A ``RemoteState`` field of a view type: its byte offset and its type.
struct RemoteStateField {
  let offset: Int
  let type: any RemoteStateProperty.Type
}

extension RemoteWriter {
  /// Gives each ``RemoteState`` stored in `owner` a new slot for this insertion, as SwiftUI
  /// installs a view's state: by field offset, so two fields holding copies of one wrapper stay
  /// two states, and a custom `Mirror` plays no part.
  func installStates<Owner>(in owner: inout Owner) throws(RemoteEncodingError) {
    let fields = stateFieldCache.fields(of: Owner.self)
    if fields.isEmpty { return }
    try withUnsafeMutablePointer(to: &owner) { (owner) throws(RemoteEncodingError) in
      for field in fields {
        try field.type.install(at: UnsafeMutableRawPointer(owner) + field.offset, by: self)
      }
    }
  }

  /// The id of the slot `read` reads, refused unless this writer declared it.
  func stateSlotID(_ read: RemoteStateRead) throws(RemoteEncodingError) -> Int32 {
    guard let slot = read.slot, slot.owner === stateOwner else {
      throw RemoteEncodingError.stateOutsideView(declaredAt: read.declaredAt)
    }
    return slot.wireID
  }

}

/// The ``RemoteState`` fields of each view type one writer has written, read once from metadata.
final class RemoteStateFieldCache {
  private var fieldsByViewType: [ObjectIdentifier: [RemoteStateField]] = [:]

  /// The ``RemoteState`` fields of `type`.
  func fields(of type: Any.Type) -> [RemoteStateField] {
    let key = ObjectIdentifier(type)
    if let cached = fieldsByViewType[key] { return cached }
    let fields = RemoteTypeLayout.storedFields(of: type).compactMap { field in
      (field.type as? any RemoteStateProperty.Type).map {
        RemoteStateField(offset: field.offset, type: $0)
      }
    }
    fieldsByViewType[key] = fields
    return fields
  }
}

/// The constant a ``RemoteState``'s slot starts from, as the wire declares it.
enum RemoteStateInitial: Sendable {
  case integer(Int)
  case float(Float)
  case string(String)
  /// A value the player computes, refused when a slot is declared.
  case notConstant

  init(_ value: RemoteInt) {
    self = if case .constant(let integer) = value.node { .integer(integer) } else { .notConstant }
  }

  /// The wire declaration of slot `id` holding this value, refused if it is not a constant.
  func declaration(id: Int32, declaredAt: String) throws(RemoteEncodingError) -> WireOperation {
    switch self {
    case .integer(let integer):
      .integerConstant(IntegerConstant(id: id, value: try RemoteWriter.int32(integer)))
    case .float(let float):
      .floatConstant(FloatConstant(id: id, value: try RemoteWriter.finite(float)))
    case .string(let text): .textData(TextData(textId: id, text: text))
    case .notConstant: throw RemoteEncodingError.nonConstantInitialState(declaredAt: declaredAt)
    }
  }
}

/// A read of a ``RemoteState``: where it is declared and, inside an insertion's `body`, its slot.
struct RemoteStateRead: Hashable, Sendable {
  /// `file:line`, for errors about the declaration.
  let declaredAt: String
  /// `nil` where no insertion is being written: outside `body`, or while a stack looks ahead for
  /// flexible children.
  let slot: Slot?

  /// A slot's wire id in the writer that declared it.
  struct Slot: Hashable, Sendable {
    let wireID: Int32
    let owner: RemoteStateOwner
  }
}

/// A writer's retained identity, so a slot that escapes its document cannot match a later writer.
final class RemoteStateOwner: Hashable, Sendable {
  static func == (lhs: RemoteStateOwner, rhs: RemoteStateOwner) -> Bool { lhs === rhs }

  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
