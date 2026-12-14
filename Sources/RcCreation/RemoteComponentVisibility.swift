import RcWireOperations

/// The visibility a component's modifiers give it: the integer its one `ComponentVisibility`
/// operation reads.
enum RemoteComponentVisibility {
  /// The visibility `modifier` gives its component, or `nil` when it gives none.
  static func visibility(of modifier: RemoteModifierElement) -> RemoteInt? {
    switch modifier {
    case .visibility(let visibility): RemoteInt(Int(visibility.wire))
    case .visibilityVariable(let variable): value(of: variable)
    case .visibleIf(let condition): visibility(if: condition)
    default: nil
    }
  }

  /// The variable's live visibility.
  static func value(of variable: RemoteVariable<RemoteVisibility>) -> RemoteInt {
    RemoteInt(node: .variable(name: variable.name, declaration: .visibility(variable.defaultValue)))
  }

  /// The visibility of a component given both, as nested SwiftUI `if`s and `hidden()` combine:
  /// gone while either is gone, else invisible while either is invisible.
  static func combining(_ visibility: RemoteInt?, with other: RemoteInt?) -> RemoteInt? {
    guard let visibility, let other else { return visibility ?? other }

    let gone = RemoteInt(Int(ComponentVisibility.gone))
    let bothParticipate = (visibility != gone && other != gone).int
    // Invisible is the larger shown value, so the larger one wins while neither is gone.
    return gone + bothParticipate * (RemoteInt.max(visibility, other) - gone)
  }

  /// `visible` while `condition` holds, `gone` while it does not.
  private static func visibility(if condition: RemoteBool) -> RemoteInt {
    // `ComponentVisibility.visible` is `gone` + 1, so the condition (1 or 0) lifts `gone` to it.
    condition.int + RemoteInt(Int(ComponentVisibility.gone))
  }
}
