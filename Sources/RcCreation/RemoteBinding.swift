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

  init(_ ownerValue: Value, owner: RemoteBindingOwner<Value.RemoteBindingHostValue>) {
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
  /// A view's installed ``RemoteState``.
  case state(RemoteStateSlot)
  /// A ``RemoteState`` SwiftUI would not install: the binding reads its initial value, and its
  /// writes are dropped, as SwiftUI drops them.
  case uninstalled
}

extension RemoteBinding where Value == RemoteBool {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Bool>) {
    self.init(RemoteBool(variable), owner: .variable(variable))
  }

  /// Flips the owner: what a switch does when tapped.
  public func toggle() -> RemoteAction {
    switch owner {
    case .variable(let variable): .toggle(variable)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.int.node, (!ownerValue).int))
    case .uninstalled: .droppedStateWrite
    }
  }

  /// Writes the Swift constant `value` to the owner.
  public func set(to value: Bool) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.int.node, RemoteBool(value).int))
    case .uninstalled: .droppedStateWrite
    }
  }
}

extension RemoteBinding where Value.RemoteBindingHostValue == Bool {
  /// This binding as a ``RemoteBool`` one, which every binding of a `Bool` owner is: only
  /// ``RemoteBool``'s inits make one, so the cast for a never-installed state always succeeds.
  package var boolBinding: RemoteBinding<RemoteBool> {
    switch owner {
    case .variable(let variable): RemoteBinding<RemoteBool>(variable)
    case .state(let slot): RemoteBinding<RemoteBool>(RemoteBool(state: slot), owner: owner)
    case .uninstalled:
      RemoteBinding<RemoteBool>(ownerValue as? RemoteBool ?? false, owner: owner)
    }
  }
}

extension RemoteBinding where Value == RemoteInt {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Int>) {
    self.init(RemoteInt(variable), owner: .variable(variable))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteInt) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setIntTo(ownerValue.node, value))
    case .uninstalled: .droppedStateWrite
    }
  }
}

extension RemoteBinding where Value == RemoteFloat {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<Double>) {
    self.init(RemoteFloat(variable), owner: .variable(variable))
  }

  /// Writes `value`, evaluated when the action runs, to the owner.
  public func set(to value: RemoteFloat) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setFloatState(ownerValue.node, value))
    case .uninstalled: .droppedStateWrite
    }
  }
}

extension RemoteBinding where Value == RemoteString {
  /// A binding to a host's named variable.
  public init(_ variable: RemoteVariable<String>) {
    self.init(RemoteString(variable), owner: .variable(variable))
  }

  /// Writes the Swift string `value` to the owner. For a text computed at play time, use
  /// ``set(toText:)``.
  public func set(to value: String) -> RemoteAction {
    switch owner {
    case .variable(let variable): .set(variable, to: value)
    case .state: RemoteAction(kind: .setStringState(ownerValue.node, value))
    case .uninstalled: .droppedStateWrite
    }
  }

  /// Writes `text`, as computed at the last frame, to the owner.
  ///
  /// - Parameter text: The text to write, built from remote values.
  @_disfavoredOverload  // an unapplied `set` with a literal must pick `set(to: String)`
  public func set(toText text: RemoteString) -> RemoteAction {
    switch owner {
    case .uninstalled: .droppedStateWrite
    case .variable, .state: RemoteAction(kind: .setStringTo(ownerValue.node, text))
    }
  }
}

// A value read from an installed ``RemoteState``'s storage.
extension RemoteBool {
  init(state slot: RemoteStateSlot) { self.init(int: RemoteInt(state: slot)) }
}

extension RemoteInt {
  init(state slot: RemoteStateSlot) { self.init(node: .state(slot)) }
}

extension RemoteFloat {
  init(state slot: RemoteStateSlot) { self.init(node: .state(slot)) }
}

extension RemoteString {
  init(state slot: RemoteStateSlot) { self.init(node: .state(slot)) }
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
