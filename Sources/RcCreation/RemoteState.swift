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
  /// The constant the storage starts from, or `nil` for a value the player computes.
  private let initial: RemoteStateInitial?
  /// Where the value is kept: this insertion's storage, once the writer installs the property.
  private var handle: RemoteStateHandle<Value.RemoteBindingHostValue>
  /// The binding that reads and writes the state `handle` names.
  private let binding:
    @Sendable (RemoteStateHandle<Value.RemoteBindingHostValue>) -> RemoteBinding<Value>

  private init(
    _ initial: RemoteStateInitial?, initialValue: Value.RemoteBindingHostValue?, fileID: String,
    line: Int,
    binding:
      @escaping @Sendable (RemoteStateHandle<Value.RemoteBindingHostValue>) ->
      RemoteBinding<Value>
  ) {
    self.initial = initial
    handle = RemoteStateHandle(declaredAt: "\(fileID):\(line)", slot: nil, initial: initialValue)
    self.binding = binding
  }

  /// The value at this view's insertion, as the player reads it.
  public var wrappedValue: Value { projectedValue.wrappedValue }

  /// A binding to this view's storage, to pass to a control or a child view.
  public var projectedValue: RemoteBinding<Value> { binding(handle) }
}

extension RemoteState where Value == RemoteBool {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: RemoteBool, fileID: String = #fileID, line: Int = #line) {
    let initial = RemoteStateInitial(wrappedValue.int.node.resolvingUninstalledState)
    let isOn: Bool? = if case .integer(let integer) = initial { integer != 0 } else { nil }
    self.init(
      initial, initialValue: isOn, fileID: fileID, line: line, binding: RemoteBinding.init(state:))
  }
}

extension RemoteState where Value == RemoteInt {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: RemoteInt, fileID: String = #fileID, line: Int = #line) {
    let initial = RemoteStateInitial(wrappedValue.node.resolvingUninstalledState)
    let count: Int? = if case .integer(let integer) = initial { integer } else { nil }
    self.init(
      initial, initialValue: count, fileID: fileID, line: line, binding: RemoteBinding.init(state:))
  }
}

extension RemoteState where Value == RemoteFloat {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: RemoteFloat, fileID: String = #fileID, line: Int = #line) {
    let level = RemoteFloat(node: wrappedValue.node.resolvingUninstalledState).constant
    self.init(
      level.map(RemoteStateInitial.float), initialValue: level.map(Double.init), fileID: fileID,
      line: line, binding: RemoteBinding.init(state:))
  }
}

extension RemoteState where Value == RemoteString {
  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: RemoteString, fileID: String = #fileID, line: Int = #line) {
    let text: String? =
      if case .constant(let text) = wrappedValue.node.resolvingUninstalledState { text } else {
        nil
      }
    self.init(
      text.map(RemoteStateInitial.string), initialValue: text, fileID: fileID, line: line,
      binding: RemoteBinding.init(state:))
  }
}

// A read of never-installed state stands for its constant, so another state can start from it.
extension RemoteInt.Node {
  /// This value, or the constant it reads where it is never-installed state.
  var resolvingUninstalledState: Self {
    if case .state(let read) = self, read.slot == nil, let initial = read.initial {
      initial
    } else {
      self
    }
  }
}

extension RemoteFloat.Node {
  /// This value, or the constant it reads where it is never-installed state.
  var resolvingUninstalledState: Self {
    if case .state(let read) = self, read.slot == nil, let initial = read.initial {
      initial
    } else {
      self
    }
  }
}

extension RemoteString.Node {
  /// This value, or the constant it reads where it is never-installed state.
  var resolvingUninstalledState: Self {
    if case .state(let read) = self, read.slot == nil, let initial = read.initial {
      initial
    } else {
      self
    }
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
    guard let initial = state.pointee.initial else {
      throw RemoteEncodingError.computedInitialState(declaredAt: state.pointee.handle.declaredAt)
    }
    let wireID = try writer.declareStateSlot { (id) throws(RemoteEncodingError) in
      try initial.declaration(id: id)
    }
    state.pointee.handle.slot = RemoteStateSlot(wireID: wireID, owner: writer.stateOwner)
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

  /// The id `read` reads: its storage in this document, or its initial value where it was never
  /// installed. Storage declared by another document is refused: its id means nothing here.
  func stateID<Initial>(
    _ read: RemoteStateRead<Initial>,
    initialID: (Initial) throws(RemoteEncodingError) -> Int32
  ) throws(RemoteEncodingError) -> Int32 {
    guard let slot = read.slot else {
      guard let initial = read.initial else {
        throw RemoteEncodingError.computedInitialState(declaredAt: read.declaredAt)
      }
      return try initialID(initial)
    }
    guard slot.owner === stateOwner else {
      throw RemoteEncodingError.stateFromAnotherDocument(declaredAt: read.declaredAt)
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

  /// A ``RemoteState`` starting from a value the player computes: its storage starts from a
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

/// A ``RemoteState`` as a binding writes it: its declaration, its storage once installed, and its
/// initial value unless the player computes it.
struct RemoteStateHandle<Host: RemoteVariableValue>: Sendable {
  /// `file:line`, for errors about the declaration.
  let declaredAt: String
  var slot: RemoteStateSlot?
  let initial: Host?

  /// A read of this state, with its initial value as `initialNode` makes it.
  func read<Initial>(initialNode: (Host) -> Initial) -> RemoteStateRead<Initial> {
    RemoteStateRead(declaredAt: declaredAt, slot: slot, initial: initial.map(initialNode))
  }
}

/// A read of a ``RemoteState`` in a value's expression: where it is declared, its storage once
/// installed, and the value it reads where it never was, unless the player computes it.
struct RemoteStateRead<Initial: Hashable & Sendable>: Hashable, Sendable {
  /// `file:line`, for errors about the declaration.
  let declaredAt: String
  let slot: RemoteStateSlot?
  let initial: Initial?
}

/// Storage the writer declared for one insertion of a ``RemoteState``.
struct RemoteStateSlot: Hashable, Sendable {
  let wireID: Int32
  /// The writer that declared it: its id means nothing in another document.
  let owner: RemoteStateOwner
}

/// A writer's retained identity, so storage that escapes its document cannot match a later writer.
final class RemoteStateOwner: Hashable, Sendable {
  static func == (lhs: RemoteStateOwner, rhs: RemoteStateOwner) -> Bool { lhs === rhs }

  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

extension RemoteAction {
  /// Whether the action writes a ``RemoteState`` that was never installed: SwiftUI drops such a
  /// write, so the writer leaves it out of the tap.
  var writesUninstalledState: Bool {
    switch kind {
    case .setIntTo(.state(let read), _): read.slot == nil
    case .setFloatState(.state(let read), _): read.slot == nil
    case .setStringState(.state(let read), _): read.slot == nil
    default: false
    }
  }
}
