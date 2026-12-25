/// What a component's side along a row can be while the document plays.
struct RemoteSpacingEdge: OptionSet {
  let rawValue: UInt8

  /// A view SwiftUI spaces from a neighbour.
  static let standard = RemoteSpacingEdge(rawValue: 1 << 0)
  /// A view that takes no gap, such as a row that ends in a spacer.
  static let none = RemoteSpacingEdge(rawValue: 1 << 1)
  /// A spacer itself, which each stack turns into something else.
  static let spacer = RemoteSpacingEdge(rawValue: 1 << 2)
  /// A stack holding no views: no gap, and a z-stack looks past it.
  static let empty = RemoteSpacingEdge(rawValue: 1 << 3)
  /// No view at all.
  static let absent = RemoteSpacingEdge(rawValue: 1 << 4)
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
      ? RemoteSpacingEdges(leading: [.standard], trailing: [.standard])
      : combining(childEdges, in: kind)
    return RemoteComponentVisibility.spacingEdges(edges, visibleAs: modifiers)
  }

  /// The edges a component of `kind` takes from its children's.
  static func combining(_ childEdges: [RemoteSpacingEdges], in kind: RemoteWriter.ParentKind)
    -> RemoteSpacingEdges
  {
    let leading = childEdges.map(\.leading)
    let trailing = childEdges.map(\.trailing)
    // One side of a stack, from its children's same side, the outermost first.
    let stackSide = { (children: [RemoteSpacingEdge]) -> RemoteSpacingEdge in
      // A z-stack looks past spacers and empty stacks.
      let lookedPast: RemoteSpacingEdge = kind == .zStack ? [.spacer, .empty] : []
      var side: RemoteSpacingEdge = []
      var allMayBeAbsent = true
      var allMayBeLookedPast = true
      for child in children {
        var outcomes = child.subtracting(lookedPast.union(.absent))
        // A column spaces a spacer like a view, a row does not.
        if outcomes.remove(.spacer) != nil {
          outcomes.formUnion(kind == .horizontalStack ? [.none] : [.standard])
        }
        if outcomes.remove(.empty) != nil { outcomes.formUnion([.none]) }
        side.formUnion(outcomes)
        if child.isDisjoint(with: lookedPast.union(.absent)) { allMayBeLookedPast = false }
        if !child.contains(.absent) {
          allMayBeAbsent = false
          // Nothing behind a row's child that is always there reaches its end.
          if kind == .horizontalStack { break }
        }
      }
      if allMayBeAbsent { side.formUnion(.empty) }
      if kind == .zStack, allMayBeLookedPast,
        children.contains(where: { !$0.isDisjoint(with: [.spacer, .empty]) })
      {
        side.formUnion([.none])
      }
      return side
    }
    // The writer's own box is whichever of its children is there.
    let boxSide = { (children: [RemoteSpacingEdge]) -> RemoteSpacingEdge in
      children.isEmpty ? [.absent] : children.reduce([]) { $0.union($1) }
    }
    switch kind {
    case .spacer:
      return RemoteSpacingEdges(leading: [.spacer], trailing: [.spacer])
    case .leaf:
      return RemoteSpacingEdges(leading: [.standard], trailing: [.standard])
    case .wrapper:
      return RemoteSpacingEdges(leading: boxSide(leading), trailing: boxSide(trailing))
    case .horizontalStack:
      return RemoteSpacingEdges(
        leading: stackSide(leading), trailing: stackSide(trailing.reversed()))
    case .verticalStack, .zStack, .root:
      return RemoteSpacingEdges(leading: stackSide(leading), trailing: stackSide(trailing))
    }
  }
}
