import RcWireOperations

/// The visibility a component's modifiers give it: the integer its one `ComponentVisibility`
/// operation reads.
enum RemoteComponentVisibility {
  private static let gone = RemoteInt(Int(ComponentVisibility.gone))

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

    let rest = visibilities.dropFirst()
    let smallest = rest.reduce(first, RemoteInt.min)
    let largest = rest.reduce(first, RemoteInt.max)
    // Gone is the smallest value, so the smallest is gone exactly when one is (or unknown, below
    // it); invisible is the largest shown value, so it wins while none is gone.
    let noneIsGone = RemoteInt.max((smallest - gone).signum(), 0)
    return gone + noneIsGone * (largest - gone)
  }

  /// `visible` while `condition` is positive, `gone` while it is zero or negative.
  private static func visibility(if condition: RemoteBool) -> RemoteInt {
    // A host may write any integer into a Bool; AndroidX selects only on `> 0`
    // (IntegerExpressionEvaluator.java:258 at eea249910d72).
    let shown = RemoteInt.max(condition.int.signum(), 0)
    // `visible` is `gone` + 1 (Component.java:548-549 at eea249910d72); skip adding `gone` while
    // it is 0.
    return ComponentVisibility.gone == 0 ? shown : gone + shown
  }
}
