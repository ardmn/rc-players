import RcWireOperations

/// The visibility a component's modifiers give it: the integer its `ComponentVisibility`
/// operation reads.
enum RemoteComponentVisibility {
  /// The variable's live visibility.
  static func value(of variable: RemoteVariable<RemoteVisibility>) -> RemoteInt {
    RemoteInt(node: .variable(name: variable.name, declaration: .visibility(variable.defaultValue)))
  }

  /// The visibility a condition gives: `visible` while it holds, `gone` while it does not.
  static func visibility(if condition: RemoteBool) -> RemoteInt {
    let visible = ComponentVisibility.visible
    let gone = ComponentVisibility.gone
    // The condition is 1 or 0; scaled onto the two visibility values. With today's values (1 and
    // 0) that is the condition itself.
    var visibility = condition.int
    if visible - gone != 1 {
      var scaled = RemoteInt(0)
      for _ in 0..<(visible - gone) { scaled = scaled + condition.int }
      visibility = scaled
    }
    return visibility + RemoteInt(Int(gone))
  }

  /// `visibility` while `branch` holds, `gone` while it does not.
  static func shown(_ visibility: RemoteInt, while branch: RemoteBool) -> RemoteInt {
    let gone = RemoteInt(Int(ComponentVisibility.gone))
    return gone + branch.int * (visibility - gone)
  }

  /// Whether the player lays out a component with this visibility, including an invisible one.
  static func participates(_ visibility: RemoteInt) -> RemoteBool {
    visibility != RemoteInt(Int(ComponentVisibility.gone))
  }

  /// The visibility `modifier` gives its component, or `nil` when it gives none.
  static func visibility(of modifier: RemoteModifierElement) -> RemoteInt? {
    switch modifier {
    case .visibility(let visibility): RemoteInt(Int(visibility.wire))
    case .visibilityVariable(let variable): value(of: variable)
    case .visibleIf(let condition): visibility(if: condition)
    default: nil
    }
  }
}
