import RcWireOperations

extension RemoteWriter {
  /// Where a box that takes the waiting frames places its view: as the innermost width says, which
  /// is the view's own.
  var waitingFramePlacing: RemoteAlignment {
    for case .frame(_?, _, _, let placing) in pendingModifiers.reversed() { return placing }
    return .center
  }

  /// Whether the next view is itself as long as a waiting `frame(width:height:)` says, so that it
  /// puts its content in the middle. An aligned frame is a box of its own.
  func fillsExactFrame(alongWidth: Bool) -> Bool {
    for case .frame(let width, let height, let alignment, _) in pendingModifiers.reversed() {
      if alignment != nil { return false }
      if case .exact = alongWidth ? width : height { return true }
    }
    return false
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
  ///   - body: Writes the view, with only its own modifiers waiting.
  func inAlignedFrames(isImage: Bool, _ body: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    let isFrame = { (modifier: RemoteModifierElement) in
      if case .frame = modifier { true } else { false }
    }
    // A plain frame outside an aligned one is a box too: a component keeps only one width.
    guard needsFrameBox, let index = pendingModifiers.firstIndex(where: isFrame),
      case .frame(let width, let height, let own, let placing) = pendingModifiers[index]
    else { return try body() }

    let saved = pendingModifiers
    let inner = Array(saved[(index + 1)...])
    if isImage, width != nil, height != nil, !inner.contains(where: isFrame) { return try body() }
    defer { pendingModifiers = saved }

    let button = placing == .center ? (row: [], view: inner) : Self.splittingRowButton(inner)
    let split = Self.splittingAroundFrame(
      outer: Array(saved[..<index]) + button.row, inner: button.view)
    pendingModifiers =
      split.box + [.frame(width: width, height: height)]
      + button.view.compactMap(RemoteComponentVisibility.onEnclosingFrame)
    try writeComponent(
      .boxLayout(box(at: own ?? placing)), kind: .wrapper, framedModifiers: saved
    ) {
      () throws(RemoteEncodingError) in
      pendingModifiers = split.view
      try inAlignedFrames(isImage: isImage, body)
    }
  }

  /// The modifiers waiting in a list's row, for the row and for the view in it. A button acts on the
  /// whole row, so the row takes its action, its description and its visibility, and the view keeps
  /// its look and all that its label has of its own.
  private static func splittingRowButton(
    _ modifiers: [RemoteModifierElement]
  ) -> (row: [RemoteModifierElement], view: [RemoteModifierElement]) {
    guard let action = modifiers.firstIndex(where: isButton) else { return ([], modifiers) }

    let label =
      modifiers[(action + 1)...].firstIndex { !describesView($0) } ?? modifiers.endIndex
    let button = modifiers[..<label]
    let belongsToRow = { (modifier: RemoteModifierElement) in
      isButton(modifier) || describesView(modifier) || RemoteComponentVisibility.sets(modifier)
    }
    return (
      button.filter(belongsToRow), button.filter { !belongsToRow($0) } + modifiers[label...]
    )
  }

  private static func describesView(_ modifier: RemoteModifierElement) -> Bool {
    switch modifier {
    case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren: true
    default: false
    }
  }

  private static func isButton(_ modifier: RemoteModifierElement) -> Bool {
    if case .tap(_, isButton: true) = modifier { true } else { false }
  }

  /// The modifiers waiting around an aligned frame, for its box and for the view in it.
  ///
  /// SwiftUI taps what is painted, and a frame paints nothing: a tap acts on the box only from
  /// outside a background, or as a button's, which takes its whole label. Any other is the view's.
  private static func splittingAroundFrame(
    outer: [RemoteModifierElement], inner: [RemoteModifierElement]
  ) -> (box: [RemoteModifierElement], view: [RemoteModifierElement]) {
    let isTap = { (modifier: RemoteModifierElement) in
      if case .tap = modifier { true } else { false }
    }
    let isBackground = { (modifier: RemoteModifierElement) in
      if case .background = modifier { true } else { false }
    }
    let outermostTap = outer.firstIndex(where: isTap) ?? outer.endIndex
    let tappedBackground = outer[outermostTap...].lastIndex(where: isBackground)
    let boxEnd =
      [outer.lastIndex(where: isButton), tappedBackground].compactMap { $0 }.max().map { $0 + 1 }
      ?? 0

    let bare = outer[boxEnd...]
    if boxEnd == 0 || (bare + inner).contains(where: isTap) {
      // The view takes its tap, and what describes the frame unless the box acts too.
      let belongsToView = { (modifier: RemoteModifierElement) in
        isTap(modifier) || (boxEnd == 0 && describesView(modifier))
      }
      let box = outer[..<boxEnd] + bare.filter { !belongsToView($0) }
      return (Array(box), bare.filter(belongsToView) + inner)
    }

    // Only the box acts, so it is described as a plain frame is, but not by a view that may hide:
    // that one keeps what the box does not say itself.
    if inner.contains(where: RemoteComponentVisibility.mayHide) {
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
    switch (outer, inner) {
    case (.accessibilityLabel, .accessibilityLabel), (.accessibilityValue, .accessibilityValue),
      (.accessibilityRole, .accessibilityRole):
      true
    default: false
    }
  }
}
