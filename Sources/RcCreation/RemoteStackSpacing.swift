import RcWireOperations

/// The lengths SwiftUI uses when a stack or spacer leaves them to the system, in points, as
/// `LayoutSubview.spacing.distance(to:along:)` and rendered sizes report them on iOS.
enum RemoteLayoutMetrics {
  /// The automatic spacing between two adjacent stack members that are not text one above another.
  static let standardSpacing = 8.0
  /// A `Spacer()`'s minimum length along its stack when `minLength` is `nil`.
  static let spacerMinLength = 8.0
}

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
  func stackMembers(along axis: RemoteAxis, in environment: RemoteEnvironmentValues)
    -> [RemoteStackMember]
}

/// A wrapper that changes how the view it wraps is spaced in a stack.
protocol RemoteStackMemberWrapping {
  /// `member`, its content already wrapped, as this wrapper spaces it.
  func stackMember(wrapping member: RemoteStackMember) -> RemoteStackMember
}

/// The spacing one edge of a stack member asks for, as SwiftUI's `ViewSpacing`: the kinds of view
/// on that edge, all of them when several views share it, and none for a spacer.
struct RemoteEdgeSpacing: Equatable {
  enum Kind: Hashable {
    case standard
    /// Text whose font is `points` at the default text size, with its style's rounded line
    /// leading, which sets the gap above it under another text line.
    case text(points: Double, lineLeading: Double)
  }

  let kinds: [Kind]

  static let spacer = RemoteEdgeSpacing(kinds: [])
  static let standard = RemoteEdgeSpacing(kinds: [.standard])

  /// SwiftUI's `ViewSpacing.formUnion`: the edge of several views facing the same neighbour.
  static func union(_ edges: [RemoteEdgeSpacing]) -> RemoteEdgeSpacing {
    var kinds: [Kind] = []
    for kind in edges.flatMap(\.kinds) where !kinds.contains(kind) { kinds.append(kind) }
    return RemoteEdgeSpacing(kinds: kinds)
  }

  /// SwiftUI's `ViewSpacing.distance(to:along:)` from this trailing edge to `next`'s leading edge:
  /// the most any pair of their kinds asks for, and 0 beside a spacer.
  func distance(to next: RemoteEdgeSpacing, along axis: RemoteAxis) -> Double {
    let distances = kinds.flatMap { kind in
      next.kinds.map { nextKind in RemoteTextSpacing.distance(from: kind, to: nextKind, along: axis)
      }
    }
    return distances.max() ?? 0
  }
}

/// One member of a stack as SwiftUI's stacks see it, read once.
struct RemoteStackMember {
  /// What the stack writes for the member, never read again for its spacing.
  let content: any RemoteStackContent
  /// Whether the member shares the stack's leftover space: a flexible spacer or a flex weight.
  let isFlexible: Bool
  /// The spacing the edge facing the previous member asks for.
  let leading: RemoteEdgeSpacing
  /// The spacing the edge facing the next member asks for.
  let trailing: RemoteEdgeSpacing
  /// The play-time condition the member is shown under; `nil` when it is always shown.
  let visibleIf: RemoteBool?

  /// `content` with the same spacing and condition as this member.
  func with(content: any RemoteStackContent) -> RemoteStackMember {
    RemoteStackMember(
      content: content, isFlexible: isFlexible, leading: leading, trailing: trailing,
      visibleIf: visibleIf)
  }
}

extension RemoteStackMember {
  /// The member, shown only while `condition` also holds.
  func shown(if condition: RemoteBool) -> RemoteStackMember {
    RemoteStackMember(
      content: content, isFlexible: isFlexible, leading: leading, trailing: trailing,
      visibleIf: visibleIf.map { shown in shown && condition } ?? condition)
  }

  /// A member spaced as `edge` on both sides.
  init(content: any RemoteStackContent, isFlexible: Bool = false, edge: RemoteEdgeSpacing) {
    self.init(
      content: content, isFlexible: isFlexible, leading: edge, trailing: edge, visibleIf: nil)
  }

  /// The members of a stack as one member of another, as SwiftUI's `Layout.spacing` derives a
  /// stack's spacing: along the stack's own axis its edge members decide, across it all do.
  init(
    content: any RemoteStackContent, members: [RemoteStackMember], overlap: Bool,
    visibleIf: RemoteBool? = nil
  ) {
    let leading = overlap ? .union(members.map(\.leading)) : members.first?.leading ?? .spacer
    let trailing = overlap ? .union(members.map(\.trailing)) : members.last?.trailing ?? .spacer
    self.init(
      content: content, isFlexible: false, leading: leading, trailing: trailing,
      visibleIf: visibleIf)
  }
}

/// The members of a stack along `axis` written in `environment`, as SwiftUI's stacks see them:
/// builder blocks, loops, environment readers and your own views' bodies opened up, a wrapper
/// around several views made one member per view, and a condition the player evaluates made
/// one member per view of each branch, shown while its branch is taken.
func stackPlan(
  _ content: any RemoteStackContent, along axis: RemoteAxis, in environment: RemoteEnvironmentValues
) -> [RemoteStackMember] {
  if let builder = content as? any RemoteBuilderContent {
    return builder.builderMembers.flatMap { member in
      stackPlan(member, along: axis, in: environment)
    }
  }
  if let reader = content as? any RemoteEnvironmentReading {
    return stackPlan(reader.content(in: environment), along: axis, in: environment)
  }
  if let planning = content as? any RemoteStackMemberPlanning {
    return planning.stackMembers(along: axis, in: environment)
  }
  if let wrapper = content as? any RemoteContentWrapping {
    return wrappedPlan(of: wrapper, along: axis, in: environment)
      ?? [RemoteStackMember(content: content, edge: .standard)]
  }
  if !(content is any RemotePrimitive), let view = content as? any RemoteView {
    return stackPlan(body(of: view), along: axis, in: environment)
  }
  return [RemoteStackMember(content: content, edge: .standard)]
}

/// `wrapper` around the members of its content, or `nil` when it wraps stack content that is not
/// a view.
private func wrappedPlan(
  of wrapper: any RemoteContentWrapping, along axis: RemoteAxis,
  in environment: RemoteEnvironmentValues
) -> [RemoteStackMember]? {
  let inner = stackPlan(
    wrapper.wrappedContent, along: axis, in: wrapper.environment(inside: environment))
  let views = inner.compactMap { member in member.content as? any RemoteView }
  guard views.count == inner.count else { return nil }

  let wrapped = wrapper.wrapping(views)
  guard wrapped.count != inner.count else {
    return zip(wrapped, inner).map { content, member in
      wrappedMember(member.with(content: content), by: wrapper)
    }
  }
  // One wrapper around all of the views: each keeps its own condition inside it.
  let shown = zip(views, inner).map { view, member -> any RemoteView in
    member.visibleIf.map { condition in AnyRemoteView(view).visible(if: condition) }
      ?? view
  }
  return wrapper.wrapping(shown).map { content in
    wrappedMember(
      RemoteStackMember(content: content, members: inner, overlap: true), by: wrapper)
  }
}

private func wrappedMember(
  _ member: RemoteStackMember, by wrapper: any RemoteContentWrapping
) -> RemoteStackMember {
  (wrapper as? any RemoteStackMemberWrapping)?.stackMember(wrapping: member) ?? member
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
      members: members, spacing: spacing, sharesLeftoverRoom: sharesLeftoverRoom, axis: axis)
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

/// How a stack writes the space between its members, chosen once from its members.
enum RemoteStackGaps {
  /// One gap the layout's `spacedBy` puts between every pair of members shown: AndroidX skips a
  /// gone member before its gap (`ColumnLayout.java:473-474`), as SwiftUI drops an `if`'s gaps.
  case spacedBy(Double)
  /// Gaps that differ by pair, sit beside a flexible member, or beside shared leftover room.
  case perMember(RemoteMemberGaps)

  init(
    members: [RemoteStackMember], spacing: Double?, sharesLeftoverRoom: Bool, axis: RemoteAxis
  ) throws(RemoteEncodingError) {
    if let spacing, !spacing.isFinite { throw .nonFiniteValue }

    func distance(_ earlier: Int, _ later: Int) -> Double {
      spacing ?? members[earlier].trailing.distance(to: members[later].leading, along: axis)
    }
    let isFlexible = members.contains(where: \.isFlexible)
    let distances = Set(
      members.indices.flatMap { later in
        Self.possiblyAdjacent(to: later, in: members).map { earlier in distance(earlier, later) }
      })
    // A negative spacing stays one overlap in `spacedBy`: a gap box cannot be negative, and the
    // CMP player clamps negative padding to 0 (`RcComposePlayer.kt:3929`).
    // A distribution that shares the leftover room adds `spacedBy` on top of each share.
    let spacedByMisplacesGaps = distances.count > 1 || (sharesLeftoverRoom && distances != [0])
    guard isFlexible || spacedByMisplacesGaps, (spacing ?? 0) >= 0 else {
      self = .spacedBy(distances.first ?? 0)
      return
    }

    let lengths = members.indices.map { later in
      Self.gap(before: later, in: members) { earlier in distance(earlier, later) }
    }
    self = .perMember(RemoteMemberGaps(lengths: lengths, asBoxes: isFlexible, axis: axis))
  }

  /// The members before `later` that can be the last one shown before it: the one before it,
  /// and further back past every member the player may hide.
  private static func possiblyAdjacent(to later: Int, in members: [RemoteStackMember]) -> [Int] {
    var earlier: [Int] = []
    for index in stride(from: later - 1, through: 0, by: -1) {
      earlier.append(index)
      if members[index].visibleIf == nil { break }
    }
    return earlier
  }

  /// The distance before `later` from the last member shown before it, or 0 when none is:
  /// `Σ_k shown_k · Π_(k<m<later) hidden_m · distance(k)`, a constant unless a member the player
  /// may hide is in the run.
  private static func gap(
    before later: Int, in members: [RemoteStackMember], distance: (Int) -> Double
  ) -> RemoteFloat {
    var sum: RemoteFloat = 0
    var othersHidden: RemoteFloat?
    for earlier in possiblyAdjacent(to: later, in: members) {
      let length = RemoteFloat(distance(earlier))
      let condition = members[earlier].visibleIf
      let lengthIfShown = condition.map { condition in length * shown(condition) } ?? length
      sum = sum + (othersHidden.map { hidden in hidden * lengthIfShown } ?? lengthIfShown)
      if let condition {
        let hidden = 1 - shown(condition)
        othersHidden = othersHidden.map { others in others * hidden } ?? hidden
      }
    }
    return sum
  }

  /// 1 while `condition` holds and 0 while it does not.
  private static func shown(_ condition: RemoteBool) -> RemoteFloat {
    RemoteFloat(node: .integerView(condition.int.node))
  }
}

/// The gap before each member of a stack whose gaps `spacedBy` cannot hold.
struct RemoteMemberGaps {
  /// The gap before each member, in points; the first member's is 0.
  let lengths: [RemoteFloat]
  /// Whether each gap is a box in front of its member, shown with it, rather than the member's
  /// padding on the side facing the previous member: weights share out the space left after
  /// fixed children (`ColumnLayout.java:343-348`), and padding on a weighted member is inside its
  /// share, so only boxes keep SwiftUI's shares.
  let asBoxes: Bool
  let axis: RemoteAxis

  /// The modifiers that give a member `length` along the axis, in front of it.
  func modifier(for length: RemoteFloat) -> RemoteModifierElement {
    if asBoxes {
      return axis == .horizontal
        ? .frame(width: .exact(length), height: .exact(0))
        : .frame(width: .exact(0), height: .exact(length))
    }
    return .padding(
      axis == .horizontal ? RemoteEdgeInsets(leading: length) : RemoteEdgeInsets(top: length))
  }
}

/// A stack's members in writing order, each shown under its condition and given its gap.
struct RemoteSpacedMembers: RemoteStackContent, RemotePrimitive {
  let members: [RemoteStackMember]
  /// The gaps written per member, or `nil` when the layout holds them.
  let gaps: RemoteMemberGaps?

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    for (index, member) in members.enumerated() {
      let visibility =
        member.visibleIf.map { condition in [RemoteModifierElement.visibleIf(condition)] } ?? []
      var modifiers = visibility
      if let gaps, gaps.lengths[index].constant != 0 {
        let gap = gaps.modifier(for: gaps.lengths[index])
        if gaps.asBoxes {
          try writer.withModifiers(visibility + [gap]) { () throws(RemoteEncodingError) in
            try writer.writeBox()
          }
        } else {
          modifiers.append(gap)
        }
      }
      try writer.withModifiers(modifiers) { () throws(RemoteEncodingError) in
        try writer.write(member.content)
      }
    }
  }
}

/// SwiftUI's automatic distance between two kinds of stack-member edge on iOS, at the default
/// text size: `LayoutSubview.spacing.distance(to:along:)` on iOS 27.2 for every text style and
/// fixed sizes 8 to 48 points (`SwiftUIMetricsProbeTests` holds it to the running SwiftUI).
enum RemoteTextSpacing {
  /// San Francisco's ascender, descender and cap height per point of font size (2048 units an em).
  static let ascender = 1950.0 / 2048
  static let descender = 494.0 / 2048
  static let capHeight = 1443.0 / 2048

  /// Each text style's line leading, by its size in points at the default text size, rounded up:
  /// `UIFont.preferredFont(forTextStyle:).leading` on iOS 27.2. A fixed size has none.
  static let styleLeading: [Double: Double] = [
    11: 0, 12: 2, 13: 3, 15: 3, 16: 2, 17: 2, 20: 2, 22: 2, 28: 1, 34: 1,
  ]

  static func distance(
    from trailing: RemoteEdgeSpacing.Kind, to leading: RemoteEdgeSpacing.Kind,
    along axis: RemoteAxis
  ) -> Double {
    guard axis == .vertical else { return RemoteLayoutMetrics.standardSpacing }

    switch (trailing, leading) {
    case (.standard, .standard): return RemoteLayoutMetrics.standardSpacing
    case (.standard, .text(let points, _)): return descender * points + margin(points)
    case (.text(let points, _), .standard):
      return (ascender + descender - capHeight) * points + margin(points)
    case (.text, .text(_, let lineLeading)): return lineLeading
    }
  }

  /// The extra SwiftUI adds beside a text line: a point per started 10 points of line height.
  private static func margin(_ points: Double) -> Double {
    ((ascender + descender) * points / 10).rounded(.up)
  }
}
