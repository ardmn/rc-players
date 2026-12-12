import RcWireOperations

/// How a stack writes the space between its members, chosen once from its members.
enum RemoteStackGaps {
  /// One gap the layout's `spacedBy` puts between every pair of members shown: AndroidX skips a
  /// gone member before its gap (`ColumnLayout.java:473-474`), as SwiftUI drops an `if`'s gaps.
  case spacedBy(Double)
  /// Gaps that differ by pair, sit beside a flexible member, or beside shared leftover room.
  case perMember(RemoteMemberGaps)

  init(
    members: [RemoteStackMember], spacing: Double?, sharesLeftoverRoom: Bool, axis: RemoteAxis,
    displayScale: Double
  ) throws(RemoteEncodingError) {
    if let spacing, !spacing.isFinite { throw .nonFiniteValue }

    func distance(_ earlier: Int, _ later: Int) -> Double {
      spacing
        ?? members[earlier].trailing.distance(
          to: members[later].leading, along: axis, displayScale: displayScale)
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
