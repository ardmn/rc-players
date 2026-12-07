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

/// The children a stack lays out: `content`'s statements, with builder blocks, branches, loops
/// and the bodies of your own views opened up, as SwiftUI's stacks see them. A wrapper (a modifier,
/// an environment value) stays one member, so what it adds still applies when it is written.
func stackMembers(_ content: any RemoteStackContent) -> [any RemoteStackContent] {
  if let builder = content as? any RemoteBuilderContent {
    return builder.builderMembers.flatMap(stackMembers)
  }
  if !(content is any RemotePrimitive), let view = content as? any RemoteView {
    return stackMembers(body(of: view))
  }
  return [content]
}

private func body(of view: some RemoteView) -> any RemoteStackContent { view.body }

/// Whether a stack member shares the stack's leftover space: one given a
/// ``RemoteView/flexWeight(_:)``, or a flexible ``RemoteSpacer``, however modified.
func isFlexible(_ member: any RemoteStackContent) -> Bool {
  if let reporting = member as? any RemoteFlexWeightReporting {
    return reporting.containsFlexWeight
  }
  if let wrapper = member as? any RemoteContentWrapping {
    return stackMembers(wrapper.wrappedContent).contains(where: isFlexible)
  }
  return false
}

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

/// The side of a member that faces a neighbour along its parent stack's axis.
enum RemoteStackEdge: Equatable {
  /// The side facing the previous member: leading in a row, top in a column.
  case start
  /// The side facing the next member.
  case end
}

/// A view that states its own spacing preference: the built-in views whose preference is not the
/// standard one, and the stacks, which take theirs from their members.
protocol RemoteSpacingReporting {
  func spacingKind(facing edge: RemoteStackEdge, along axis: RemoteStackAxis) -> RemoteSpacingKind
}

/// `member`'s spacing preference on `edge`, looking through wrappers to the view they modify.
func spacingKind(
  of member: any RemoteStackContent, facing edge: RemoteStackEdge, along axis: RemoteStackAxis
) -> RemoteSpacingKind {
  if let reporting = member as? any RemoteSpacingReporting {
    return reporting.spacingKind(facing: edge, along: axis)
  }
  if let wrapper = member as? any RemoteContentWrapping {
    return wrappedSpacingKind(of: wrapper.wrappedContent, facing: edge, along: axis)
  }
  return .standard
}

/// The spacing preference a wrapper takes from the content it wraps.
func wrappedSpacingKind(
  of content: any RemoteStackContent, facing edge: RemoteStackEdge, along axis: RemoteStackAxis
) -> RemoteSpacingKind {
  edgeSpacingKind(members: stackMembers(content), facing: edge, along: axis)
}

/// The spacing preference of the member on `edge`; no member is no preference, as a spacer's.
private func edgeSpacingKind(
  members: [any RemoteStackContent], facing edge: RemoteStackEdge, along axis: RemoteStackAxis
) -> RemoteSpacingKind {
  let edgeMember = edge == .start ? members.first : members.last
  return edgeMember.map { spacingKind(of: $0, facing: edge, along: axis) } ?? .spacer
}

/// A stack's spacing preference on `edge`, as SwiftUI derives it from the members: along the
/// stack's own axis the member on that edge decides; across it, all of them do.
func stackSpacingKind(
  members: [any RemoteStackContent], stackAxis: RemoteStackAxis, facing edge: RemoteStackEdge,
  along axis: RemoteStackAxis
) -> RemoteSpacingKind {
  if stackAxis == axis { return edgeSpacingKind(members: members, facing: edge, along: axis) }
  return .union(members.map { spacingKind(of: $0, facing: edge, along: axis) })
}

/// The gap before each member, in points: `explicit` between every pair, or SwiftUI's automatic
/// spacing for each adjacent pair when `explicit` is `nil`. The first member's gap is 0.
func stackGaps(
  members: [any RemoteStackContent], explicit: Double?, axis: RemoteStackAxis
) throws(RemoteEncodingError) -> [Double] {
  if let explicit, !explicit.isFinite { throw .nonFiniteValue }
  return members.indices.map { index in
    guard index > 0 else { return 0 }
    if let explicit { return explicit }
    let previous = spacingKind(of: members[index - 1], facing: .end, along: axis)
    let next = spacingKind(of: members[index], facing: .start, along: axis)
    return previous.distance(to: next, along: axis)
  }
}

/// How a stack writes the space between its members.
enum RemoteStackGapLayout {
  /// One gap the layout's `spacedBy` puts between every pair of members.
  case uniform(Double)
  /// Each member's own gap, as its outermost padding on the side facing the previous member, and
  /// no `spacedBy`.
  case perMember([Double])

  /// The layout for `gaps`. A row with a flexible member writes its gaps per member even when they
  /// are equal: the players divide a weighted row's leftover space before adding `spacedBy`, so
  /// the flexible members would push the last one out.
  init(gaps: [Double], isWeightedRow: Bool) {
    let between = gaps.dropFirst()
    let first = between.first ?? 0
    let isUniform = between.allSatisfy { $0 == first }
    self = isUniform && !(isWeightedRow && first != 0) ? .uniform(first) : .perMember(gaps)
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
/// takes its gap with it as `spacedBy` would.
struct RemoteSpacedMembers: RemoteStackContent, RemotePrimitive {
  let members: [any RemoteStackContent]
  let gaps: [Double]
  let axis: RemoteStackAxis

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    for (member, gap) in zip(members, gaps) {
      guard gap != 0 else {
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
