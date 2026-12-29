import RcWireOperations

extension RemoteWriter {
  /// Where a box that takes the waiting frames places its view: as the innermost width says, which
  /// is the view's own.
  var waitingFramePlacing: RemoteAlignment {
    for case .frame(_?, _, _, let role) in pendingModifiers.reversed() { return role.alignment }
    return .center
  }

  /// An exact frame in whose middle the next stack puts its children.
  enum CentringFrame {
    case alongTheStack, onBothAxes
  }

  /// The waiting frame that centres the next stack: the innermost one that sets this axis, when that
  /// or one around it is exact. An aligned frame is a box of its own.
  func centringFrame(alongWidth: Bool) -> CentringFrame? {
    var isExact = false
    var isFramedAcross = false
    for case .frame(let width, let height, let alignment, _) in pendingModifiers.reversed() {
      if alignment != nil { break }
      let (along, across) = alongWidth ? (width, height) : (height, width)
      if across != nil { isFramedAcross = true }
      if case .exact? = along { isExact = true }
    }
    guard isExact else { return nil }

    return isFramedAcross ? .onBothAxes : .alongTheStack
  }

  /// Whether a stack cannot centre its `children` itself, as it does one, and several without a
  /// `gap`. At its edge they keep one line, which only a box centres.
  func needsCentringBox(_ children: StackChildren, isAtAnEdge: Bool, gap: Float) -> Bool {
    guard isAtAnEdge || gap != 0 else { return false }

    switch children {
    case .none, .one: return false
    case .several: return true
    case .ofType(let content):
      let type = ObjectIdentifier(content)
      if let known = mayWriteSeveral[type] { return known }
      let answer = StackChildrenSearch.mayFindSeveral(in: content)
      mayWriteSeveral[type] = answer
      return answer
    }
  }

  /// Puts a stack in the middle of its frame as one block, its children on their line. With gaps
  /// too: the players count one after a child that fills the stack, which would move the middle of
  /// children the stack centres itself.
  ///
  /// The box is the view, with all of its modifiers in their order; the stack in it has none.
  func inCentringBox(_ writeStack: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    try inAlignedFrames(isImage: false) { () throws(RemoteEncodingError) in
      try writeComponent(
        .boxLayout(box(at: waitingFramePlacing)), kind: .wrapper,
        framedModifiers: pendingModifiers, body: writeStack)
    }
  }

  /// Whether a waiting frame is a box of its own: an aligned one, or a list's row around a view with
  /// a width of its own, as a component keeps only one width.
  private var needsFrameBox: Bool {
    var isInListRow = false
    for case .frame(let width, _, let alignment, let role) in pendingModifiers {
      if alignment != nil { return true }
      switch width {
      case .exact: if isInListRow { return true }
      case .fill: if role == .listRow { isInListRow = true }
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
  ///   - body: Writes the view, with only its own modifiers waiting.
  func inAlignedFrames(
    isImage: Bool, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    // A plain frame outside an aligned one is a box too: a component keeps only one width.
    guard needsFrameBox,
      let index = pendingModifiers.firstIndex(where: Self.isFrame),
      case .frame(let width, let height, let own, let role) = pendingModifiers[index]
    else { return try body() }

    let saved = pendingModifiers
    let inner = Array(saved[(index + 1)...])
    if isImage, width != nil, height != nil, !inner.contains(where: Self.isFrame) {
      return try body()
    }
    defer { pendingModifiers = saved }

    let button = role == .listRow ? Self.splittingRowButton(inner) : (row: [], view: inner)
    let split = Self.splittingAroundFrame(
      outer: Array(saved[..<index]) + button.row, inner: button.view,
      isRowButtonsLabel: role == .rowButtonLabel)
    pendingModifiers =
      split.box + [.frame(width: width, height: height)]
      + button.view.compactMap(RemoteComponentVisibility.onEnclosingFrame)
    try writeComponent(
      .boxLayout(box(at: own ?? role.alignment)), kind: .wrapper, framedModifiers: saved
    ) {
      () throws(RemoteEncodingError) in
      pendingModifiers = split.view
      try inAlignedFrames(isImage: isImage, body)
    }
  }

  /// The modifiers waiting in a list's row, for the row and for the view in it. A button acts on the
  /// whole row, which takes its action, gestures, visibility and description; the view keeps the look
  /// and all that is inside the frame of the button's label.
  private static func splittingRowButton(
    _ modifiers: [RemoteModifierElement]
  ) -> (row: [RemoteModifierElement], view: [RemoteModifierElement]) {
    guard let action = modifiers.firstIndex(where: isButton) else { return ([], modifiers) }

    var label = modifiers[(action + 1)...]
    let labelsView =
      label.firstIndex(where: isFrame) ?? label.firstIndex { !describesView($0) } ?? label.endIndex
    if labelsView < label.endIndex,
      case .frame(let width, let height, let own, _) = label[labelsView]
    {
      label[labelsView] = .frame(
        width: width, height: height, alignment: own, role: .rowButtonLabel)
    }
    let button = modifiers[...action]
    let belongsToRow = { (modifier: RemoteModifierElement) in
      isTap(modifier) || describesView(modifier) || RemoteComponentVisibility.sets(modifier)
    }
    // What hides the label hides its description too.
    let shownEnd = label[..<labelsView].firstIndex(where: RemoteComponentVisibility.sets)
    let labelsFrame = label[..<(shownEnd ?? labelsView)]
    let row = button.filter(belongsToRow) + labelsFrame.filter(describesView)
    let look = button.filter { !belongsToRow($0) } + labelsFrame.filter { !describesView($0) }
    // A view in an aligned frame is an element of its own, with its own description, and so is each
    // plain frame around that one.
    let ownElement = label.contains(where: isAlignedFrame) ? labelsView : label.endIndex
    let labelsContent = withoutWhatIsDescribed(by: row, label[labelsFrame.endIndex..<ownElement])
    return (Array(row), look + labelsContent + label[ownElement...])
  }

  private static func isFrame(_ modifier: RemoteModifierElement) -> Bool {
    if case .frame = modifier { true } else { false }
  }

  private static func isAlignedFrame(_ modifier: RemoteModifierElement) -> Bool {
    if case .frame(_, _, .some, _) = modifier { true } else { false }
  }

  private static func describesView(_ modifier: RemoteModifierElement) -> Bool {
    switch modifier {
    case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren: true
    default: false
    }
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
      return (outer, withoutWhatIsDescribed(by: outer, inner))
    }
    return (outer + inner.filter(describesView), inner.filter { !describesView($0) })
  }

  /// `inner` without the parts of its description that `outer` sets too: the outer ones are spoken.
  private static func withoutWhatIsDescribed(
    by outer: some Collection<RemoteModifierElement>,
    _ inner: some Collection<RemoteModifierElement>
  ) -> [RemoteModifierElement] {
    inner.filter { modifier in
      !outer.contains { describesSame($0, modifier) }  // lint-ok: R15 a handful of modifiers
    }
  }

  /// Whether both set the same part of a description: the label, the value or the role.
  private static func describesSame(_ outer: RemoteModifierElement, _ inner: RemoteModifierElement)
    -> Bool
  {
    switch (outer, inner) {
    case (.accessibilityLabel, .accessibilityLabel), (.accessibilityValue, .accessibilityValue),
      (.accessibilityRole, .accessibilityRole):
      true
    default: false
    }
  }
}
