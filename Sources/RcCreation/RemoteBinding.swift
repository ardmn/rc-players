/// A value a view does not own, as SwiftUI's `Binding`: a child declares
/// `@RemoteBinding var isOn: RemoteBool`, reads `isOn` and writes it with `.toggle($isOn)`. Its
/// owner passes `RemoteBinding(wifi)` for a host variable `wifi`.
@propertyWrapper
public struct RemoteBinding<Value: RemoteBindingValue>: Sendable {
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
  /// Flips `binding`: what a switch does when tapped. Disfavoured, so `RemoteAction.toggle` still
  /// names the variable's toggle.
  @_disfavoredOverload
  public static func toggle(_ binding: RemoteBinding<RemoteBool>) -> RemoteAction {
    let current = binding.wrappedValue
    return RemoteAction(kind: .setIntTo(current.int.node, (!current).int))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner. Disfavoured, so
  /// `RemoteAction.set` as a function value still names a main setter.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteBool>, to value: RemoteBool)
    -> RemoteAction
  {
    RemoteAction(kind: .setIntTo(binding.wrappedValue.int.node, value.int))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner. Disfavoured, so
  /// `RemoteAction.set` as a function value typed by its value still names the variable's setter.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteInt>, to value: RemoteInt)
    -> RemoteAction
  {
    RemoteAction(kind: .setIntTo(binding.wrappedValue.node, value))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner. Disfavoured, so
  /// `RemoteAction.set` as a function value typed by its value still names the variable's setter.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteFloat>, to value: RemoteFloat)
    -> RemoteAction
  {
    RemoteAction(kind: .setFloatTo(binding.wrappedValue.node, value))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner. Disfavoured, so
  /// `RemoteAction.set` as a function value typed by its value still names the variable's setter.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteString>, toText value: RemoteSetterText)
    -> RemoteAction
  {
    .set(binding, toRemoteString: value.text)
  }

  /// Writes the Swift string `value` to `binding`'s owner. Disfavoured, so
  /// `RemoteAction.set` as a function value typed by its value still names the variable's setter.
  @_disfavoredOverload
  public static func set(_ binding: RemoteBinding<RemoteString>, to value: String)
    -> RemoteAction
  {
    .set(binding, toRemoteString: RemoteString(value))
  }

  /// Writes `value`, evaluated when the action runs, to `binding`'s owner. Its own label, so a
  /// `String` expression in `to:` still writes a constant; disfavoured, so `RemoteAction.set` as a
  /// function value still names a main setter.
  @_disfavoredOverload
  public static func set(
    _ binding: RemoteBinding<RemoteString>, toRemoteString value: RemoteString
  )
    -> RemoteAction
  {
    RemoteAction(kind: .setStringTo(binding.wrappedValue.node, value))
  }
}

/// The play-time value types a ``RemoteBinding`` can read and write: ``RemoteBool``,
/// ``RemoteInt``, ``RemoteFloat`` and ``RemoteString``. Another type may conform by giving its
/// own `remoteText`.
public protocol RemoteBindingValue: Sendable {
  /// The value as text, as ``RemoteSetterText`` shows it.
  var remoteText: RemoteString { get }
}

extension RemoteBool: RemoteBindingValue {
  /// `true` or `false`.
  public var remoteText: RemoteString {
    select(ifTrue: RemoteString(String(true)), ifFalse: RemoteString(String(false)))
  }
}

extension RemoteInt: RemoteBindingValue {
  public var remoteText: RemoteString { "\(self)" }
}

extension RemoteFloat: RemoteBindingValue {
  public var remoteText: RemoteString { "\(self)" }
}

extension RemoteString: RemoteBindingValue {
  public var remoteText: RemoteString { self }
}
