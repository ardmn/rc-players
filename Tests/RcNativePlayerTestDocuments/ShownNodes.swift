@_spi(RemoteComposeController) import RcNativePlayerCore

/// The visibility that hides a node and its descendants from a walk of a snapshot.
public enum SkippedVisibility {
  /// Only gone nodes: those the player does not show, as a switch's other states are.
  case gone
  /// Gone and invisible nodes: those a person cannot see.
  case goneOrInvisible

  fileprivate var states: [Int] {
    switch self {
    case .gone: [NativeSwiftVisibility.gone]
    case .goneOrInvisible: [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible]
    }
  }
}

extension NativeSwiftNodeSnapshot {
  /// This node and all its descendants, depth first, whatever their visibility.
  public func allNodes() -> [NativeSwiftNodeSnapshot] {
    var nodes: [NativeSwiftNodeSnapshot] = []
    collect(into: &nodes, skippingVisibilities: [])
    return nodes
  }

  /// This node and its descendants, depth first, none under a node whose visibility is skipped.
  public func shownNodes(skipping skipped: SkippedVisibility) -> [NativeSwiftNodeSnapshot] {
    var nodes: [NativeSwiftNodeSnapshot] = []
    collect(into: &nodes, skippingVisibilities: skipped.states)
    return nodes
  }

  /// The text runs among ``shownNodes(skipping:)``, in the same order.
  public func shownTexts(skipping skipped: SkippedVisibility) -> [String] {
    shownNodes(skipping: skipped).compactMap(\.text?.value)
  }

  private func collect(into nodes: inout [NativeSwiftNodeSnapshot], skippingVisibilities: [Int]) {
    guard !skippingVisibilities.contains(visibility) else { return }

    nodes.append(self)
    for child in children {
      child.collect(into: &nodes, skippingVisibilities: skippingVisibilities)
    }
  }
}
