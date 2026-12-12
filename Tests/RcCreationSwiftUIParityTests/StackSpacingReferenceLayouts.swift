#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import SwiftUI

  /// A subview's length along `axis` and across it.
  @available(iOS 16, macOS 13, *)
  private func lengths(of size: CGSize, along axis: Axis) -> (along: CGFloat, across: CGFloat) {
    axis == .horizontal ? (size.width, size.height) : (size.height, size.width)
  }

  /// A size from its length along `axis` and across it.
  @available(iOS 16, macOS 13, *)
  private func size(along: CGFloat, across: CGFloat, axis: Axis) -> CGSize {
    axis == .horizontal
      ? CGSize(width: along, height: across) : CGSize(width: across, height: along)
  }

  /// The gap SwiftUI's stacks put between each adjacent pair: `spacing` when given, else
  /// `LayoutSubview.spacing.distance(to:along:)`, SwiftUI's own default for that pair.
  @available(iOS 16, macOS 13, *)
  private func pairGaps(_ subviews: LayoutSubviews, spacing: CGFloat?, axis: Axis) -> [CGFloat] {
    zip(subviews, subviews.dropFirst()).map { previous, next in
      spacing ?? previous.spacing.distance(to: next.spacing, along: axis)
    }
  }

  /// Places `subviews` one after another along `axis` from `start`, each `gaps[i]` after the one
  /// before it, centred across `bounds`.
  @available(iOS 16, macOS 13, *)
  private func place(
    _ subviews: LayoutSubviews, lengths alongLengths: [CGFloat], gaps: [CGFloat], axis: Axis,
    in bounds: CGRect
  ) {
    let across = axis == .horizontal ? bounds.height : bounds.width
    var position = axis == .horizontal ? bounds.minX : bounds.minY
    for (index, subview) in subviews.enumerated() {
      let proposal = ProposedViewSize(size(along: alongLengths[index], across: across, axis: axis))
      let fitted = lengths(of: subview.sizeThatFits(proposal), along: axis)
      let point =
        axis == .horizontal
        ? CGPoint(x: position, y: bounds.midY - fitted.across / 2)
        : CGPoint(x: bounds.midX - fitted.across / 2, y: position)
      subview.place(at: point, anchor: .topLeading, proposal: proposal)
      position += alongLengths[index] + (index < gaps.count ? gaps[index] : 0)
    }
  }

  /// The SwiftUI layout of a stack whose flexible members take unequal shares, which SwiftUI's own
  /// stacks cannot express: each fixed member gets its ideal length, each pair SwiftUI's gap, and
  /// the room left goes to the members with a ``FlexWeightKey`` in proportion to it, as
  /// `flexWeight` shares it. `WeightedReferenceStack` with equal weights is held to `HStack`.
  @available(iOS 16, macOS 13, *)
  struct WeightedReferenceStack: Layout {
    let axis: Axis
    let spacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let proposed = lengths(of: proposal.replacingUnspecifiedDimensions(), along: axis)
      let across = subviews.map { lengths(of: $0.sizeThatFits(.unspecified), along: axis).across }
      return size(along: proposed.along, across: across.max() ?? 0, axis: axis)
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
      let gaps = pairGaps(subviews, spacing: spacing, axis: axis)
      let weights = subviews.map { $0[FlexWeightKey.self] }
      let fixedLengths = zip(subviews, weights).map { subview, weight in
        weight > 0 ? 0 : lengths(of: subview.sizeThatFits(.unspecified), along: axis).along
      }
      let boundsLength = axis == .horizontal ? bounds.width : bounds.height
      let room = boundsLength - fixedLengths.reduce(0, +) - gaps.reduce(0, +)
      let totalWeight = CGFloat(weights.reduce(0, +))
      let memberLengths = zip(fixedLengths, weights).map { fixed, weight in
        weight > 0 ? max(0, room) * CGFloat(weight) / totalWeight : fixed
      }
      place(subviews, lengths: memberLengths, gaps: gaps, axis: axis, in: bounds)
    }
  }

  /// The SwiftUI meaning of a space-between stack, which SwiftUI has no stack for: the first member
  /// at the start, the last at the end, and between each pair SwiftUI's gap for it plus an equal
  /// share of the room left, as if a `Spacer(minLength: 0)` sat in every gap without taking it away.
  @available(iOS 16, macOS 13, *)
  struct SpaceBetweenReferenceStack: Layout {
    let axis: Axis
    let spacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let proposed = lengths(of: proposal.replacingUnspecifiedDimensions(), along: axis)
      let across = subviews.map { lengths(of: $0.sizeThatFits(.unspecified), along: axis).across }
      return size(along: proposed.along, across: across.max() ?? 0, axis: axis)
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
      let gaps = pairGaps(subviews, spacing: spacing, axis: axis)
      let memberLengths = subviews.map {
        lengths(of: $0.sizeThatFits(.unspecified), along: axis).along
      }
      let boundsLength = axis == .horizontal ? bounds.width : bounds.height
      let room = boundsLength - memberLengths.reduce(0, +) - gaps.reduce(0, +)
      guard gaps.count > 0 else {
        let centred = bounds.insetBy(
          dx: axis == .horizontal ? room / 2 : 0, dy: axis == .vertical ? room / 2 : 0)
        place(subviews, lengths: memberLengths, gaps: [], axis: axis, in: centred)
        return
      }

      let share = max(0, room) / CGFloat(gaps.count)
      place(
        subviews, lengths: memberLengths, gaps: gaps.map { $0 + share }, axis: axis, in: bounds)
    }
  }
#endif
