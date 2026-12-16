/// A value a view does not own, as SwiftUI's `Binding`: a child declares
/// `@RemoteBinding var isOn: RemoteBool`, reads `isOn` and writes it with `.toggle($isOn)`. Its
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
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) {
    self.init(variable, ownerValue: RemoteInt(variable))
  }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) {
    self.init(variable, ownerValue: RemoteFloat(variable))
  }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) {
    self.init(variable, ownerValue: RemoteString(variable))
  }
}

// Each binding action builds an existing action kind; all but the `Bool` setter are the owner
// variable's own action. Each is disfavoured, so a call that main resolved still resolves.
extension RemoteAction {
  /// Flips `binding`'s owner: what a switch does when tapped.
  @_disfavoredOverload
  public static func toggle(_ binding: RemoteBinding<RemoteBool>) -> RemoteAction {
    .toggle(binding.variable)
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteBool>, to value: RemoteBool)
    -> RemoteAction
  {
    RemoteAction(kind: .setIntTo(RemoteBool(binding.variable).int.node, value.int))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteInt>, to value: RemoteInt)
    -> RemoteAction
  {
    .set(binding.variable, to: value)
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteFloat>, to value: RemoteFloat)
    -> RemoteAction
  {
    .set(binding.variable, to: value)
  }

  /// Writes the Swift string `value` to `binding`'s owner.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteString>, to value: String)
    -> RemoteAction
  {
    .set(binding.variable, to: value)
  }
}

/// The play-time value types a ``RemoteBinding`` can read and write: ``RemoteBool``,
/// ``RemoteInt``, ``RemoteFloat`` and ``RemoteString``.
public protocol RemoteBindingValue: Sendable {
  /// The Swift type of the host variable a binding of this type wraps. Its name is unique so it
  /// cannot become the witness of a client protocol's own associated type.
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
