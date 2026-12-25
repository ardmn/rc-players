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
/// name, so hosts cannot look it up by name: share host values through ``RemoteVariable``.
///
/// The storage starts from the initial value as it reads when the document loads, as SwiftUI reads
/// a `State`'s initial value once: other state reads its initial value and a host variable its
/// default.
///
/// Limits of what document operations can express. Installing such state throws:
/// - An initial value that reads a time-varying value (the clock, a canvas's size, a scroll
///   position) is refused, naming the declaration's `file:line`: no operation captures it once at
///   load.
/// - Initial text over 4000 UTF-8 bytes is refused with `lengthOutOfRange`, as a literal
///   ``RemoteText`` of that length is: one text constant holds at most that many.
/// - State past AndroidX's 10000 state ids is refused, naming the declaration's `file:line`.
///
/// And where the player differs from SwiftUI:
/// - A child first shown after the state it is seeded from changed starts from that state's value
///   at load, not at the child's first appearance: storage starts at load.
/// - State under a ``RemoteSwitch`` case keeps its value when the player leaves that case and
///   comes back, where SwiftUI resets a removed branch's state.
///
/// The writer installs state where SwiftUI installs `State`: in a view's stored properties, in a
/// ``RemoteViewModifier``, in a ``RemoteButtonStyle`` and in an enum view's case payload. Elsewhere,
/// as in SwiftUI, it is never installed: it reads its initial value and writes are dropped. That
/// is state in an optional, a tuple or a plain struct field, read outside `body`, in a class view
/// (which SwiftUI refuses to mount), or in a module built with `-disable-reflection-metadata`.
#if !RemoteState
  @available(*, unavailable, message: "Enable the 'RemoteState' package trait to use @RemoteState.")
#endif
@propertyWrapper
public struct RemoteState<Value: RemoteBindingValue>: Sendable {
  /// The value the state starts from, which it reads until the writer installs it.
  private let initialValue: Value
  /// `initialValue` when the document loads, as a writer folds it, or `nil` where only the playing
  /// player knows it.
  private let initialAtLoad:
    @Sendable (Value, RemoteWriter) throws(RemoteEncodingError) -> RemoteStateInitial?
  /// `file:line`, for errors about the declaration.
  private let declaredAt: String
  /// This insertion's storage, once the writer installs the property.
  private var slot: RemoteStateSlot?
  /// The value storage `slot` holds, as the player reads it.
  private let storedValue: @Sendable (RemoteStateSlot) -> Value

  private init(
    _ initialValue: Value,
    initialAtLoad:
      @escaping @Sendable (Value, RemoteWriter) throws(RemoteEncodingError) -> RemoteStateInitial?,
    fileID: String, line: Int, storedValue: @escaping @Sendable (RemoteStateSlot) -> Value
  ) {
    (self.initialValue, self.initialAtLoad, self.storedValue) =
      (initialValue, initialAtLoad, storedValue)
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

  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var isOn = false`.
  public init(wrappedValue: Value, fileID: String = #fileID, line: Int = #line)
  where Value == RemoteBool {
    self.init(
      wrappedValue, initialAtLoad: RemoteStateInitial.atLoad(_:in:),
      fileID: fileID, line: line, storedValue: RemoteBool.init(state:))
  }

  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var count = 0`.
  public init(wrappedValue: Value, fileID: String = #fileID, line: Int = #line)
  where Value == RemoteInt {
    self.init(
      wrappedValue, initialAtLoad: RemoteStateInitial.atLoad(_:in:),
      fileID: fileID, line: line, storedValue: RemoteInt.init(state:))
  }

  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var level = 0.5`.
  ///
  /// Disfavoured so that an integer literal (`= 0`) makes a ``RemoteInt``, as Swift's own
  /// default literal type would.
  @_disfavoredOverload
  public init(wrappedValue: Value, fileID: String = #fileID, line: Int = #line)
  where Value == RemoteFloat {
    self.init(
      wrappedValue, initialAtLoad: RemoteStateInitial.atLoad(_:in:),
      fileID: fileID, line: line, storedValue: RemoteFloat.init(state:))
  }

  /// Storage that starts as `wrappedValue` in each insertion: `@RemoteState var name = "Home"`.
  public init(wrappedValue: Value, fileID: String = #fileID, line: Int = #line)
  where Value == RemoteString {
    self.init(
      wrappedValue, initialAtLoad: RemoteStateInitial.atLoad(_:in:),
      fileID: fileID, line: line, storedValue: RemoteString.init(state:))
  }
}

#if RemoteState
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
      guard let initial = try state.pointee.initialAtLoad(state.pointee.initialValue, writer) else {
        throw RemoteEncodingError.computedInitialState(declaredAt: declaredAt)
      }
      let wireID = try writer.declareStateSlot(declaredAt: declaredAt) {
        (id) throws(RemoteEncodingError) in
        try initial.declaration(id: id)
      }
      state.pointee.slot = RemoteStateSlot(
        wireID: wireID, owner: writer.stateOwner, declaredAt: declaredAt, initial: initial)
    }
  }

  extension RemoteWriter {
    /// The ids AndroidX keeps state under: it drops a write to any id from this on (androidx
    /// 4cd983e9, Limits.java:39 `MAX_STATE_DATA`, RemoteComposeState.java:295, 347).
    static let stateIDLimit: Int32 = 10_000

    /// The id of new unnamed ``RemoteState`` storage, declared as `declaration` makes it for that id;
    /// refused, naming `declaredAt`, where AndroidX would not keep it.
    func declareStateSlot(
      declaredAt: String, _ declaration: (Int32) throws(RemoteEncodingError) -> WireOperation
    ) throws(RemoteEncodingError) -> Int32 {
      guard nextDataID < Self.stateIDLimit else {
        throw RemoteEncodingError.stateBeyondIDLimit(declaredAt: declaredAt, id: nextDataID)
      }
      let slotID = newDataID()
      declare(try declaration(slotID))
      return slotID
    }

    /// Gives each ``RemoteState`` stored in `owner` new storage for this insertion, as SwiftUI
    /// installs a view's state: by field offset, so two fields holding copies of one wrapper stay
    /// two states, and a custom `Mirror` plays no part.
    func installStates<Owner>(in owner: inout Owner) throws(RemoteEncodingError) {
      let layout = stateFieldCache.layout(of: Owner.self)
      try withUnsafeMutablePointer(to: &owner) { (owner) throws(RemoteEncodingError) in
        try layout.install(in: UnsafeMutableRawPointer(owner), of: Owner.self, by: self)
      }
    }

  }

  extension RemoteEncodingError {
    /// A ``RemoteState`` whose storage would get `id`, past the ids AndroidX keeps state under.
    static func stateBeyondIDLimit(declaredAt: String, id: Int32) -> Self {
      .unsupportedContent(
        "RemoteState declared at \(declaredAt) needs storage id \(id), past the "
          + "\(RemoteWriter.stateIDLimit) ids a player keeps state under")
    }

    /// A ``RemoteState`` whose initial value reads a time-varying value, which no document
    /// operation captures once at load.
    static func computedInitialState(declaredAt: String) -> Self {
      .unsupportedContent(
        "RemoteState declared at \(declaredAt) starts from a time-varying value (the clock, a "
          + "canvas's size or a scroll position) that no document operation captures at load")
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

#else
  extension RemoteWriter {
    func installStates<Owner>(in owner: inout Owner) throws(RemoteEncodingError) {}
  }
#endif

extension RemoteWriter {
  /// Writes the `body` of a copy of `view` that holds this insertion's ``RemoteState`` storage.
  func writeBody(of view: some RemoteView) throws(RemoteEncodingError) {
    var inserted = view
    try installStates(in: &inserted)
    if let maker = inserted as? any RemoteStateInstallingBody {
      try write(maker.body(installingStatesBy: self))
    } else {
      try write(inserted.body)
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

  /// The action writing `newValue`, a constant or an expression, to the float `target` reads.
  func floatChange(of target: RemoteFloat.Node, to newValue: RemoteFloat)
    throws(RemoteEncodingError) -> WireOperation
  {
    let target = try floatID(target)
    if let constant = newValue.constant {
      return .valueFloatChangeActionOperation(
        ValueFloatChangeActionOperation(targetValueId: target, value: try Self.finite(constant)))
    }
    return .valueFloatExpressionChangeActionOperation(
      ValueFloatExpressionChangeActionOperation(
        targetValueId: target, valueExpressionId: try floatExpressionID(newValue.node)))
  }

  /// The action writing the string `newText` to the text `target` reads.
  func stringChange(of target: RemoteString.Node, to newText: String)
    throws(RemoteEncodingError) -> WireOperation
  {
    let target = try stringID(RemoteString(node: target))
    return .valueStringChangeActionOperation(
      ValueStringChangeActionOperation(
        targetValueId: target, valueId: textID(ByteExactText(newText))))
  }
}

extension RemoteEncodingError {
  /// A ``RemoteState`` read where its storage does not exist: in another document than the one
  /// that installed it.
  static func stateFromAnotherDocument(declaredAt: String) -> Self {
    .unsupportedContent("RemoteState declared at \(declaredAt) was installed by another document")
  }
}

/// Storage the writer declared for one insertion of a ``RemoteState``.
struct RemoteStateSlot: Hashable, Sendable {
  let wireID: Int32
  /// The writer that declared it: its id means nothing in another document.
  let owner: RemoteStateOwner
  /// `file:line` of the ``RemoteState`` it stores, for errors about the declaration.
  let declaredAt: String
  /// What the storage holds when the document loads.
  let initial: RemoteStateInitial
}

/// A writer's retained identity, so storage that escapes its document cannot match a later writer.
final class RemoteStateOwner: Hashable, Sendable {
  static func == (lhs: RemoteStateOwner, rhs: RemoteStateOwner) -> Bool { lhs === rhs }

  func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
