import RcWireOperations

extension RemoteWriter {
  /// Writes `body` in a box for each waiting aligned frame, outermost first, and for each frame
  /// outside one.
  ///
  /// - Parameters:
  ///   - viewTakesFrameSize: Whether the view is a spacer or an image, whose innermost frame stays
  ///     on the view: it has nothing to align.
  ///   - body: Writes the view, with only its own modifiers waiting.
  func inAlignedFrames(
    viewTakesFrameSize: Bool, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    let saved = pendingModifiers
    defer { pendingModifiers = saved }
    let isFrame = { (modifier: RemoteModifierElement) in
      if case .frame = modifier { true } else { false }
    }
    let isAligned = { (modifier: RemoteModifierElement) in
      if case .frame(_, _, _?) = modifier { true } else { false }
    }
    // A plain frame outside an aligned one is a box too: a component keeps only one width.
    guard let index = saved.firstIndex(where: isFrame),
      let innermostAligned = saved.lastIndex(where: isAligned), index <= innermostAligned,
      !(viewTakesFrameSize && index == saved.lastIndex(where: isFrame)),
      case .frame(let width, let height, let alignment) = saved[index]
    else {
      // A frame left aligned here is a spacer's or an image's: a nested call must not box it.
      pendingModifiers = saved.map { modifier in
        if case .frame(let width, let height, _?) = modifier {
          .frame(width: width, height: height)
        } else {
          modifier
        }
      }
      return try body()
    }

    let inner = Array(saved[(index + 1)...])
    let fromInner = inner.compactMap { modifier in
      if case .zIndex = modifier {
        modifier
      } else {
        RemoteComponentVisibility.onEnclosingFrame(modifier)
      }
    }
    pendingModifiers =
      Array(saved[..<index]) + [.frame(width: width, height: height)] + fromInner
    try writeComponent(.boxLayout(box(at: alignment ?? .center)), kind: .wrapper) {
      () throws(RemoteEncodingError) in
      pendingModifiers = inner
      try inAlignedFrames(viewTakesFrameSize: viewTakesFrameSize, body)
    }
  }
}
