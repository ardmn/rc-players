import RcWireOperations

/// Content made by ``RemoteViewBuilder`` that holds other content: a block, a branch, an optional
/// or a ``RemoteForEach``. A stack reads its members through this to space each adjacent pair.
package protocol RemoteBuilderContent {
  /// The content this builder value holds, in writing order, one level deep.
  var builderMembers: [any RemoteStackContent] { get }
}

extension EmptyRemoteView: RemoteBuilderContent {
  package var builderMembers: [any RemoteStackContent] { [] }
}

extension RemoteTupleView: RemoteBuilderContent {
  package var builderMembers: [any RemoteStackContent] { [first, second] }
}

extension RemoteConditionalContent: RemoteBuilderContent {
  package var builderMembers: [any RemoteStackContent] {
    switch storage {
    case .first(let content): [content]
    case .second(let content): [content]
    }
  }
}

extension Optional: RemoteBuilderContent where Wrapped: RemoteStackContent {
  package var builderMembers: [any RemoteStackContent] { map { [$0] } ?? [] }
}

extension RemoteForEach: RemoteBuilderContent {
  package var builderMembers: [any RemoteStackContent] { contents }
}

/// Content that builds its views from the environment it is written in.
package protocol RemoteEnvironmentReading {
  /// The content written in `environment`.
  func content(in environment: RemoteEnvironmentValues) -> any RemoteStackContent
}

/// A view that is not one member spaced as the standard: text, spacers, stacks and conditions.
protocol RemoteStackMemberPlanning {
  /// The view as the members of a stack along `axis`, its content read once.
  func stackMembers(
    along axis: RemoteAxis, in environment: RemoteEnvironmentValues, overlapping: Bool
  ) -> [RemoteStackMember]
}

/// A wrapper that changes how the view it wraps is spaced in a stack.
protocol RemoteStackMemberWrapping {
  var wrapsMembersTogether: Bool { get }
  /// `member`, its content already wrapped, as this wrapper spaces it in a stack along `axis`.
  func stackMember(wrapping member: RemoteStackMember, along axis: RemoteAxis)
    -> RemoteStackMember
}

extension RemoteStackMemberWrapping {
  var wrapsMembersTogether: Bool { false }
}

/// One member of a stack as SwiftUI's stacks see it, read once.
struct RemoteStackMember {
  /// What the stack writes for the member, never read again for its spacing.
  let content: any RemoteStackContent
  /// Whether the member shares the stack's leftover space: a flexible spacer or a flex weight.
  let isFlexible: Bool
  /// The spacing the edge facing the previous member asks for.
  let leading: RemoteMemberEdge
  /// The spacing the edge facing the next member asks for.
  let trailing: RemoteMemberEdge
  /// The play-time condition the member is shown under; `nil` when it is always shown.
  let visibleIf: RemoteBool?
  /// The innermost visibility modifier written on this component, if it sets one.
  var ownVisibility: RemoteInt? = nil

  /// Whether the player lays out the member. Invisible views still take space.
  var participates: RemoteBool? {
    guard let ownVisibility else { return visibleIf }
    let present = RemoteComponentVisibility.participates(ownVisibility)
    if present == true { return visibleIf }
    if present == false { return false }
    return visibleIf.map { $0 && present } ?? present
  }

  /// `content` with the same spacing and condition as this member.
  func with(content: any RemoteStackContent) -> RemoteStackMember {
    RemoteStackMember(
      content: content, isFlexible: isFlexible, leading: leading, trailing: trailing,
      visibleIf: visibleIf, ownVisibility: ownVisibility)
  }
}

extension RemoteStackMember {
  /// The member, shown only while `condition` also holds.
  func shown(if condition: RemoteBool) -> RemoteStackMember {
    RemoteStackMember(
      content: content, isFlexible: isFlexible, leading: leading, trailing: trailing,
      visibleIf: visibleIf.map { shown in shown && condition } ?? condition,
      ownVisibility: ownVisibility)
  }

  /// A member spaced as `edge` on both sides.
  init(content: any RemoteStackContent, isFlexible: Bool = false, edge: RemoteMemberEdge) {
    self.init(
      content: content, isFlexible: isFlexible, leading: edge, trailing: edge, visibleIf: nil)
  }

  /// The members of a stack as one member of another, as SwiftUI's `Layout.spacing` derives a
  /// stack's spacing from the members it shows: along the stack's own axis its first and last
  /// shown members decide, across it all shown members do.
  /// - Parameter hidesWithMembers: Whether the member is hidden whenever all of `members` are.
  init(
    content: any RemoteStackContent, members: [RemoteStackMember], overlap: Bool,
    hidesWithMembers: Bool = false
  ) {
    let participating = members.filter { $0.participates != false }
    let leadingEdges = participating.map {
      RemoteShownEdge(condition: $0.participates, edge: $0.leading)
    }
    let trailingEdges = participating.reversed().map { member in
      RemoteShownEdge(condition: member.participates, edge: member.trailing)
    }
    let leading: RemoteMemberEdge =
      overlap ? .joined(leadingEdges, canBeEmpty: !hidesWithMembers) : .first(of: leadingEdges)
    let trailing: RemoteMemberEdge =
      overlap ? .joined(trailingEdges, canBeEmpty: !hidesWithMembers) : .first(of: trailingEdges)
    self.init(
      content: content, isFlexible: false, leading: leading, trailing: trailing, visibleIf: nil)
  }
}

/// The members of a stack along `axis` written in `environment`, as SwiftUI's stacks see them:
/// builders, readers and bodies opened, and a play-time condition's views shown with their branch.
func stackPlan(
  _ content: any RemoteStackContent, along axis: RemoteAxis,
  in environment: RemoteEnvironmentValues, overlapping: Bool = false
) -> [RemoteStackMember] {
  if let builder = content as? any RemoteBuilderContent {
    return builder.builderMembers.flatMap { member in
      stackPlan(member, along: axis, in: environment, overlapping: overlapping)
    }
  }
  if let reader = content as? any RemoteEnvironmentReading {
    return stackPlan(
      reader.content(in: environment), along: axis, in: environment, overlapping: overlapping)
  }
  if let planning = content as? any RemoteStackMemberPlanning {
    return planning.stackMembers(along: axis, in: environment, overlapping: overlapping)
  }
  if let wrapper = content as? any RemoteContentWrapping {
    return wrappedPlan(of: wrapper, along: axis, in: environment, overlapping: overlapping)
      ?? [RemoteStackMember(content: content, edge: .standard)]
  }
  if !(content is any RemotePrimitive), let view = content as? any RemoteView {
    return stackPlan(body(of: view), along: axis, in: environment, overlapping: overlapping)
  }
  return [RemoteStackMember(content: content, edge: .standard)]
}

/// `wrapper` around the members of its content, or `nil` when it wraps stack content that is not
/// a view.
private func wrappedPlan(
  of wrapper: any RemoteContentWrapping, along axis: RemoteAxis,
  in environment: RemoteEnvironmentValues, overlapping: Bool
) -> [RemoteStackMember]? {
  let inner = stackPlan(
    wrapper.wrappedContent, along: axis, in: wrapper.environment(inside: environment),
    overlapping: overlapping)
  let views = inner.compactMap { member in member.content as? any RemoteView }
  guard views.count == inner.count else { return nil }

  let wrapped = wrapper.wrapping(views)
  let groupsMembers = (wrapper as? any RemoteStackMemberWrapping)?.wrapsMembersTogether ?? false
  guard groupsMembers || wrapped.count != inner.count else {
    return zip(wrapped, inner).map { content, member in
      wrappedMember(member.with(content: content), by: wrapper, along: axis)
    }
  }
  // One wrapper around all of the views: each keeps its own condition inside it, and the wrapper
  // is shown while any of them is, as SwiftUI draws nothing around a hidden `if`.
  let shown = zip(views, inner).map { view, member -> any RemoteView in
    member.visibleIf.map { condition in AnyRemoteView(view).inBranch(shownIf: condition) }
      ?? view
  }
  return wrapper.wrapping(shown).map { content in
    let member = wrappedMember(
      RemoteStackMember(
        content: content, members: inner, overlap: true, hidesWithMembers: true),
      by: wrapper,
      along: axis)
    return anyParticipating(inner).map { condition in member.shown(if: condition) } ?? member
  }
}

/// The condition under which any of `members` takes space, or `nil` when one always does.
func anyParticipating(_ members: [RemoteStackMember]) -> RemoteBool? {
  var conditions: [RemoteBool] = []
  var seen: Set<RemoteBool> = []
  for member in members {
    guard let condition = member.participates else { return nil }
    if condition != false, seen.insert(condition).inserted { conditions.append(condition) }
  }
  // A balanced disjunction keeps the writer's recursive expression walks shallow.
  func disjunction(_ terms: ArraySlice<RemoteBool>) -> RemoteBool {
    if terms.count == 1 { return terms[terms.startIndex] }
    let middle = terms.startIndex + terms.count / 2
    return disjunction(terms[..<middle]) || disjunction(terms[middle...])
  }
  return conditions.isEmpty ? false : disjunction(conditions[...])
}

private func wrappedMember(
  _ member: RemoteStackMember, by wrapper: any RemoteContentWrapping, along axis: RemoteAxis
) -> RemoteStackMember {
  (wrapper as? any RemoteStackMemberWrapping)?.stackMember(wrapping: member, along: axis) ?? member
}

private func body(of view: some RemoteView) -> any RemoteStackContent { view.body }

/// A stack's members, planned once, as the stack writes them.
struct RemotePlannedStack: RemoteView, RemotePrimitive {
  typealias Body = Never

  /// The axis the members are laid out along, or `nil` for overlapping members.
  let axis: RemoteAxis?
  /// The layout's wire positioning on each axis: the alignment across `axis` and the
  /// distribution along it.
  let positioning: (horizontal: Int32, vertical: Int32)
  /// The explicit spacing, or `nil` for SwiftUI's automatic spacing.
  let spacing: Double?
  /// Whether the distribution shares the room left over between the members.
  let sharesLeftoverRoom: Bool
  let members: [RemoteStackMember]

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let componentID = writer.newComponentID()
    guard let axis else {
      let layout = BoxLayout(
        componentId: componentID, animationId: IdEncoding.noId,
        horizontalPositioning: positioning.horizontal, verticalPositioning: positioning.vertical)
      let children = RemoteSpacedMembers(members: members, gaps: nil)
      return try writer.writeLayout(.boxLayout(layout), kind: .zStack, content: children)
    }

    let gaps = try RemoteStackGaps(
      members: members, spacing: spacing, sharesLeftoverRoom: sharesLeftoverRoom, axis: axis,
      displayScale: Double(writer.displayScale)
    ) { length throws(RemoteEncodingError) in
      RemoteFloat(node: .declared(try writer.floatID(length.node)))
    }
    let spacedBy: Float
    let children: RemoteSpacedMembers
    switch gaps {
    case .spacedBy(let gap):
      spacedBy = try writer.pixels(gap)
      children = RemoteSpacedMembers(members: members, gaps: nil)
    case .perMember(let memberGaps):
      spacedBy = 0
      children = RemoteSpacedMembers(members: members, gaps: memberGaps)
    }
    switch axis {
    case .horizontal:
      let layout = RowLayout(
        componentId: componentID, animationId: IdEncoding.noId,
        horizontalPositioning: positioning.horizontal,
        verticalPositioning: positioning.vertical, spacedBy: spacedBy)
      try writer.writeLayout(.rowLayout(layout), kind: .horizontalStack, content: children)
    case .vertical:
      let layout = ColumnLayout(
        componentId: componentID, animationId: IdEncoding.noId,
        horizontalPositioning: positioning.horizontal,
        verticalPositioning: positioning.vertical, spacedBy: spacedBy)
      try writer.writeLayout(.columnLayout(layout), kind: .verticalStack, content: children)
    }
  }
}

/// A stack's members in writing order, each shown under its condition and given its gap.
struct RemoteSpacedMembers: RemoteStackContent, RemotePrimitive {
  let members: [RemoteStackMember]
  /// The gaps written per member, or `nil` when the layout holds them.
  let gaps: RemoteMemberGaps?

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let boxesWhile = try writer.declaredCondition(gaps?.boxesWhile ?? false)
    for (index, member) in members.enumerated() {
      let visibility =
        member.visibleIf.map { condition in [RemoteModifierElement.branchCondition(condition)] }
        ?? []
      var modifiers = visibility
      let gapLength = gaps?.lengths[index]
      if let gaps, let length = gapLength, length.constant != 0 {
        if boxesWhile != false {
          var gapModifiers = [gaps.modifier(for: length, asBox: true)]
          var condition = member.participates
          if boxesWhile != true {
            condition = condition.map { $0 && boxesWhile } ?? boxesWhile
          }
          if let condition {
            gapModifiers.append(.branchCondition(condition))
          }
          try writer.withModifiers(gapModifiers) { () throws(RemoteEncodingError) in
            try writer.writeBox()
          }
        }
        if boxesWhile != true {
          let padding =
            boxesWhile == false
            ? length : length * RemoteFloat(node: .integerView((!boxesWhile).int.node))
          modifiers.append(gaps.modifier(for: padding, asBox: false))
        }
      }
      try writer.withModifiers(modifiers) { () throws(RemoteEncodingError) in
        try writer.write(member.content)
      }
    }
  }
}
