/// The lengths SwiftUI uses when a stack or spacer leaves them to the system, in points, as
/// `LayoutSubview.spacing.distance(to:along:)` and rendered sizes report them on iOS.
enum RemoteLayoutMetrics {
  /// The automatic spacing between two adjacent stack members that are not text one above another.
  static let standardSpacing = 8.0
  /// A `Spacer()`'s minimum length along its stack when `minLength` is `nil`.
  static let spacerMinLength = 8.0
}

/// The spacing one edge of a stack member asks for, as SwiftUI's `ViewSpacing`: the kinds of view
/// on that edge, all of them when several views share it, and none for a spacer.
struct RemoteEdgeSpacing: Hashable {
  enum Kind: Hashable {
    case standard
    /// Text whose font is `points` at the default text size, with its style's line leading,
    /// which sets the gap above it under another text line.
    case text(points: Double, lineLeading: Double)
  }

  let kinds: [Kind]

  static let spacer = RemoteEdgeSpacing(kinds: [])
  static let standard = RemoteEdgeSpacing(kinds: [.standard])

  /// SwiftUI's `ViewSpacing.formUnion`: the edge of several views facing the same neighbour.
  static func union(_ edges: [RemoteEdgeSpacing]) -> RemoteEdgeSpacing {
    var kinds: [Kind] = []
    var seen: Set<Kind> = []
    for edge in edges {
      for kind in edge.kinds where seen.insert(kind).inserted { kinds.append(kind) }
    }
    return RemoteEdgeSpacing(kinds: kinds)
  }

  /// SwiftUI's `ViewSpacing.distance(to:along:)` from this trailing edge to `next`'s leading edge
  /// on a display of `displayScale` pixels per point: the most any pair of their kinds asks for,
  /// and 0 beside a spacer.
  func distance(to next: RemoteEdgeSpacing, along axis: RemoteAxis, displayScale: Double)
    -> Double
  {
    let distances = kinds.flatMap { kind in
      next.kinds.map { nextKind in
        RemoteTextSpacing.distance(
          from: kind, to: nextKind, along: axis, displayScale: displayScale)
      }
    }
    return distances.max() ?? 0
  }
}

/// The requests of a fixed leading edge. The gap above any text on the edge is set by the text
/// below it and whether the trailing edge includes text, a standard view or both.
struct RemoteLeadingDistances {
  var hasStandard = false
  var fromStandardToText = 0.0
  var fromTextToText = 0.0

  init(_ edge: RemoteEdgeSpacing, along axis: RemoteAxis, displayScale: Double) {
    for kind in edge.kinds {
      if kind == .standard {
        hasStandard = true
      } else {
        fromStandardToText = max(
          fromStandardToText,
          RemoteTextSpacing.distance(
            from: .standard, to: kind, along: axis, displayScale: displayScale))
        fromTextToText = max(
          fromTextToText,
          RemoteTextSpacing.distance(from: kind, to: kind, along: axis, displayScale: displayScale))
      }
    }
  }
}

/// One edge of a stack member: fixed, or set at play time by which members of a stack nested in
/// it the player shows, as SwiftUI spaces a stack from its shown subviews.
indirect enum RemoteMemberEdge: Sendable {
  case fixed(RemoteEdgeSpacing)
  /// The edge of the first of `edges` shown, or a spacer's when none is: a stack's edge along its
  /// axis.
  case firstShown([RemoteShownEdge])
  /// The edges shown, together: a stack's edge across its axis. `canBeEmpty` is false for the
  /// edge of a member hidden whenever all of `edges` are.
  case union([RemoteShownEdge], canBeEmpty: Bool)
  /// A standard edge while a live inset is nonzero, otherwise the enclosed edge.
  case padded(RemoteFloat, edge: RemoteMemberEdge)

  static let standard = fixed(.standard)
  static let spacer = fixed(.spacer)

  func padded(by inset: RemoteFloat) -> RemoteMemberEdge {
    if let size = inset.constant { return size == 0 ? self : .standard }
    if case .fixed(let edge) = self, edge == .standard { return self }
    return .padded(inset, edge: self)
  }

  static func paddingChoice(
    _ inset: RemoteFloat, edge: RemoteMemberEdge,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteMemberEdge {
    // The author's inset expression can already use the full float word budget.
    let amount = try declare(inset)
    let nonzero = RemoteBool(int: RemoteInt(truncating: amount.magnitude.sign()))
    return .firstShown([
      RemoteShownEdge(condition: nonzero, edge: .standard),
      RemoteShownEdge(condition: nil, edge: edge),
    ])
  }

  /// The edge of the first of `edges` the player shows, fixed when no condition can change it.
  static func first(of edges: [RemoteShownEdge]) -> RemoteMemberEdge {
    let alwaysShown = edges.firstIndex { $0.condition == nil }
    let candidates = alwaysShown.map { Array(edges[...$0]) } ?? edges
    if candidates.count == 1, alwaysShown != nil { return candidates[0].edge }
    return candidates.isEmpty ? .spacer : .firstShown(candidates)
  }

  /// The edges of `edges` the player shows, together; fixed when no condition can change them.
  static func joined(_ edges: [RemoteShownEdge], canBeEmpty: Bool = true) -> RemoteMemberEdge {
    let fixedEdges = edges.compactMap { shownEdge -> RemoteEdgeSpacing? in
      guard shownEdge.condition == nil, case .fixed(let edge) = shownEdge.edge else { return nil }
      return edge
    }
    return fixedEdges.count == edges.count
      ? .fixed(.union(fixedEdges)) : .union(edges, canBeEmpty: canBeEmpty)
  }

  /// Every edge the player can give this one: enough to tell whether its distances can differ.
  var possibleEdges: [RemoteEdgeSpacing] {
    var result: [RemoteEdgeSpacing] = []
    listPossibleEdges(in: &result)
    return result
  }

  private func listPossibleEdges(in result: inout [RemoteEdgeSpacing]) {
    switch self {
    case .fixed(let edge):
      result.append(edge)
    case .firstShown(let edges):
      for shown in edges { shown.edge.listPossibleEdges(in: &result) }
      if edges.last?.condition != nil { result.append(.spacer) }
    case .union(let edges, let canBeEmpty):
      for shown in edges { shown.edge.listPossibleEdges(in: &result) }
      if canBeEmpty && edges.allSatisfy({ $0.condition != nil }) { result.append(.spacer) }
    case .padded(_, let edge):
      result.append(.standard)
      edge.listPossibleEdges(in: &result)
    }
  }

  /// What this edge asks of the member after it along `axis`, each play-time choice declared.
  func trailingDistances(
    along axis: RemoteAxis, displayScale: Double,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteTrailingDistances {
    func distances(_ shownEdge: RemoteShownEdge, else hidden: RemoteTrailingDistances)
      throws(RemoteEncodingError) -> RemoteTrailingDistances
    {
      let own = try shownEdge.edge.trailingDistances(
        along: axis, displayScale: displayScale, declare: declare)
      guard let condition = shownEdge.condition else { return own }

      return try own.shown(if: condition, else: hidden, declare: declare)
    }
    switch self {
    case .fixed(let edge):
      return RemoteTrailingDistances(edge, along: axis, displayScale: displayScale)
    case .firstShown(let edges):
      var last = RemoteTrailingDistances.none
      for shownEdge in edges.reversed() { last = try distances(shownEdge, else: last) }
      return last
    case .union(let edges, _):
      var joined = RemoteTrailingDistances.none
      for shownEdge in edges {
        joined = try joined.joined(with: distances(shownEdge, else: .none), declare: declare)
      }
      return joined
    case .padded(let inset, let edge):
      let choice = try Self.paddingChoice(inset, edge: edge, declare: declare)
      return try choice.trailingDistances(along: axis, displayScale: displayScale, declare: declare)
    }
  }
}

/// A member's edge and the play-time condition it is shown under, `nil` when always.
struct RemoteShownEdge: Sendable {
  let condition: RemoteBool?
  let edge: RemoteMemberEdge
}

/// What a trailing edge asks of the member after it: enough to space any leading edge from it,
/// so the last of several members the player may hide is carried as three floats.
struct RemoteTrailingDistances {
  /// The distance to a standard leading edge.
  let toStandard: RemoteFloat
  /// 1 while the edge holds a standard view, 0 otherwise.
  let hasStandard: RemoteFloat
  /// 1 while the edge holds text, 0 otherwise.
  let hasText: RemoteFloat

  /// No edge: no member shown yet, or a spacer, which asks for no spacing.
  static let none = RemoteTrailingDistances(toStandard: 0, hasStandard: 0, hasText: 0)

  init(toStandard: RemoteFloat, hasStandard: RemoteFloat, hasText: RemoteFloat) {
    self.toStandard = toStandard
    self.hasStandard = hasStandard
    self.hasText = hasText
  }

  /// What `edge` asks of the member after it along `axis`.
  init(_ edge: RemoteEdgeSpacing, along axis: RemoteAxis, displayScale: Double) {
    let isText = { (kind: RemoteEdgeSpacing.Kind) in
      if case .text = kind { return true }
      return false
    }
    toStandard = RemoteFloat(
      edge.distance(to: .standard, along: axis, displayScale: displayScale))
    hasStandard = edge.kinds.contains(.standard) ? 1 : 0
    hasText = edge.kinds.contains(where: isText) ? 1 : 0
  }

  /// The distance from this edge to `leading` along `axis`: the most any of `leading`'s kinds
  /// asks for, as ``RemoteEdgeSpacing/distance(to:along:displayScale:)``.
  func distance(to leading: RemoteEdgeSpacing, along axis: RemoteAxis, displayScale: Double)
    -> RemoteFloat
  {
    let requests = RemoteLeadingDistances(leading, along: axis, displayScale: displayScale)
    var distance = requests.hasStandard ? toStandard : 0
    if requests.fromStandardToText != 0 {
      distance = .max(distance, hasStandard * RemoteFloat(requests.fromStandardToText))
    }
    if requests.fromTextToText != 0 {
      distance = .max(distance, hasText * RemoteFloat(requests.fromTextToText))
    }
    return distance
  }

  /// The distance from this edge to `leading`, which may change at play time, each choice
  /// declared.
  func distance(
    to leading: RemoteMemberEdge, along axis: RemoteAxis, displayScale: Double,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteFloat {
    func distanceIfShown(_ shownEdge: RemoteShownEdge) throws(RemoteEncodingError) -> RemoteFloat {
      try distance(to: shownEdge.edge, along: axis, displayScale: displayScale, declare: declare)
    }
    switch leading {
    case .fixed(let edge):
      return distance(to: edge, along: axis, displayScale: displayScale)
    case .firstShown(let edges):
      var first = RemoteFloat(0)
      for shownEdge in edges.reversed() {
        let own = try distanceIfShown(shownEdge)
        first =
          try shownEdge.condition.map { condition throws(RemoteEncodingError) in
            try Self.choose(own, while: condition, else: first, declare: declare)
          } ?? own
      }
      return first
    case .union(let edges, _):
      var most = RemoteFloat(0)
      for shownEdge in edges {
        let own = try distanceIfShown(shownEdge)
        let shown =
          try shownEdge.condition.map { condition throws(RemoteEncodingError) in
            try Self.choose(own, while: condition, else: 0, declare: declare)
          } ?? own
        most = try Self.maximum(most, shown, declare: declare)
      }
      return most
    case .padded(let inset, let edge):
      let choice = try RemoteMemberEdge.paddingChoice(inset, edge: edge, declare: declare)
      return try distance(to: choice, along: axis, displayScale: displayScale, declare: declare)
    }
  }

  /// This edge beside `other`, as one edge: the most each distance asks for.
  func joined(
    with other: RemoteTrailingDistances,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteTrailingDistances {
    RemoteTrailingDistances(
      toStandard: try Self.maximum(toStandard, other.toStandard, declare: declare),
      hasStandard: try Self.maximum(hasStandard, other.hasStandard, declare: declare),
      hasText: try Self.maximum(hasText, other.hasText, declare: declare))
  }

  /// Combines nonnegative distances without growing one expression across a whole union.
  private static func maximum(
    _ lhs: RemoteFloat, _ rhs: RemoteFloat,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteFloat {
    if lhs.constant == 0 { return rhs }
    if rhs.constant == 0 || lhs == rhs { return lhs }
    let result = RemoteFloat.max(lhs, rhs)
    return result.constant == nil ? try declare(result) : result
  }

  /// This edge while `condition` holds and `other` while it does not, each changed distance
  /// declared once.
  func shown(
    if condition: RemoteBool, else other: RemoteTrailingDistances,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteTrailingDistances {
    RemoteTrailingDistances(
      toStandard: try Self.choose(
        toStandard, while: condition, else: other.toStandard, declare: declare),
      hasStandard: try Self.choose(
        hasStandard, while: condition, else: other.hasStandard, declare: declare),
      hasText: try Self.choose(hasText, while: condition, else: other.hasText, declare: declare))
  }

  /// `shown` while `condition` holds and `hidden` while it does not, declared when it can change.
  private static func choose(
    _ shown: RemoteFloat, while condition: RemoteBool, else hidden: RemoteFloat,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteFloat {
    if shown == hidden || condition == true { return shown }
    if condition == false { return hidden }

    let holds = RemoteFloat(node: .integerView(condition.int.node))
    let fallback: RemoteFloat
    switch hidden.node {
    case .unary, .binary: fallback = try declare(hidden)
    default: fallback = hidden
    }
    return try declare(fallback + holds * (shown - fallback))
  }
}

/// SwiftUI's automatic distance between two kinds of stack-member edge on iOS 27.2 at the default
/// text size and display scales 1 to 3, as `SwiftUIMetricsProbeTests` measures it.
enum RemoteTextSpacing {
  /// San Francisco's font units per em.
  private static let unitsPerEm = 2048.0
  /// San Francisco's ascender, descender and cap height per point of font size.
  static let ascender = 1950 / unitsPerEm
  static let descender = 494 / unitsPerEm
  static let capHeight = 1443 / unitsPerEm

  /// Each text style's line leading, by its size in points at the default text size:
  /// `UIFont.preferredFont(forTextStyle:).leading` on iOS 27.2. A fixed size has none.
  static let styleLeading: [Double: Double] = [
    11: -0.127, 12: 1.6797, 13: 2.4863, 15: 2.0996, 16: 1.9062, 17: 1.7129, 20: 1.1328,
    22: 1.7461, 28: 0.5859, 34: 0.4258,
  ]

  static func distance(
    from trailing: RemoteEdgeSpacing.Kind, to leading: RemoteEdgeSpacing.Kind,
    along axis: RemoteAxis, displayScale: Double
  ) -> Double {
    guard axis == .vertical else { return RemoteLayoutMetrics.standardSpacing }

    func roundedUpToPixels(_ length: Double) -> Double {
      (length * displayScale).rounded(.up) / displayScale
    }
    // The room SwiftUI adds beside a text line: a tenth of its line height, in whole pixels.
    func margin(_ points: Double) -> Double {
      roundedUpToPixels((ascender + descender) * points / 10)
    }
    switch (trailing, leading) {
    case (.standard, .standard): return RemoteLayoutMetrics.standardSpacing
    case (.standard, .text(let points, _)): return descender * points + margin(points)
    case (.text(let points, _), .standard):
      return (ascender + descender - capHeight) * points + margin(points)
    // The line below sets the gap, whatever the size of the text above.
    case (.text, .text(_, let lineLeading)): return max(roundedUpToPixels(lineLeading), 0)
    }
  }
}
