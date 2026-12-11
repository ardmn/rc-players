/// The lengths SwiftUI uses when a stack or spacer leaves them to the system, in points, as
/// `LayoutSubview.spacing.distance(to:along:)` and rendered sizes report them on iOS and macOS.
enum RemoteLayoutMetrics {
  /// The automatic spacing between two adjacent stack members that are not both text lines.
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

/// The children a stack written in `environment` lays out: `content`'s statements, with builder
/// blocks, branches, loops, environment readers and the bodies of your own views opened up, as
/// SwiftUI's stacks see them. A wrapper (a modifier, an environment value) around several views
/// becomes one member per view, each wrapped alike.
func stackMembers(_ content: any RemoteStackContent, in environment: RemoteEnvironmentValues)
  -> [any RemoteStackContent]
{
  if let builder = content as? any RemoteBuilderContent {
    return builder.builderMembers.flatMap { member in stackMembers(member, in: environment) }
  }
  if let reader = content as? any RemoteEnvironmentReading {
    return stackMembers(reader.content(in: environment), in: environment)
  }
  if let wrapper = content as? any RemoteContentWrapping {
    return wrappedMembers(of: wrapper, in: environment) ?? [content]
  }
  if !(content is any RemotePrimitive), let view = content as? any RemoteView {
    return stackMembers(body(of: view), in: environment)
  }
  return [content]
}

/// `wrapper` around the views it wraps, as read once here, or `nil` when it wraps stack content
/// that is not a view.
private func wrappedMembers(
  of wrapper: any RemoteContentWrapping, in environment: RemoteEnvironmentValues
) -> [any RemoteStackContent]? {
  let members = stackMembers(
    wrapper.wrappedContent, in: wrapper.environment(inside: environment))
  let views = members.compactMap { member in member as? any RemoteView }
  return views.count == members.count ? wrapper.wrapping(views) : nil
}

private func body(of view: some RemoteView) -> any RemoteStackContent { view.body }

/// How a stack member asks to be spaced from its neighbours, as SwiftUI's `ViewSpacing`.
enum RemoteSpacingKind: Equatable {
  /// A spacer: no automatic gap on either side.
  case spacer
  /// A line of text: SwiftUI puts 0 to 2 points, by font, between two text lines one above the
  /// other; they get no gap here.
  case text
  /// Any other view: the standard spacing.
  case standard

  /// The automatic gap between `self` and `next` along `axis`, in points.
  func distance(to next: RemoteSpacingKind, along axis: RemoteStackAxis) -> Double {
    if self == .spacer || next == .spacer { return 0 }
    let twoTextLines = self == .text && next == .text && axis == .vertical
    return twoTextLines ? 0 : RemoteLayoutMetrics.standardSpacing
  }

  /// SwiftUI's union of several views' spacing: the widest preference any of them has.
  static func union(_ kinds: [RemoteSpacingKind]) -> RemoteSpacingKind {
    let spaced = kinds.filter { $0 != .spacer }
    if spaced.isEmpty { return .spacer }
    return spaced.allSatisfy { $0 == .text } ? .text : .standard
  }
}

/// The direction a stack lays its members out in.
enum RemoteStackAxis: Equatable {
  case horizontal, vertical
}

/// What a stack needs to know about one member, read in one pass over the member's content.
struct RemoteMemberLayout: Equatable {
  /// Whether the member shares the stack's leftover space: a flexible ``RemoteSpacer`` or a view
  /// given a ``RemoteView/flexWeight(_:)``, however modified.
  var isFlexible: Bool
  /// The spacing the member asks for on the side facing the previous member.
  var start: RemoteSpacingKind
  /// The spacing the member asks for on the side facing the next member.
  var end: RemoteSpacingKind

  init(isFlexible: Bool, start: RemoteSpacingKind, end: RemoteSpacingKind) {
    self.isFlexible = isFlexible
    self.start = start
    self.end = end
  }

  init(isFlexible: Bool, spacing: RemoteSpacingKind) {
    self.init(isFlexible: isFlexible, start: spacing, end: spacing)
  }
}

/// A view that states its own layout in a stack: the built-in views whose spacing is not the
/// standard one, the stacks, which take theirs from their members, and modifiers that change it.
protocol RemoteSpacingReporting {
  func memberLayout(along axis: RemoteStackAxis, in environment: RemoteEnvironmentValues)
    -> RemoteMemberLayout
}

/// `member`'s layout in a stack along `axis`, looking through wrappers to the view they modify.
func memberLayout(
  of member: any RemoteStackContent, along axis: RemoteStackAxis,
  in environment: RemoteEnvironmentValues
) -> RemoteMemberLayout {
  if let reporting = member as? any RemoteSpacingReporting {
    return reporting.memberLayout(along: axis, in: environment)
  }
  let flexWeight = (member as? any RemoteFlexWeightReporting)?.containsFlexWeight
  if let wrapper = member as? any RemoteContentWrapping {
    var layout = wrappedLayout(
      of: wrapper.wrappedContent, along: axis, in: wrapper.environment(inside: environment))
    layout.isFlexible = flexWeight ?? layout.isFlexible
    return layout
  }
  return RemoteMemberLayout(isFlexible: flexWeight ?? false, spacing: .standard)
}

/// The layout a wrapper takes from the content it wraps.
func wrappedLayout(
  of content: any RemoteStackContent, along axis: RemoteStackAxis,
  in environment: RemoteEnvironmentValues
) -> RemoteMemberLayout {
  edgeLayout(
    stackMembers(content, in: environment).map { member in
      memberLayout(of: member, along: axis, in: environment)
    })
}

/// Members in a line, as one: flexible if any of them is, and spaced as the member on each edge.
/// No member asks for no spacing, as a spacer does.
private func edgeLayout(_ inner: [RemoteMemberLayout]) -> RemoteMemberLayout {
  RemoteMemberLayout(
    isFlexible: inner.contains(where: \.isFlexible), start: inner.first?.start ?? .spacer,
    end: inner.last?.end ?? .spacer)
}

/// A stack's own layout as a member of another stack, as SwiftUI derives its spacing from the
/// members: along the stack's own axis the member on each edge decides; across it, all of them do.
/// The stack itself never shares its parent's leftover space.
func stackLayout(
  members: [any RemoteStackContent], stackAxis: RemoteStackAxis, along axis: RemoteStackAxis,
  in environment: RemoteEnvironmentValues
) -> RemoteMemberLayout {
  guard stackAxis == axis else {
    return overlappingLayout(members: members, along: axis, in: environment)
  }

  let edges = edgeLayout(
    members.map { member in memberLayout(of: member, along: axis, in: environment) })
  return RemoteMemberLayout(isFlexible: false, start: edges.start, end: edges.end)
}

/// The layout of members that all face the same neighbours, as a z-stack's overlapping views do.
func overlappingLayout(
  members: [any RemoteStackContent], along axis: RemoteStackAxis,
  in environment: RemoteEnvironmentValues
) -> RemoteMemberLayout {
  let inner = members.map { member in memberLayout(of: member, along: axis, in: environment) }
  return RemoteMemberLayout(
    isFlexible: false, start: .union(inner.map(\.start)), end: .union(inner.map(\.end)))
}

/// The gap before each member, in points: `explicit` between every pair, or SwiftUI's automatic
/// spacing for each adjacent pair when `explicit` is `nil`. The first member's gap is 0.
func stackGaps(
  layouts: [RemoteMemberLayout], explicit: Double?, axis: RemoteStackAxis
) throws(RemoteEncodingError) -> [Double] {
  if let explicit, !explicit.isFinite { throw .nonFiniteValue }
  return layouts.indices.map { index in
    guard index > 0 else { return 0 }
    return explicit ?? layouts[index - 1].end.distance(to: layouts[index].start, along: axis)
  }
}

/// How a stack writes the space between its members.
enum RemoteStackGapLayout {
  /// One gap the layout's `spacedBy` puts between every pair of members.
  case uniform(Double)
  /// Each member's own gap, as its outermost padding on the side facing the previous member, and
  /// no `spacedBy`.
  case perMember([Double])

  /// The layout for `gaps`. A stack with a flexible member writes nonzero gaps per member even
  /// when they are equal: AndroidX's `RowLayout` and `ColumnLayout` share out the leftover space
  /// without counting `spacedBy`, so the gaps would push the last member out.
  init(gaps: [Double], hasFlexibleMember: Bool) {
    let between = gaps.dropFirst()
    let first = between.first ?? 0
    let isUniform = between.allSatisfy { $0 == first }
    let spacedByOverflows = hasFlexibleMember && first != 0
    self = isUniform && !spacedByOverflows ? .uniform(first) : .perMember(gaps)
  }

  /// The points the layout's `spacedBy` puts between members.
  var spacedBy: Double {
    switch self {
    case .uniform(let gap): gap
    case .perMember: 0
    }
  }

  /// What the stack writes as its children: `members`, read once, with the gaps `spacedBy` does
  /// not hold.
  func children(members: [any RemoteStackContent], axis: RemoteStackAxis) -> RemoteSpacedMembers {
    switch self {
    case .uniform: RemoteSpacedMembers(members: members, gaps: members.map { _ in 0 }, axis: axis)
    case .perMember(let gaps): RemoteSpacedMembers(members: members, gaps: gaps, axis: axis)
    }
  }
}

/// A stack's members, each with its gap as padding outside its own modifiers, so a gone member
/// takes its own gap with it; unlike `spacedBy`, the next member keeps its gap. Padding cannot
/// be negative, so a negative gap overlaps nothing here.
struct RemoteSpacedMembers: RemoteStackContent, RemotePrimitive {
  let members: [any RemoteStackContent]
  let gaps: [Double]
  let axis: RemoteStackAxis

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    for (member, gap) in zip(members, gaps) {
      guard gap > 0 else {
        try writer.write(member)
        continue
      }
      let length = RemoteFloat(gap)
      let insets =
        axis == .horizontal ? RemoteEdgeInsets(leading: length) : RemoteEdgeInsets(top: length)
      try writer.withModifier(.padding(insets)) { () throws(RemoteEncodingError) in
        try writer.write(member)
      }
    }
  }
}
