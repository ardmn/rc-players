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
  /// Where the owner keeps the value, which the binding's actions write.
  let owner: RemoteBindingOwner<Value.RemoteBindingHostValue>

  private init(_ ownerValue: Value, owner: RemoteBindingOwner<Value.RemoteBindingHostValue>) {
    (self.ownerValue, self.owner) = (ownerValue, owner)
  }

  /// The binding a view received as `$isOn`, as SwiftUI's `Binding.init(projectedValue:)`.
  /// Disfavoured so an unapplied `RemoteBinding<Value>.init` still names the variable init.
  @_disfavoredOverload
  public init(projectedValue: RemoteBinding<Value>) { self = projectedValue }
}

/// Where a binding's owner keeps its value.
enum RemoteBindingOwner<Host: RemoteVariableValue>: Sendable {
  /// A host's named variable.
  case variable(RemoteVariable<Host>)
  /// A view's ``RemoteState``.
  case state(RemoteStateHandle<Host>)
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) {
    self.init(RemoteBool(variable), owner: .variable(variable))
  }

  /// A binding to a view's state.
  init(state: RemoteStateHandle<Bool>) {
    let read = state.read { isOn in RemoteInt.Node.constant(isOn ? 1 : 0) }
    self.init(RemoteBool(int: RemoteInt(node: .state(read))), owner: .state(state))
  }

  /// Flips the owner: what a switch does when tapped.
  public func toggle() -> RemoteAction {
    switch owner {
    case .variable(let variable): .toggle(variable)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.int.node, (!ownerValue).int))
    }
  }

  /// Writes the Swift constant `value` to the owner.
  public func set(to value: Bool) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.int.node, RemoteBool(value).int))
    }
  }
}

extension RemoteBinding where Value.RemoteBindingHostValue == Bool {
  /// This binding as a ``RemoteBool`` one, which every binding of a `Bool` owner is.
  package var boolBinding: RemoteBinding<RemoteBool> {
    switch owner {
    case .variable(let variable): RemoteBinding<RemoteBool>(variable)
    case .state(let state): RemoteBinding<RemoteBool>(state: state)
    }
  }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) {
    self.init(RemoteInt(variable), owner: .variable(variable))
  }

  /// A binding to a view's state.
  init(state: RemoteStateHandle<Int>) {
    let read = state.read { count in RemoteInt.Node.constant(count) }
    self.init(RemoteInt(node: .state(read)), owner: .state(state))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteInt) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.node, value))
    }
  }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) {
    self.init(RemoteFloat(variable), owner: .variable(variable))
  }

  /// A binding to a view's state.
  init(state: RemoteStateHandle<Double>) {
    let read = state.read { level in RemoteFloat.Node.constant(Float(level)) }
    self.init(RemoteFloat(node: .state(read)), owner: .state(state))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteFloat) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setFloatState(ownerValue.node, value))
    }
  }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) {
    self.init(RemoteString(variable), owner: .variable(variable))
  }

  /// A binding to a view's state.
  init(state: RemoteStateHandle<String>) {
    let read = state.read { text in RemoteString.Node.constant(text) }
    self.init(RemoteString(node: .state(read)), owner: .state(state))
  }

  /// Writes the Swift string `value` to the owner.
  public func set(to value: String) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setStringState(ownerValue.node, value))
    }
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
