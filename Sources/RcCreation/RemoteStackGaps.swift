import RcWireOperations

/// How a stack writes the space between its members, chosen once from its members.
enum RemoteStackGaps {
  /// One gap the layout's `spacedBy` puts between every pair of members shown: AndroidX skips a
  /// gone member before its gap (`ColumnLayout.java:473-474`), as SwiftUI drops an `if`'s gaps.
  case spacedBy(Double)
  /// Gaps that differ by pair, sit beside a flexible member, or beside shared leftover room.
  case perMember(RemoteMemberGaps)

  /// - Parameter declare: Writes a length as its own float and returns a reference to it, so
  ///   each gap after members the player may hide stays a few terms long.
  init(
    members: [RemoteStackMember], spacing: Double?, sharesLeftoverRoom: Bool, axis: RemoteAxis,
    displayScale: Double,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) {
    if let spacing, !spacing.isFinite { throw .nonFiniteValue }

    // An explicit spacing separates every pair alike, spacers included.
    let leading = { (member: RemoteStackMember) in
      spacing == nil ? member.leading : RemoteMemberEdge.standard
    }
    func trailing(_ member: RemoteStackMember) throws(RemoteEncodingError)
      -> RemoteTrailingDistances
    {
      guard let spacing else {
        return try member.trailing.trailingDistances(
          along: axis, displayScale: displayScale, declare: declare)
      }
      return RemoteTrailingDistances(toStandard: RemoteFloat(spacing), hasStandard: 1, hasText: 0)
    }
    let isFlexible = members.contains(where: \.isFlexible)
    let distances = Set(
      members.indices.flatMap { later in
        Self.possiblyAdjacent(to: later, in: members).flatMap { earlier in
          let pairs = members[earlier].trailing.possibleEdges.flatMap { trailing in
            members[later].leading.possibleEdges.map { leading in (trailing, leading) }
          }
          return pairs.map { trailing, leading in
            spacing ?? trailing.distance(to: leading, along: axis, displayScale: displayScale)
          }
        }
      })
    // A negative spacing stays one overlap in `spacedBy`: a gap box cannot be negative, and the
    // CMP player clamps negative padding to 0 (`RcComposePlayer.kt:3929`).
    // A distribution that shares the leftover room adds `spacedBy` on top of each share.
    let spacedByMisplacesGaps = distances.count > 1 || (sharesLeftoverRoom && distances != [0])
    guard isFlexible || spacedByMisplacesGaps, (spacing ?? 0) >= 0 else {
      self = .spacedBy(distances.first ?? 0)
      return
    }

    // Each gap is the distance from the last member shown before it; none before the first.
    var lastShown = RemoteTrailingDistances.none
    var gaps: [RemoteFloat] = []
    for member in members {
      gaps.append(
        try lastShown.distance(
          to: leading(member), along: axis, displayScale: displayScale, declare: declare))
      let own = try trailing(member)
      lastShown =
        try member.visibleIf.map { condition throws(RemoteEncodingError) in
          try own.shown(if: condition, else: lastShown, declare: declare)
        } ?? own
    }
    self = .perMember(RemoteMemberGaps(lengths: gaps, asBoxes: isFlexible, axis: axis))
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
}

/// The gap before each member of a stack whose gaps `spacedBy` cannot hold.
struct RemoteMemberGaps {
  /// The gap before each member, in points; the first member's is 0.
  let lengths: [RemoteFloat]
  /// Whether each gap is a box before its member rather than its padding: weights share only the
  /// room left after fixed children (`ColumnLayout.java:343-348`), and padding sits inside a share.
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
