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

  /// The visibility of a component given all of `visibilities`, as nested SwiftUI `if`s and
  /// `hidden()` combine: gone while any is gone, else invisible while any is invisible.
  ///
  /// - Returns: `nil` when `visibilities` is empty, and a single value as it is.
  static func combining(_ visibilities: [RemoteInt]) -> RemoteInt? {
    guard let first = visibilities.first, visibilities.count > 1 else { return visibilities.first }

    let gone = RemoteInt(Int(ComponentVisibility.gone))
    let rest = visibilities.dropFirst()
    // Each value appears once in each fold, so the expression grows linearly with the count.
    let allParticipate = rest.reduce(first != gone) { all, visibility in all && visibility != gone }
    // Invisible is the larger shown value, so the largest wins while none is gone.
    let largest = rest.reduce(first) { largest, visibility in RemoteInt.max(largest, visibility) }
    return gone + allParticipate.int * (largest - gone)
  }

  /// `visible` while `condition` holds, `gone` while it does not.
  private static func visibility(if condition: RemoteBool) -> RemoteInt {
    // `ComponentVisibility.visible` is `gone` + 1, so the condition (1 or 0) lifts `gone` to it.
    condition.int + RemoteInt(Int(ComponentVisibility.gone))
  }
}
