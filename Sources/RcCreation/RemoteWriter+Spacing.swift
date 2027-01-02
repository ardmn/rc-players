import RcWireOperations

extension RemoteWriter {
  /// A spacer: flexible space along the enclosing stack, at least `minLength` points, or a fixed
  /// gap.
  func writeSpacer(length: RemoteFloat?, minLength: Double) throws(RemoteEncodingError) {
    guard minLength >= 0, minLength.isFinite else { throw .invalidSpacerMinLength(minLength) }

    // A box around a spacer would not carry its share of the stack.
    let saved = pendingModifiers
    defer { pendingModifiers = saved }
    pendingModifiers = saved.map { modifier in
      guard case .frame(let width, let height, _, _) = modifier else { return modifier }
      return .frame(width: width, height: height)
    }
    let axisIsWidth = Self.stackAxisIsWidth(parents.last?.kind)
    var modifiers: [RemoteModifierElement]
    switch (axisIsWidth, length) {
    case (true?, let length?): modifiers = [.frame(width: .exact(length), height: nil)]
    case (false?, let length?): modifiers = [.frame(width: nil, height: .exact(length))]
    case (nil, let length?): modifiers = [.frame(width: .exact(length), height: .exact(length))]
    // A weight, not a frame, which would space it as the author's own frame does.
    case (_, nil): modifiers = [.flexWeight(1)]
    }
    if length == nil {
      // The minimum follows the nearest stack, as SwiftUI's `if` and modifiers add no view.
      let nearestStackAxisIsWidth = Self.stackAxisIsWidth(
        parents.last { $0.kind != .wrapper }?.kind)
      // In a box inside a stack the spacer shares nothing with the stack's other children.
      let flexibleMembersInStack =
        if nearestStackAxisIsWidth == nil { 1 } else { stackFlexibleMembers.last ?? 1 }
      let exactFrame = pendingFrameAxes { length in
        if case .exact = length { true } else { false }
      }
      let minimum = Self.spacerMinimum(
        minLength: minLength, nearestStackAxisIsWidth: nearestStackAxisIsWidth,
        flexibleMembersInStack: flexibleMembersInStack, exactFrame: exactFrame,
        weightedBoxPadding: axisIsWidth.map(weightedSpacerBoxPadding) ?? 0)
      if minimum.width != nil || minimum.height != nil {
        modifiers.append(.minimumSize(width: minimum.width, height: minimum.height))
      }
    }
    try withModifiers(modifiers) { () throws(RemoteEncodingError) in
      try writeBox(kind: .spacer)
    }
  }

  /// A flexible spacer's minimum per axis, in points (`nil`: none). Only a stack's sole flexible
  /// member gets one, padding included: AndroidX View raises a weighted child to it without
  /// shrinking the others, measuring its whole box (`RowLayout.java:404-417` at eea249910d72).
  ///
  /// - Parameters:
  ///   - minLength: The spacer's least length, in points.
  ///   - nearestStackAxisIsWidth: Whether the nearest enclosing stack is a row; `nil` outside one.
  ///   - flexibleMembersInStack: How many children share that stack's leftover space.
  ///   - exactFrame: The axes an exact frame on the spacer fixes.
  ///   - weightedBoxPadding: The constant padding, in points, inside a weighted spacer's box along
  ///     its stack.
  static func spacerMinimum(
    minLength: Double, nearestStackAxisIsWidth: Bool?, flexibleMembersInStack: Int,
    exactFrame: (width: Bool, height: Bool), weightedBoxPadding: Double
  ) -> (width: Double?, height: Double?) {
    guard minLength > 0, flexibleMembersInStack <= 1 else { return (nil, nil) }

    let length = minLength + weightedBoxPadding
    let holdsOnWidth = nearestStackAxisIsWidth != false && !exactFrame.width
    let holdsOnHeight = nearestStackAxisIsWidth != true && !exactFrame.height
    return (width: holdsOnWidth ? length : nil, height: holdsOnHeight ? length : nil)
  }

  /// The constant padding, in points, that a spacer weighted along a row (`axisIsWidth`) or a
  /// column has inside its box on that axis: the caller's padding and the row's gap. A padding
  /// computed at play time adds nothing.
  private func weightedSpacerBoxPadding(axisIsWidth: Bool) -> Double {
    let rowGap = pendingRowGap.map { Double($0 / displayScale) } ?? 0
    return pendingModifiers.reduce(rowGap) { padding, modifier in
      guard case .padding(let insets) = modifier else { return padding }

      let edges = axisIsWidth ? [insets.leading, insets.trailing] : [insets.top, insets.bottom]
      return edges.compactMap(\.constant).reduce(padding) { sum, edge in sum + Double(edge) }
    }
  }

  /// Whether a stack of `kind` runs along the width: `nil` for anything but a row or column.
  static func stackAxisIsWidth(_ kind: ParentKind?) -> Bool? {
    switch kind {
    case .horizontalStack?: true
    case .verticalStack?: false
    default: nil
    }
  }
}
