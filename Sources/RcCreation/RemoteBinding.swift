/// A value a view does not own, as SwiftUI's `Binding`: a child declares
/// `@RemoteBinding var isOn: RemoteBool`, reads `isOn` and writes it with `.toggle($isOn)`. Its
/// owner passes `RemoteBinding(wifi)` for a host variable `wifi`.
@propertyWrapper
public struct RemoteBinding<Value: RemoteSlotValue>: Hashable, Sendable {
  /// The owner's value, as the player reads it.
  public var wrappedValue: Value { ownerValue }

  /// This binding, as `$isOn` in a view that received it.
  public var projectedValue: RemoteBinding<Value> { self }

  private let ownerValue: Value

  init(ownerValue: Value) { self.ownerValue = ownerValue }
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

/// A value a ``RemoteBinding`` reads and writes: ``RemoteBool``, ``RemoteInt``, ``RemoteFloat``
/// or ``RemoteString``.
public protocol RemoteSlotValue: Hashable, Sendable {}

extension RemoteBool: RemoteSlotValue {}
extension RemoteInt: RemoteSlotValue {}
extension RemoteFloat: RemoteSlotValue {}
extension RemoteString: RemoteSlotValue {}
