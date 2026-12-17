/// A value a view does not own, as SwiftUI's `Binding`: a child declares
/// `@RemoteBinding var isOn: RemoteBool`, reads `isOn` and writes it with `$isOn.toggle()`. Its
/// owner passes `$isOn` of its own ``RemoteState``, or `RemoteBinding(wifi)` for a host variable
/// `wifi`.
@propertyWrapper
public struct RemoteBinding<Value: RemoteBindingValue>: Sendable {
  /// The owner's value, as the player reads it.
  public var wrappedValue: Value { ownerValue }

  /// This binding, as `$isOn` in a view that received it.
  public var projectedValue: RemoteBinding<Value> { self }

  private let ownerValue: Value
  /// The host variable the owner keeps the value in, or `nil` for a ``RemoteState``.
  private let variable: RemoteVariable<Value.RemoteBindingHostValue>?
  /// The integer the owner's value reads, for a value of an integer kind: what a switch reads and
  /// flips.
  private let integerNode: RemoteInt.Node?

  private init(
    _ ownerValue: Value, variable: RemoteVariable<Value.RemoteBindingHostValue>?,
    integerNode: RemoteInt.Node?
  ) {
    (self.ownerValue, self.variable, self.integerNode) = (ownerValue, variable, integerNode)
  }

  /// The binding a view received as `$isOn`, as SwiftUI's `Binding.init(projectedValue:)`.
  public init(projectedValue: RemoteBinding<Value>) { self = projectedValue }
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) {
    let isOn = RemoteBool(variable)
    self.init(isOn, variable: variable, integerNode: isOn.int.node)
  }

  /// A binding to the ``RemoteState`` `value` reads.
  init(state value: RemoteBool) { self.init(value, variable: nil, integerNode: value.int.node) }

  /// Flips the owner: what a switch does when tapped.
  public func toggle() -> RemoteAction {
    variable.map(RemoteAction.toggle)
      ?? RemoteAction(kind: .setIntTo(ownerValue.int.node, (!ownerValue).int))
  }

  /// Writes the Swift constant `value` to the owner.
  public func set(to value: Bool) -> RemoteAction {
    variable.map { .set($0, to: value) }
      ?? RemoteAction(kind: .setIntTo(ownerValue.int.node, RemoteBool(value).int))
  }
}

extension RemoteBinding where Value.RemoteBindingHostValue == Bool {
  /// This binding as a ``RemoteBool`` one, which every binding of a `Bool` owner is.
  package var boolBinding: RemoteBinding<RemoteBool> {
    if let variable { return RemoteBinding<RemoteBool>(variable) }
    guard let integerNode else { preconditionFailure("a Bool owner's value is an integer") }
    return RemoteBinding<RemoteBool>(state: RemoteBool(int: RemoteInt(node: integerNode)))
  }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) {
    let number = RemoteInt(variable)
    self.init(number, variable: variable, integerNode: number.node)
  }

  /// A binding to the ``RemoteState`` `value` reads.
  init(state value: RemoteInt) { self.init(value, variable: nil, integerNode: value.node) }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteInt) -> RemoteAction {
    RemoteAction(kind: .setIntTo(ownerValue.node, value))
  }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) {
    self.init(RemoteFloat(variable), variable: variable, integerNode: nil)
  }

  /// A binding to the ``RemoteState`` `value` reads.
  init(state value: RemoteFloat) { self.init(value, variable: nil, integerNode: nil) }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteFloat) -> RemoteAction {
    variable.map { .set($0, to: value) }
      ?? RemoteAction(kind: .setFloatState(ownerValue.node, value))
  }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) {
    self.init(RemoteString(variable), variable: variable, integerNode: nil)
  }

  /// A binding to the ``RemoteState`` `value` reads.
  init(state value: RemoteString) { self.init(value, variable: nil, integerNode: nil) }

  /// Writes the Swift string `value` to the owner.
  public func set(to value: String) -> RemoteAction {
    variable.map { .set($0, to: value) }
      ?? RemoteAction(kind: .setStringState(ownerValue.node, value))
  }
}

/// The play-time value types a ``RemoteBinding`` can read and write: ``RemoteBool``,
/// ``RemoteInt``, ``RemoteFloat`` and ``RemoteString``.
public protocol RemoteBindingValue: Sendable {
  /// The Swift type of the host variable a binding of this type wraps. Its name is prefixed so a
  /// client protocol's common associated type name, such as `VariableValue`, does not bind to it.
  associatedtype RemoteBindingHostValue: RemoteVariableValue
}

extension RemoteBool: RemoteBindingValue {
  public typealias RemoteBindingHostValue = Bool
}

extension RemoteInt: RemoteBindingValue {
  public typealias RemoteBindingHostValue = Int
}

extension RemoteFloat: RemoteBindingValue {
  public typealias RemoteBindingHostValue = Double
}

extension RemoteString: RemoteBindingValue {
  public typealias RemoteBindingHostValue = String
}
