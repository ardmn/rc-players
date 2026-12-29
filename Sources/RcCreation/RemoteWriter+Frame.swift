import RcWireOperations

extension RemoteWriter {
  /// Where a box that takes the waiting frames places its view: as the innermost width says, which
  /// is the view's own.
  var waitingFramePlacing: RemoteAlignment {
    for case .frame(_?, _, _, let placing) in pendingModifiers.reversed() { return placing }
    return .center
  }

  /// The waiting frame in whose middle the next stack puts its children: the innermost one that sets
  /// this axis, when that or one around it is exact. An aligned frame is a box of its own.
  ///
  /// - Returns: Its index, and whether a frame before the next aligned one sets the other axis.
  func centringFrame(alongWidth: Bool) -> (index: Int, isFramedAcross: Bool)? {
    var innermost: Int?
    var isExact = false
    var isFramedAcross = false
    for index in pendingModifiers.indices.reversed() {
      guard case .frame(let width, let height, let alignment, _) = pendingModifiers[index] else {
        continue
      }
      if alignment != nil { break }
      let (along, across) = alongWidth ? (width, height) : (height, width)
      if across != nil { isFramedAcross = true }
      guard let along, !isExact else { continue }

      innermost = innermost ?? index
      if case .exact = along { isExact = true }
    }
    guard isExact, let innermost else { return nil }

    return (innermost, isFramedAcross)
  }

  /// Writes a stack with gaps in a box that puts it in the middle of the waiting frame at `index`.
  ///
  /// The players count a gap after a child that fills the stack too, which would move the middle of
  /// children the stack centres itself.
  func inCentringBox(_ index: Int, _ body: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    guard case .frame(let width, let height, _, let placing) = pendingModifiers[index] else {
      return try body()
    }

    let saved = pendingModifiers
    defer { pendingModifiers = saved }
    pendingModifiers[index] = .frame(
      width: width, height: height, alignment: .center, placing: placing)
    keepOutermostDescriptions(aroundFrameAt: index)
    try body()
  }

  /// Leaves the outermost description of each kind to the view framed at `index`, as one component
  /// takes it: a box of the writer's own must not give the view a second one.
  private func keepOutermostDescriptions(aroundFrameAt index: Int) {
    let outerBox = pendingModifiers[..<index].lastIndex(where: Self.isAlignedOrRowFrame)
    let start = outerBox.map { $0 + 1 } ?? 0
    // A list's row shares the descriptions of its button with the view in it.
    if let outerBox, !Self.isAlignedFrame(pendingModifiers[outerBox]),
      pendingModifiers[start...].contains(where: Self.isButton)
    {
      return
    }
    var described: Set<DescriptionPart> = []
    let modifiers = pendingModifiers[start...].filter { modifier in
      Self.descriptionPart(modifier).map { described.insert($0).inserted } ?? true
    }
    pendingModifiers.replaceSubrange(start..., with: modifiers)
  }

  /// Whether a waiting frame is a box of its own: an aligned one, or a list's row around a view with
  /// a width of its own, as a component keeps only one width.
  private var needsFrameBox: Bool {
    var isInListRow = false
    for case .frame(let width, _, let alignment, let placing) in pendingModifiers {
      if alignment != nil { return true }
      switch width {
      case .exact: if isInListRow { return true }
      case .fill: if placing != .center { isInListRow = true }
      case nil: break
      }
    }
    return false
  }

  /// Writes `body` in a box for each waiting aligned frame, outermost first, for each frame outside
  /// one, and for a list's row around a view with a width of its own.
  ///
  /// - Parameters:
  ///   - isImage: Whether the view is an image, which takes the size of an innermost frame that
  ///     sets both axes: it has nothing to align there.
  ///   - isRowButtonsLabel: Whether the view is the label of a button that acts on its row.
  ///   - body: Writes the view, with only its own modifiers waiting.
  func inAlignedFrames(
    isImage: Bool, isRowButtonsLabel: Bool = false, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    // A plain frame outside an aligned one is a box too: a component keeps only one width.
    guard needsFrameBox, let index = pendingModifiers.firstIndex(where: Self.isFrame),
      case .frame(let width, let height, let own, let placing) = pendingModifiers[index]
    else { return try body() }

    let saved = pendingModifiers
    let inner = Array(saved[(index + 1)...])
    if isImage, width != nil, height != nil, !inner.contains(where: Self.isFrame) {
      return try body()
    }
    defer { pendingModifiers = saved }

    let button = placing == .center ? (row: [], view: inner) : Self.splittingRowButton(inner)
    let split = Self.splittingAroundFrame(
      outer: Array(saved[..<index]) + button.row, inner: button.view,
      isRowButtonsLabel: isRowButtonsLabel)
    pendingModifiers =
      split.box + [.frame(width: width, height: height)]
      + button.view.compactMap(RemoteComponentVisibility.onEnclosingFrame)
    try writeComponent(
      .boxLayout(box(at: own ?? placing)), kind: .wrapper, framedModifiers: saved
    ) {
      () throws(RemoteEncodingError) in
      pendingModifiers = split.view
      try inAlignedFrames(
        isImage: isImage, isRowButtonsLabel: isRowButtonsLabel || !button.row.isEmpty, body)
    }
  }

  /// The modifiers waiting in a list's row, for the row and for the view in it. A button acts on the
  /// whole row, which takes its action, gestures, visibility and description; the view keeps the look
  /// and all that is inside the frame of the button's label.
  private static func splittingRowButton(
    _ modifiers: [RemoteModifierElement]
  ) -> (row: [RemoteModifierElement], view: [RemoteModifierElement]) {
    guard let action = modifiers.firstIndex(where: isButton) else { return ([], modifiers) }

    let label = modifiers[(action + 1)...]
    let labelsView =
      label.firstIndex(where: isFrame) ?? label.firstIndex { !describesView($0) } ?? label.endIndex
    let button = modifiers[...action]
    let belongsToRow = { (modifier: RemoteModifierElement) in
      isTap(modifier) || describesView(modifier) || RemoteComponentVisibility.sets(modifier)
    }
    // What hides the label hides its description too.
    let shownEnd = label[..<labelsView].firstIndex(where: RemoteComponentVisibility.sets)
    let labelsFrame = label[..<(shownEnd ?? labelsView)]
    let row = button.filter(belongsToRow) + labelsFrame.filter(describesView)
    let look = button.filter { !belongsToRow($0) } + labelsFrame.filter { !describesView($0) }
    return (Array(row), look + label[labelsFrame.endIndex...])
  }

  private static func isFrame(_ modifier: RemoteModifierElement) -> Bool {
    if case .frame = modifier { true } else { false }
  }

  private static func isAlignedFrame(_ modifier: RemoteModifierElement) -> Bool {
    if case .frame(_, _, _?, _) = modifier { true } else { false }
  }

  /// Whether it is a frame that becomes a box around another: an aligned one or a list's row.
  private static func isAlignedOrRowFrame(_ modifier: RemoteModifierElement) -> Bool {
    if case .frame(.fill?, _, _, let placing) = modifier, placing != .center { return true }
    return isAlignedFrame(modifier)
  }

  /// What a description says of its view; a component says each once.
  private enum DescriptionPart {
    case label, value, role, children
  }

  private static func descriptionPart(_ modifier: RemoteModifierElement) -> DescriptionPart? {
    switch modifier {
    case .accessibilityLabel: .label
    case .accessibilityValue: .value
    case .accessibilityRole: .role
    case .accessibilityChildren: .children
    default: nil
    }
  }

  private static func describesView(_ modifier: RemoteModifierElement) -> Bool {
    descriptionPart(modifier) != nil
  }

  private static func isTap(_ modifier: RemoteModifierElement) -> Bool {
    if case .tap = modifier { true } else { false }
  }

  private static func isButton(_ modifier: RemoteModifierElement) -> Bool {
    if case .tap(_, isButton: true) = modifier { true } else { false }
  }

  /// The modifiers waiting around an aligned frame, for its box and for the view in it.
  ///
  /// SwiftUI taps what is painted, and a frame paints nothing: a tap acts on the box only from
  /// outside a background, or as a button's, which takes its whole label. Any other is the view's.
  private static func splittingAroundFrame(
    outer: [RemoteModifierElement], inner: [RemoteModifierElement], isRowButtonsLabel: Bool
  ) -> (box: [RemoteModifierElement], view: [RemoteModifierElement]) {
    let isBackground = { (modifier: RemoteModifierElement) in
      if case .background = modifier { true } else { false }
    }
    let outermostTap = outer.firstIndex(where: isTap) ?? outer.endIndex
    let tappedBackground = outer[outermostTap...].lastIndex(where: isBackground)
    let boxEnd =
      [outer.lastIndex(where: isButton), tappedBackground].compactMap { $0 }.max().map { $0 + 1 }
      ?? 0

    let mayViewHide = inner.contains(where: RemoteComponentVisibility.mayHide)
    // The row acts for the frame of its label, which is seen while the view in it hides.
    let isDescribed = boxEnd > 0 || (isRowButtonsLabel && mayViewHide)

    let bare = outer[boxEnd...]
    if !isDescribed || (bare + inner).contains(where: isTap) {
      // The view takes its tap, and what describes the frame unless the box acts too.
      let belongsToView = { (modifier: RemoteModifierElement) in
        isTap(modifier) || (!isDescribed && describesView(modifier))
      }
      let box = outer[..<boxEnd] + bare.filter { !belongsToView($0) }
      return (Array(box), bare.filter(belongsToView) + inner)
    }

    // Only the box acts, so it is described as a plain frame is, but not by a view that may hide:
    // that one keeps what the box does not say itself.
    if mayViewHide {
      let view = inner.filter { modifier in
        !outer.contains { Self.describesSame($0, modifier) }  // lint-ok: R15 a handful of modifiers
      }
      return (outer, view)
    }
    return (outer + inner.filter(describesView), inner.filter { !describesView($0) })
  }

  /// Whether both set the same part of a description: the label, the value or the role.
  private static func describesSame(_ outer: RemoteModifierElement, _ inner: RemoteModifierElement)
    -> Bool
  {
    guard let part = descriptionPart(outer), part != .children else { return false }
    return part == descriptionPart(inner)
  }
}
