import RcWireOperations

extension RemoteWriter {
  /// Writes `body` in a box for each waiting aligned frame, outermost first, and for each frame
  /// outside one.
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
    guard
      pendingModifiers.contains(where: { modifier in
        if case .frame(_, _, _?) = modifier { true } else { false }
      }), let index = pendingModifiers.firstIndex(where: isFrame),
      case .frame(let width, let height, let alignment) = pendingModifiers[index]
    else { return try body() }

    let saved = pendingModifiers
    let inner = Array(saved[(index + 1)...])
    if isImage, width != nil, height != nil, !inner.contains(where: isFrame) { return try body() }
    defer { pendingModifiers = saved }

    let split = Self.splittingAroundFrame(outer: Array(saved[..<index]), inner: inner)
    pendingModifiers =
      split.box + [.frame(width: width, height: height)]
      + inner.compactMap(RemoteComponentVisibility.onEnclosingFrame)
    try writeComponent(.boxLayout(box(at: alignment ?? .center)), kind: .wrapper) {
      () throws(RemoteEncodingError) in
      pendingModifiers = split.view
      try inAlignedFrames(isImage: isImage, body)
    }
  }

  /// The modifiers waiting around an aligned frame, for its box and for the view in it.
  ///
  /// A bare frame paints nothing, so SwiftUI taps only the view: what acts and what describes it
  /// goes there. A button's label, or a tap on a background around the frame, acts on all of it.
  private static func splittingAroundFrame(
    outer: [RemoteModifierElement], inner: [RemoteModifierElement]
  ) -> (box: [RemoteModifierElement], view: [RemoteModifierElement]) {
    let isTap = { (modifier: RemoteModifierElement) in
      if case .tap = modifier { true } else { false }
    }
    let isButton = { (modifier: RemoteModifierElement) in
      if case .tap(_, isButton: true) = modifier { true } else { false }
    }
    let isBackground = { (modifier: RemoteModifierElement) in
      if case .background = modifier { true } else { false }
    }
    let outermostTap = outer.firstIndex(where: isTap) ?? outer.endIndex
    let boxActs =
      outer.contains(where: isButton) || outer[outermostTap...].contains(where: isBackground)
    let describesView = { (modifier: RemoteModifierElement) in
      switch modifier {
      case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren:
        true
      default: false
      }
    }
    if boxActs {
      return (
        box: outer + inner.filter(describesView), view: inner.filter { !describesView($0) }
      )
    }
    let standsOnView = { (modifier: RemoteModifierElement) in
      isTap(modifier) || describesView(modifier)
    }
    return (
      box: outer.filter { !standsOnView($0) }, view: outer.filter(standsOnView) + inner
    )
  }
}
