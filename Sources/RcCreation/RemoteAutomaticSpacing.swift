/// Whether SwiftUI spaces a neighbour from one side of a view.
enum RemoteSpacingEdge {
  case standard
  case none
  /// A spacer's side: no gap beside it, and a column or z-stack looks past it.
  case neutral
}

/// A component's two sides along a row, which decide the gaps of an automatic ``RemoteHStack``.
struct RemoteSpacingEdges {
  /// SwiftUI's default distance between two neighbours in an `HStack`, in points.
  static let standardSpacing = 8.0

  let leading: RemoteSpacingEdge
  let trailing: RemoteSpacingEdge

  /// The edges of a closed component.
  static func spacingEdges(
    of kind: RemoteWriter.ParentKind, childEdges: [RemoteSpacingEdges],
    modifiedBy modifiers: [RemoteModifierElement]
  ) -> RemoteSpacingEdges {
    let scrolls = modifiers.contains { modifier in
      if case .scroll = modifier { true } else { false }
    }
    // SwiftUI spaces a scroll view like any view, whatever it holds.
    let edges =
      scrolls
      ? RemoteSpacingEdges(leading: .standard, trailing: .standard)
      : combining(childEdges, in: kind)
    return RemoteComponentVisibility.spacingEdges(edges, visibleAs: modifiers)
  }

  /// The edges a component of `kind` takes from its children's.
  static func combining(_ childEdges: [RemoteSpacingEdges], in kind: RemoteWriter.ParentKind)
    -> RemoteSpacingEdges
  {
    switch kind {
    case .spacer:
      return RemoteSpacingEdges(leading: .neutral, trailing: .neutral)
    case .leaf:
      return RemoteSpacingEdges(leading: .standard, trailing: .standard)
    case .horizontalStack:
      // A spacer at a row's end leaves that side without a gap.
      let leading = childEdges.first?.leading ?? .none
      let trailing = childEdges.last?.trailing ?? .none
      return RemoteSpacingEdges(
        leading: leading == .neutral ? .none : leading,
        trailing: trailing == .neutral ? .none : trailing)
    case .wrapper:
      // SwiftUI has no view here: a spacer or nothing inside stays neutral unless a side refuses.
      let combined = { (edges: [RemoteSpacingEdge]) -> RemoteSpacingEdge in
        if edges.contains(.none) {
          .none
        } else if edges.isEmpty || edges.contains(.neutral) {
          .neutral
        } else {
          .standard
        }
      }
      return RemoteSpacingEdges(
        leading: combined(childEdges.map(\.leading)),
        trailing: combined(childEdges.map(\.trailing)))
    case .verticalStack, .zStack, .root:
      // A column or z-stack looks past spacers.
      let looksPastSpacers = kind == .verticalStack || kind == .zStack
      let combined = { (edges: [RemoteSpacingEdge]) -> RemoteSpacingEdge in
        let counted = looksPastSpacers ? edges.filter { $0 != .neutral } : edges
        return !counted.isEmpty && counted.allSatisfy { $0 == .standard } ? .standard : .none
      }
      return RemoteSpacingEdges(
        leading: combined(childEdges.map(\.leading)),
        trailing: combined(childEdges.map(\.trailing)))
    }
  }
}
