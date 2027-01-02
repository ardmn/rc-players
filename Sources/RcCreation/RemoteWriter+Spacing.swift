extension RemoteWriter {
  /// The theme's `stackSpacing`, refused where it is a number that no gap can have.
  func stackSpacing() throws(RemoteEncodingError) -> RemoteFloat {
    let spacing = environment.nearestMetricsOwner.metrics.stackSpacing
    if let points = spacing.constant, points < 0 || !points.isFinite {
      throw .invalidStackSpacing(Double(points))
    }
    return spacing
  }

  /// A spacer: flexible space along the enclosing stack, or a fixed gap.
  func writeSpacer(_ length: RemoteSpacer.Length) throws(RemoteEncodingError) {
    // A box around a spacer would not carry its share of the stack.
    let saved = pendingModifiers
    defer { pendingModifiers = saved }
    pendingModifiers = saved.map { modifier in
      guard case .frame(let width, let height, _, _) = modifier else { return modifier }
      return .frame(width: width, height: height)
    }
    let axisIsWidth = Self.stackAxisIsWidth(parents.last?.kind)
    let ownSize: RemoteModifierElement =
      switch (axisIsWidth, length) {
      case (true?, .fixed(let gap)): .frame(width: .exact(gap), height: nil)
      case (false?, .fixed(let gap)): .frame(width: nil, height: .exact(gap))
      case (nil, .fixed(let gap)): .frame(width: .exact(gap), height: .exact(gap))
      // A weight, not a frame, which would space it as the author's own frame does.
      case (_, .flexible): .flexWeight(1)
      }
    pendingModifiers.append(ownSize)
    if case .flexible(let authorsMinimum) = length {
      let minLength = try spacerMinLength(authorsMinimum)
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
        nearestStackAxisIsWidth: nearestStackAxisIsWidth,
        flexibleMembersInStack: flexibleMembersInStack, exactFrame: exactFrame,
        length: spacerBoxMinimum(minLength, axisIsWidth: axisIsWidth))
      if minimum.width != nil || minimum.height != nil {
        pendingModifiers.append(.minimumSize(width: minimum.width, height: minimum.height))
      }
    }
    try writeBox(kind: .spacer)
  }

  /// The least length the author gave a spacer, or else the theme's `stackSpacing`.
  private func spacerMinLength(_ authorsMinimum: Double?) throws(RemoteEncodingError)
    -> SpacerMinLength
  {
    guard let authorsMinimum else { return .init(try stackSpacing()) }
    guard authorsMinimum >= 0, authorsMinimum.isFinite else {
      throw .invalidSpacerMinLength(authorsMinimum)
    }
    return .points(authorsMinimum)
  }

  /// How long a flexible spacer is at least.
  private enum SpacerMinLength {
    case points(Double)
    /// A length of the theme that the host may change while the document plays.
    case variable(RemoteFloat)

    init(_ length: RemoteFloat) {
      self = length.constant.map { .points(Double($0)) } ?? .variable(length)
    }

    var withoutPadding: RemoteFloat? {
      switch self {
      case .points(let length): length == 0 ? nil : RemoteFloat(length)
      case .variable(let length): .max(0, length)
      }
    }
  }

  /// A flexible spacer's minimum per axis, in points (`nil`: none). Only a stack's sole flexible
  /// member gets one, padding included: AndroidX View raises a weighted child to it without
  /// shrinking the others, measuring its whole box (`RowLayout.java:404-417` at eea249910d72).
  ///
  /// - Parameters:
  ///   - nearestStackAxisIsWidth: Whether the nearest enclosing stack is a row; `nil` outside one.
  ///   - flexibleMembersInStack: How many children share that stack's leftover space.
  ///   - exactFrame: The axes an exact frame on the spacer fixes.
  ///   - length: The least length of the spacer's box, worked out only for a spacer that has one.
  static func spacerMinimum(
    nearestStackAxisIsWidth: Bool?, flexibleMembersInStack: Int,
    exactFrame: (width: Bool, height: Bool), length boxMinimum: @autoclosure () -> RemoteFloat?
  ) -> (width: RemoteFloat?, height: RemoteFloat?) {
    let holdsOnWidth = nearestStackAxisIsWidth != false && !exactFrame.width
    let holdsOnHeight = nearestStackAxisIsWidth != true && !exactFrame.height
    guard flexibleMembersInStack <= 1, holdsOnWidth || holdsOnHeight, let length = boxMinimum()
    else { return (nil, nil) }

    return (width: holdsOnWidth ? length : nil, height: holdsOnHeight ? length : nil)
  }

  /// The least length of a flexible spacer's box, in points, or nil for none. Along a row
  /// (`axisIsWidth`) or a column the caller's paddings and the row's gap are inside the box.
  ///
  /// As in SwiftUI a negative padding takes no more than what it is around, so the box is at least
  /// the sum of its outer paddings down to any of them.
  private func spacerBoxMinimum(_ minLength: SpacerMinLength, axisIsWidth: Bool?) -> RemoteFloat? {
    guard let axisIsWidth else { return minLength.withoutPadding }

    var fromOutside = pendingRowGap.map { Double($0 / displayScale) } ?? 0
    var least = fromOutside
    var inside = pendingModifiers[...]
    while let modifier = inside.first {
      if case .padding(let insets) = modifier {
        let sides = insets.sides(alongWidth: axisIsWidth)
        guard let start = sides.start.constant, let end = sides.end.constant else { break }
        fromOutside = fromOutside + Double(start) + Double(end)
        least = max(least, fromOutside)
      }
      inside = inside.dropFirst()
    }
    if inside.isEmpty, case .points(let spacer) = minLength {
      let length = max(least, fromOutside + spacer)
      return spacer == 0 && length == 0 ? nil : RemoteFloat(length)
    }

    let length = changingMinimum(minLength, in: inside, axisIsWidth: axisIsWidth)
      .adding(points: fromOutside)
    return .max(RemoteFloat(least), length)
  }

  /// The least length of a spacer with the paddings in `modifiers` where the host may change one of
  /// them: from the inside out, which writes each once. The outermost may take it below 0. Numbers
  /// are added in `Double`.
  private func changingMinimum(
    _ minLength: SpacerMinLength, in modifiers: ArraySlice<RemoteModifierElement>, axisIsWidth: Bool
  ) -> RemoteFloat {
    var changing: RemoteFloat?
    // The numbers since `changing`, and what they leave at least: no padding leaves less than 0.
    var points = 0.0
    var least = 0.0
    switch minLength {
    case .points(let length): (points, least) = (length, length)
    case .variable(let length): changing = length
    }
    for case .padding(let insets) in modifiers.reversed() {
      let sides = insets.sides(alongWidth: axisIsWidth)
      let (start, end) = (sides.start.constant, sides.end.constant)
      let numbers = Double(start ?? 0) + Double(end ?? 0)
      if start != nil, end != nil {
        points += numbers
        least = max(0, least + numbers)
        continue
      }
      var sum = changing.map { RemoteFloat.max(RemoteFloat(least), $0.adding(points: points)) }
      points = (sum == nil ? least : 0) + numbers
      least = 0
      if start == nil { sum = sum.map { $0 + sides.start } ?? sides.start }
      if end == nil { sum = sum.map { $0 + sides.end } ?? sides.end }
      changing = sum
    }
    return (changing ?? 0).adding(points: points)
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

extension RemoteEdgeInsets {
  fileprivate func sides(alongWidth: Bool) -> (start: RemoteFloat, end: RemoteFloat) {
    alongWidth ? (leading, trailing) : (top, bottom)
  }
}

extension RemoteFloat {
  fileprivate func adding(points: Double) -> RemoteFloat {
    points == 0 ? self : self + RemoteFloat(points)
  }
}
