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
    let isFlexible = members.contains { $0.isFlexible && $0.participates != false }
    let common =
      spacing
      ?? (isFlexible
        ? nil
        : Self.commonGap(
          in: members, along: axis, displayScale: displayScale))
    // A negative spacing stays one overlap in `spacedBy`: a gap box cannot be negative, and the
    // CMP player clamps negative padding to 0 (`RcComposePlayer.kt:3929`).
    // A distribution that shares the leftover room adds `spacedBy` on top of each share.
    if let common, common < 0 || (!isFlexible && (!sharesLeftoverRoom || common == 0)) {
      self = .spacedBy(common)
      return
    }

    // Each gap is the distance from the last member shown before it; none before the first.
    var lastShown = RemoteTrailingDistances.none
    var gaps: [RemoteFloat] = []
    for member in members {
      let condition = member.participates
      if condition == false {
        gaps.append(0)
        continue
      }
      gaps.append(
        try lastShown.distance(
          to: leading(member), along: axis, displayScale: displayScale, declare: declare))
      let own = try trailing(member)
      lastShown =
        try condition.map { condition throws(RemoteEncodingError) in
          try own.shown(if: condition, else: lastShown, declare: declare)
        } ?? own
    }
    // Without a participating weight, a gap box would get its own share of the leftover room.
    let boxesWhile =
      sharesLeftoverRoom && isFlexible
      ? (anyParticipating(members.filter(\.isFlexible)) ?? true) : RemoteBool(isFlexible)
    self = .perMember(RemoteMemberGaps(lengths: gaps, boxesWhile: boxesWhile, axis: axis))
  }

  /// The common distance of every possible adjacent pair, or `nil` if distances differ. At
  /// each step the previous member could be any one since the last unconditional member.
  private static func commonGap(
    in members: [RemoteStackMember], along axis: RemoteAxis, displayScale: Double
  ) -> Double? {
    var previous: [TrailingKinds: (minimum: Double, maximum: Double)] = [:]
    var common: Double?
    for member in members {
      let condition = member.participates
      if condition == false { continue }
      if !previous.isEmpty {
        for edge in member.leading.possibleEdges {
          let leading = RemoteLeadingDistances(edge, along: axis, displayScale: displayScale)
          for (kinds, toStandard) in previous {
            let toText = kinds.distance(toTextIn: leading)
            let minimalDistance = max(toText, leading.hasStandard ? toStandard.minimum : 0)
            let maximalDistance = max(toText, leading.hasStandard ? toStandard.maximum : 0)
            guard minimalDistance == maximalDistance,
              common == nil || common == minimalDistance
            else { return nil }
            common = minimalDistance
          }
        }
      }
      if condition == nil { previous.removeAll(keepingCapacity: true) }
      for edge in member.trailing.possibleEdges {
        let kinds = TrailingKinds(edge)
        let distance = edge.distance(to: .standard, along: axis, displayScale: displayScale)
        let range = previous[kinds] ?? (distance, distance)
        previous[kinds] = (min(distance, range.minimum), max(distance, range.maximum))
      }
    }
    return common ?? 0
  }

  /// Four possible trailing-edge kinds suffice for a common gap. Within each kind, distances to
  /// leading text are equal, so only the smallest and largest distances to a standard view matter.
  private struct TrailingKinds: Hashable {
    let hasStandard: Bool
    let hasText: Bool

    init(_ edge: RemoteEdgeSpacing) {
      hasStandard = edge.kinds.contains(.standard)
      hasText = edge.kinds.contains { $0 != .standard }
    }

    func distance(toTextIn leading: RemoteLeadingDistances) -> Double {
      max(hasStandard ? leading.fromStandardToText : 0, hasText ? leading.fromTextToText : 0)
    }
  }
}

/// The gap before each member of a stack whose gaps `spacedBy` cannot hold.
struct RemoteMemberGaps {
  /// The gap before each member, in points; the first member's is 0.
  let lengths: [RemoteFloat]
  /// When gaps sit in boxes before their members. A box reserves space before weights divide it
  /// (`ColumnLayout.java:343-348`). Padding sits inside the member's share.
  let boxesWhile: RemoteBool
  let axis: RemoteAxis

  /// The modifiers that give a member `length` along the axis, in front of it.
  func modifier(for length: RemoteFloat, asBox: Bool) -> RemoteModifierElement {
    if asBox {
      return axis == .horizontal
        ? .frame(width: .exact(length), height: .exact(0))
        : .frame(width: .exact(0), height: .exact(length))
    }
    return .padding(
      axis == .horizontal ? RemoteEdgeInsets(leading: length) : RemoteEdgeInsets(top: length))
  }
}
