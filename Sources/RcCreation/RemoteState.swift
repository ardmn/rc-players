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
/// Each insertion of a view gets its own storage per stored `RemoteState` property, as in SwiftUI.
/// Read the value in a remote condition or expression; pass `$isOn` to a toggle or a child's
/// ``RemoteBinding``, or write it with `$isOn.toggle()` and `$isOn.set(to:)`. The storage has no
/// name, so hosts cannot see it: share host values through ``RemoteVariable``.
///
/// The writer installs state where SwiftUI installs `State`: in a view's stored properties, in a
/// ``RemoteViewModifier``, in a ``RemoteButtonStyle`` and in an enum view's case payload. Elsewhere,
/// as in SwiftUI, it is never installed: it reads its initial value and writes are dropped. That
/// is state in an optional, a tuple or a plain struct field, read outside `body`, in a class view
/// (which SwiftUI refuses to mount), or in a module built with `-disable-reflection-metadata`.
@propertyWrapper
public struct RemoteState<Value: RemoteBindingValue>: Sendable {
  /// The value the state starts from, which it reads until the writer installs it.
  private let initialValue: Value
  /// The wire declaration's constant for `initialValue`, or `nil` for a value the player computes.
  private let initial: RemoteStateInitial?
  /// `file:line`, for errors about the declaration.
  private let declaredAt: String
  /// This insertion's storage, once the writer installs the property.
  private var slot: RemoteStateSlot?
  /// The value storage `slot` holds, as the player reads it.
  private let storedValue: @Sendable (RemoteStateSlot) -> Value

  private init(
    _ initialValue: Value, initial: RemoteStateInitial?, fileID: String, line: Int,
    storedValue: @escaping @Sendable (RemoteStateSlot) -> Value
  ) {
    (self.initialValue, self.initial, self.storedValue) = (initialValue, initial, storedValue)
    declaredAt = "\(fileID):\(line)"
  }

  /// The value at this view's insertion, as the player reads it: the initial value where SwiftUI
  /// would not install the state.
  public var wrappedValue: Value { slot.map(storedValue) ?? initialValue }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> {
    guard let slot else { return RemoteBinding(initialValue, owner: .uninstalled) }
    return RemoteBinding(storedValue(slot), owner: .state(slot))
  }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    self.init(
      wrappedValue, initial: RemoteStateInitial(wrappedValue.int.node), fileID: fileID, line: line,
      storedValue: RemoteBool.init(state:))
  }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    self.init(
      wrappedValue, initial: RemoteStateInitial(wrappedValue.node), fileID: fileID, line: line,
      storedValue: RemoteInt.init(state:))
  }
}

extension RemoteState where Value == RemoteFloat {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: RemoteFloat, fileID: String = #fileID, line: Int = #line) {
    self.init(
      wrappedValue, initial: wrappedValue.constant.map(RemoteStateInitial.float), fileID: fileID,
      line: line, storedValue: RemoteFloat.init(state:))
  }
}

extension RemoteState where Value == RemoteString {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: RemoteString, fileID: String = #fileID, line: Int = #line) {
    let text: String? = if case .constant(let text) = wrappedValue.node { text } else { nil }
    self.init(
      wrappedValue, initial: text.map(RemoteStateInitial.string), fileID: fileID, line: line,
      storedValue: RemoteString.init(state:))
  }
}

/// A property the writer gives storage in each insertion of its owner, found by its type as
/// SwiftUI's `DynamicPropertyCache` finds a `DynamicProperty`.
protocol RemoteStateProperty {
  /// Gives the property at `field` new storage declared by `writer`.
  static func install(at field: UnsafeMutableRawPointer, by writer: RemoteWriter)
    throws(RemoteEncodingError)
}

extension RemoteState: RemoteStateProperty {
  static func install(at field: UnsafeMutableRawPointer, by writer: RemoteWriter)
    throws(RemoteEncodingError)
  {
    let state = field.assumingMemoryBound(to: Self.self)
    let declaredAt = state.pointee.declaredAt
    guard let initial = state.pointee.initial else {
      throw RemoteEncodingError.computedInitialState(declaredAt: declaredAt)
    }
    let wireID = try writer.declareStateSlot { (id) throws(RemoteEncodingError) in
      try initial.declaration(id: id)
    }
    state.pointee.slot = RemoteStateSlot(
      wireID: wireID, owner: writer.stateOwner, declaredAt: declaredAt)
  }
}

extension RemoteWriter {
  /// Gives each ``RemoteState`` stored in `owner` new storage for this insertion, as SwiftUI
  /// installs a view's state: by field offset, so two fields holding copies of one wrapper stay
  /// two states, and a custom `Mirror` plays no part.
  func installStates<Owner>(in owner: inout Owner) throws(RemoteEncodingError) {
    let layout = stateFieldCache.layout(of: Owner.self)
    try withUnsafeMutablePointer(to: &owner) { (owner) throws(RemoteEncodingError) in
      try layout.install(in: UnsafeMutableRawPointer(owner), of: Owner.self, by: self)
    }
  }

  /// The id of `slot`'s storage. Storage declared by another document is refused: its id means
  /// nothing here.
  func stateID(_ slot: RemoteStateSlot) throws(RemoteEncodingError) -> Int32 {
    guard slot.owner === stateOwner else {
      throw RemoteEncodingError.stateFromAnotherDocument(declaredAt: slot.declaredAt)
    }
    return slot.wireID
  }
}

extension RemoteEncodingError {
  /// A ``RemoteState`` read where its storage does not exist: in another document than the one
  /// that installed it.
  static func stateFromAnotherDocument(declaredAt: String) -> Self {
    .unsupportedContent("RemoteState declared at \(declaredAt) was installed by another document")
  }

  /// A ``RemoteState`` installed with a value the player computes: its storage starts from a
  /// constant.
  static func computedInitialState(declaredAt: String) -> Self {
    .unsupportedContent(
      "RemoteState declared at \(declaredAt) starts from a value computed while the document plays"
    )
  }
}

/// The ``RemoteState`` fields of each type one writer has installed, read once from metadata.
final class RemoteStateFieldCache {
  private var layoutsByType: [ObjectIdentifier: RemoteStateLayout] = [:]

  /// Where `type` keeps its ``RemoteState`` properties.
  func layout(of type: Any.Type) -> RemoteStateLayout {
    let key = ObjectIdentifier(type)
    if let cached = layoutsByType[key] { return cached }
    let layout = RemoteStateLayout(of: type)
    layoutsByType[key] = layout
    return layout
  }
}

/// The constant a ``RemoteState``'s storage starts from, as the wire declares it.
enum RemoteStateInitial: Sendable {
  case integer(Int)
  case float(Float)
  case string(String)

  /// The constant `value` holds, or `nil` for a value the player computes.
  init?(_ value: RemoteInt.Node) {
    guard case .constant(let integer) = value else { return nil }
    self = .integer(integer)
  }

  /// The wire declaration of storage `id` holding this value.
  func declaration(id: Int32) throws(RemoteEncodingError) -> WireOperation {
    switch self {
    case .integer(let integer):
      .integerConstant(IntegerConstant(id: id, value: try RemoteWriter.int32(integer)))
    case .float(let float):
      .floatConstant(FloatConstant(id: id, value: try RemoteWriter.finite(float)))
    case .string(let text): .textData(TextData(textId: id, text: text))
    }
  }
}

/// Storage the writer declared for one insertion of a ``RemoteState``.
struct RemoteStateSlot: Hashable, Sendable {
  let wireID: Int32
  /// The writer that declared it: its id means nothing in another document.
  let owner: RemoteStateOwner
  /// `file:line` of the ``RemoteState`` it stores, for errors about the declaration.
  let declaredAt: String
}

/// A writer's retained identity, so storage that escapes its document cannot match a later writer.
final class RemoteStateOwner: Hashable, Sendable {
  static func == (lhs: RemoteStateOwner, rhs: RemoteStateOwner) -> Bool { lhs === rhs }

  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
