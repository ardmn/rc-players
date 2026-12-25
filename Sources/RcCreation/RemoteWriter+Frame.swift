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

    // SwiftUI's frame is layout only, so what describes the view belongs to the element that acts:
    // the box when only it has the tap, else the view.
    let outer = saved[..<index]
    let isTap = { (modifier: RemoteModifierElement) in
      if case .tap = modifier { true } else { false }
    }
    let describesView = { (modifier: RemoteModifierElement) in
      switch modifier {
      case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren:
        true
      default: false
      }
    }
    let boxActs = outer.contains(where: isTap)
    let boxTakesInner = boxActs && !inner.contains(where: isTap)
    let fromInner = inner.compactMap { modifier in
      if case .zIndex = modifier {
        modifier
      } else if describesView(modifier) {
        boxTakesInner ? modifier : nil
      } else {
        RemoteComponentVisibility.onEnclosingFrame(modifier)
      }
    }
    pendingModifiers =
      outer.filter { boxActs || !describesView($0) } + [.frame(width: width, height: height)]
      + fromInner
    try writeComponent(.boxLayout(box(at: alignment ?? .center)), kind: .wrapper) {
      () throws(RemoteEncodingError) in
      pendingModifiers =
        outer.filter { !boxActs && describesView($0) }
        + inner.filter { !boxTakesInner || !describesView($0) }
      try inAlignedFrames(isImage: isImage, body)
    }
  }
}
