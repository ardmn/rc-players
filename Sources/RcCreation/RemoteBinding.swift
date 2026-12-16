/// A value a view does not own, as SwiftUI's `Binding`: a child declares
/// `@RemoteBinding var isOn: RemoteBool`, reads `isOn` and writes it with `$isOn.toggle()`. Its
/// owner passes `RemoteBinding(wifi)` for a host variable `wifi`.
@propertyWrapper
public struct RemoteBinding<Value: RemoteBindingValue>: Sendable {
  /// The owner's value, as the player reads it.
  public var wrappedValue: Value { ownerValue }

  /// This binding, as `$isOn` in a view that received it.
  public var projectedValue: RemoteBinding<Value> { self }

  /// The host variable the binding reads and writes.
  let variable: RemoteVariable<Value.RemoteBindingHostValue>
  private let ownerValue: Value

  private init(_ variable: RemoteVariable<Value.RemoteBindingHostValue>, ownerValue: Value) {
    self.variable = variable
    self.ownerValue = ownerValue
  }
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) {
    self.init(variable, ownerValue: RemoteBool(variable))
  }

  /// Flips the owner: what a switch does when tapped.
  public func toggle() -> RemoteAction { .toggle(variable) }

  /// Writes `value`, evaluated when the action runs, to the owner as its integer, since main has
  /// no `RemoteBool` setter on a variable.
  public func set(to value: RemoteBool) -> RemoteAction {
    RemoteAction(kind: .setIntTo(RemoteBool(variable).int.node, value.int))
  }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) {
    self.init(variable, ownerValue: RemoteInt(variable))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteInt) -> RemoteAction { .set(variable, to: value) }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) {
    self.init(variable, ownerValue: RemoteFloat(variable))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteFloat) -> RemoteAction { .set(variable, to: value) }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) {
    self.init(variable, ownerValue: RemoteString(variable))
  }

  /// Writes the Swift string `value` to the owner.
  public func set(to value: String) -> RemoteAction { .set(variable, to: value) }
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
