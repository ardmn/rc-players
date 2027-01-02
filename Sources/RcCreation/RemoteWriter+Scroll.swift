import RcWireOperations

extension RemoteWriter {
  /// A scroll view: a column or row that fills the space it is offered, clipped and scrolled by
  /// the scroll modifier, as AndroidX's `verticalScroll` and `horizontalScroll` write it.
  func writeScrollView(
    _ scroll: RemoteScrollConfiguration, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    try withFillOnFreeAxes { () throws(RemoteEncodingError) in
      try withModifier(.scroll(scroll)) { () throws(RemoteEncodingError) in
        switch scroll.axis {
        case .vertical:
          let layout = ColumnLayout(
            componentId: newComponentID(), animationId: IdEncoding.noId,
            horizontalPositioning: scroll.alignment.wire, verticalPositioning: ColumnLayout.top,
            spacedBy: try pixels(scroll.spacing))
          try writeLayout(.columnLayout(layout), kind: .verticalStack, content: content)
        case .horizontal:
          let layout = RowLayout(
            componentId: newComponentID(), animationId: IdEncoding.noId,
            horizontalPositioning: RowLayout.start, verticalPositioning: RowLayout.center,
            spacedBy: 0)
          try writeLayout(.rowLayout(layout), kind: .horizontalStack, content: content)
        }
      }
    }
  }

  /// The float ids of a scroll: its position, how far it can travel, and the extent its notches
  /// divide (the content's length), all in pixels and written by the player.
  struct ScrollIDs {
    let position: Int32
    let maximum: Int32
    let notchMaximum: Int32

    func id(_ value: RemoteScrollPosition.Value) -> Int32 {
      switch value {
      case .offset: position
      case .maximumOffset: maximum
      case .contentLength: notchMaximum
      }
    }
  }

  /// The ids of `position`'s scroll, made on first use: by the scroll view, or by a view that
  /// reads the position, whichever is written first.
  func scrollIDs(_ position: RemoteScrollPosition) -> ScrollIDs {
    if let ids = scrollPositions[position] { return ids }
    let ids = ScrollIDs(position: newDataID(), maximum: newDataID(), notchMaximum: newDataID())
    scrollPositions[position] = ids
    return ids
  }

  /// A scroll modifier, as AndroidX's writer shapes it: a clip, `ScrollModifierOperation` with
  /// the ids of the position and of the extents the player measures, and the position as a touch
  /// expression, the only child of the scroll's container.
  func writeScroll(_ scroll: RemoteScrollConfiguration) throws(RemoteEncodingError) {
    let ids: ScrollIDs
    if let position = scroll.position {
      guard scrolledPositions.insert(position).inserted else {
        throw RemoteEncodingError.scrollPositionReused
      }
      ids = scrollIDs(position)
    } else {
      ids = ScrollIDs(position: newDataID(), maximum: newDataID(), notchMaximum: newDataID())
    }
    guard scroll.initialOffset >= 0, scroll.initialOffset.isFinite else {
      throw RemoteEncodingError.invalidScrollOffset(scroll.initialOffset)
    }
    if let pageCount = scroll.pageCount, !(1...WireLimits.maxTouchStops).contains(pageCount) {
      throw RemoteEncodingError.invalidPageCount(pageCount)
    }
    let start = try pixels(scroll.initialOffset)
    if start > 0 {
      declare(.floatConstant(FloatConstant(id: ids.position, value: start)))
    }
    emit(.clipRectModifierOperation(ClipRectModifierOperation()))
    emit(
      .scrollModifierOperation(
        ScrollModifierOperation(
          direction: scroll.axis == .vertical ? Scroll.vertical : Scroll.horizontal,
          position: Self.reference(ids.position), max: Self.reference(ids.maximum),
          notchMax: Self.reference(ids.notchMaximum))))
    // The touch expression starts at the offset too: a player that applies it before the first
    // touch writes its value over the declared one.
    // The position follows the drag along the axis, the opposite way: dragging up scrolls down.
    let touch =
      scroll.axis == .vertical ? RemoteContextIds.idTouchPosY : RemoteContextIds.idTouchPosX
    // Paging snaps to evenly spaced notches over the content's length, one per page.
    let (stopMode, stopSpec): (Int32, [Float]) =
      if let pageCount = scroll.pageCount {
        (TouchStopMode.notchesEven, [Float(pageCount), Self.reference(ids.notchMaximum)])
      } else {
        (TouchStopMode.gently, [])
      }
    emit(
      .touchExpression(
        TouchExpression(
          id: ids.position, value: start, min: 0, max: Self.reference(ids.maximum),
          velocityId: 0, touchEffects: Scroll.touchEffects,
          expression: [Self.reference(touch), -1, Self.operatorWord(.multiply)],
          stopMode: stopMode, stopSpec: stopSpec)))
    emit(.containerEnd(ContainerEnd()))
  }

  /// The scroll modifier's wire values, as AndroidX's writer has them.
  private enum Scroll {
    /// `ScrollModifierOperation`'s directions.
    static let vertical: Int32 = 0
    static let horizontal: Int32 = 1
    /// The touch effects AndroidX's scroll writes.
    static let touchEffects: Int32 = 3
  }

  /// `TouchExpression`'s stop modes, every value AndroidX's `TouchExpression` defines: how the
  /// value settles when the touch ends.
  enum TouchStopMode {
    /// Decelerates after a fling (`STOP_GENTLY`): a scroll's.
    static let gently: Int32 = 0
    /// `STOP_INSTANTLY`.
    static let instantly: Int32 = 1
    /// `STOP_ENDS`.
    static let ends: Int32 = 2
    /// `STOP_NOTCHES_EVEN`: evenly spaced notches.
    static let notchesEven: Int32 = 3
    /// `STOP_NOTCHES_PERCENTS`.
    static let notchesPercents: Int32 = 4
    /// `STOP_NOTCHES_ABSOLUTE`.
    static let notchesAbsolute: Int32 = 5
    /// `STOP_ABSOLUTE_POS`.
    static let absolutePosition: Int32 = 6
    /// `STOP_NOTCHES_SINGLE_EVEN`.
    static let notchesSingleEven: Int32 = 7
  }
}
