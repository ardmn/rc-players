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
    for kind in edges.flatMap(\.kinds) where !kinds.contains(kind) { kinds.append(kind) }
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
    leading.kinds.reduce(RemoteFloat(0)) { distance, kind in
      func from(_ trailing: RemoteEdgeSpacing.Kind) -> RemoteFloat {
        RemoteFloat(
          RemoteTextSpacing.distance(
            from: trailing, to: kind, along: axis, displayScale: displayScale))
      }
      // The gap above text depends only on whether the view above is text, not on its size.
      let toKind: RemoteFloat =
        switch kind {
        case .standard: toStandard
        case .text: .max(hasStandard * from(.standard), hasText * from(kind))
        }
      return RemoteFloat.max(distance, toKind)
    }
  }

  /// This edge while `condition` holds and `other` while it does not, each changed distance
  /// declared once.
  func shown(
    if condition: RemoteBool, else other: RemoteTrailingDistances,
    declare: (RemoteFloat) throws(RemoteEncodingError) -> RemoteFloat
  ) throws(RemoteEncodingError) -> RemoteTrailingDistances {
    let shown = RemoteFloat(node: .integerView(condition.int.node))
    func choose(_ own: RemoteFloat, _ hidden: RemoteFloat) throws(RemoteEncodingError)
      -> RemoteFloat
    {
      guard own.constant == nil || own.constant != hidden.constant else { return own }

      return try declare(hidden + shown * (own - hidden))
    }
    return RemoteTrailingDistances(
      toStandard: try choose(toStandard, other.toStandard),
      hasStandard: try choose(hasStandard, other.hasStandard),
      hasText: try choose(hasText, other.hasText))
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
