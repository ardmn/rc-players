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
  /// A spacer with a padding or a frame of its own, which a z-stack no longer looks past.
  static let framedSpacer = RemoteSpacingEdge(rawValue: 1 << 5)
  /// A stack whose one view is a spacer: no gap, even in a frame that sets its width.
  static let loneSpacer = RemoteSpacingEdge(rawValue: 1 << 6)
  /// A column whose one view is a spacer: a view, but not in a z-stack that looks past the others.
  static let loneSpacerColumn = RemoteSpacingEdge(rawValue: 1 << 7)

  /// Whether SwiftUI spaces this side from a neighbour in every state.
  var isAlwaysSpaced: Bool { !isEmpty && isSubset(of: [.standard, .loneSpacerColumn]) }

  /// This side, with any of `outcomes` turned into `outcome`.
  func replacing(_ outcomes: Self, with outcome: Self) -> Self {
    isDisjoint(with: outcomes) ? self : subtracting(outcomes).union(outcome)
  }

  /// This side inside a padding or a frame that gives it no spacing.
  private var insideLayout: Self {
    replacing(.spacer, with: .framedSpacer).replacing([.loneSpacer, .empty], with: .none)
      .replacing(.loneSpacerColumn, with: .standard)
  }

  /// This side inside a padding of `inset`, which is spaced like a view unless it is zero.
  func padded(by inset: RemoteFloat) -> Self {
    if inset.constant == 0 { return insideLayout }
    let spaced =
      subtracting(.absent).isEmpty ? self : union(.standard).intersection([.standard, .absent])
    return inset.constant == nil ? insideLayout.union(spaced) : spaced
  }

  /// This side inside a frame: one that sets the width is spaced like a view, unless around a spacer.
  func framed(settingWidth setsWidth: Bool) -> Self {
    (setsWidth ? replacing([.none, .empty, .framedSpacer], with: .standard) : self).insideLayout
  }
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
    let modified = modifiers.reversed().reduce(edges) { $0.modified(by: $1) }
    return RemoteComponentVisibility.spacingEdges(modified, visibleAs: modifiers)
  }

  /// These edges inside one modifier.
  private func modified(by modifier: RemoteModifierElement) -> RemoteSpacingEdges {
    switch modifier {
    case .padding(let insets):
      RemoteSpacingEdges(
        leading: leading.padded(by: insets.leading), trailing: trailing.padded(by: insets.trailing))
    case .frame(let width, _, _, _):
      RemoteSpacingEdges(
        leading: leading.framed(settingWidth: width != nil),
        trailing: trailing.framed(settingWidth: width != nil))
    default: self
    }
  }

  /// The edges a component of `kind` takes from its children's.
  static func combining(_ childEdges: [RemoteSpacingEdges], in kind: RemoteWriter.ParentKind)
    -> RemoteSpacingEdges
  {
    let leading = childEdges.map(\.leading)
    let trailing = childEdges.map(\.trailing)
    // One side of a stack, from its children's same side, the outermost first.
    let stackSide = { (children: [RemoteSpacingEdge]) -> RemoteSpacingEdge in
      // SwiftUI takes a stack of one view for that view, so a frame around it finds the spacer.
      if children == [.loneSpacer] || (children == [.spacer] && kind != .verticalStack) {
        return .loneSpacer
      }
      if children == [.loneSpacerColumn] || children == [.spacer] { return .loneSpacerColumn }
      // A z-stack looks past spacers and empty stacks.
      let lookedPast: RemoteSpacingEdge = kind == .zStack ? [.spacer, .empty] : []
      var side: RemoteSpacingEdge = []
      var allMayBeAbsent = true
      var allMayBeLookedPast = true
      for child in children {
        // A column spaces a spacer like a view, a row and a z-stack do not.
        side.formUnion(
          child.subtracting(lookedPast.union(.absent))
            .replacing([.spacer, .framedSpacer], with: kind == .verticalStack ? .standard : .none)
            .replacing([.empty, .loneSpacer], with: .none)
            .replacing(.loneSpacerColumn, with: .standard))
        if child.isDisjoint(with: lookedPast.union([.absent, .loneSpacerColumn])) {
          allMayBeLookedPast = false
        }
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
    // The writer's own box holds any one state's views, so a side may be any child's.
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

extension RemoteModifierElement {
  /// Whether this modifier can change how an automatic row spaces its view.
  var changesSpacing: Bool {
    switch self {
    case .padding, .frame, .scroll: true
    default: RemoteComponentVisibility.visibility(of: self) != nil
    }
  }
}
