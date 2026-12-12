import RcWireOperations

/// How a stack writes the space between its members, chosen once from its members.
enum RemoteStackGaps {
  /// One gap the layout's `spacedBy` puts between every pair of members shown: AndroidX skips a
  /// gone member before its gap (`ColumnLayout.java:473-474`), as SwiftUI drops an `if`'s gaps.
  case spacedBy(Double)
  /// Gaps that differ by pair, sit beside a flexible member, or beside shared leftover room.
  case perMember(RemoteMemberGaps)

  /// - Parameter declare: Writes a gap's length as its own float and returns a reference to it,
  ///   so a gap after a run of conditional members stays a few terms long.
  init(
    members: [RemoteStackMember], spacing: Double?, sharesLeftoverRoom: Bool, axis: RemoteAxis,
    displayScale: Double,
    declare: @escaping (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) {
    if let spacing, !spacing.isFinite { throw .nonFiniteValue }

    let isFlexible = members.contains(where: \.isFlexible)
    var lengths = RemoteGapsFromLastShown(members: members, declare: declare) { earlier, leading in
      spacing
        ?? members[earlier].trailing.distance(
          to: leading, along: axis, displayScale: displayScale)
    }
    let distances = Set(
      members.indices.flatMap { later in
        lengths.possiblyAdjacent(to: later).map { earlier in
          lengths.distance(earlier, members[later].leading)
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

    var gaps: [RemoteFloat] = []
    for later in members.indices {
      gaps.append(try lengths.length(after: later - 1, to: members[later].leading))
    }
    self = .perMember(RemoteMemberGaps(lengths: gaps, asBoxes: isFlexible, axis: axis))
  }
}

/// The distance from the last member shown up to some point of a stack to a member with a given
/// leading edge, or 0 when none is shown: `shown ? distance : the same after the member before`.
/// Each conditional member's length is one float of a few terms that refers to the one before.
struct RemoteGapsFromLastShown {
  private struct Key: Hashable {
    let earlier: Int
    let leading: RemoteEdgeSpacing
  }

  let members: [RemoteStackMember]
  let declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  /// The distance from member `earlier`'s trailing edge to `leading`.
  let distance: (_ earlier: Int, _ leading: RemoteEdgeSpacing) -> Double
  private var lengths: [Key: RemoteFloat] = [:]

  init(
    members: [RemoteStackMember],
    declare: @escaping (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat,
    distance: @escaping (_ earlier: Int, _ leading: RemoteEdgeSpacing) -> Double
  ) {
    self.members = members
    self.declare = declare
    self.distance = distance
  }

  /// The members before `later` that can be the last one shown before it: the one before it,
  /// and further back past every member the player may hide.
  func possiblyAdjacent(to later: Int) -> [Int] {
    var earlier: [Int] = []
    for index in stride(from: later - 1, through: 0, by: -1) {
      earlier.append(index)
      if members[index].visibleIf == nil { break }
    }
    return earlier
  }

  /// The distance to `leading` from the last member shown among the members up to `earlier`.
  mutating func length(after earlier: Int, to leading: RemoteEdgeSpacing)
    throws(RemoteEncodingError) -> RemoteFloat
  {
    guard earlier >= 0 else { return 0 }

    let key = Key(earlier: earlier, leading: leading)
    if let known = lengths[key] { return known }
    let lengthIfShown = RemoteFloat(distance(earlier, leading))
    var length = lengthIfShown
    if let condition = members[earlier].visibleIf {
      let lengthIfHidden = try self.length(after: earlier - 1, to: leading)
      length =
        lengthIfHidden.constant == lengthIfShown.constant && lengthIfShown.constant != nil
        ? lengthIfShown
        : try declare(lengthIfHidden + Self.shown(condition) * (lengthIfShown - lengthIfHidden))
    }
    lengths[key] = length
    return length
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
