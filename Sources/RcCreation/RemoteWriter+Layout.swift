import RcWireOperations

extension RemoteWriter {
  /// Writes `content`: a built-in view's own operations, or anything else's `body`.
  package func write<Content: RemoteStackContent>(
    _ content: Content
  ) throws(RemoteEncodingError) {
    // The cast to a protocol would copy a hidden view to the heap. The types are compared first, as
    // a cast that fails costs more.
    if Content.self == AnyRemoteView.self, let hidden = content as? AnyRemoteView {
      try hidden.write(to: self)
    } else if let primitive = content as? any RemotePrimitive {
      try primitive.write(to: self)
    } else if let view = content as? any RemoteView {
      try writeBody(of: view)
    } else {
      throw RemoteEncodingError.unsupportedContent(String(describing: type(of: content)))
    }
  }

  /// Runs `body` with `modifier` applied to the next built-in view it writes.
  func withModifier(
    _ modifier: RemoteModifierElement, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    appendPending(modifier)
    defer { pendingModifiers.removeLast() }
    try body()
  }

  /// A padding of the theme gets its length here, where the modifier is written: the views inside
  /// may have another theme. Not inlined, as every modifier around a view would keep its variables
  /// on the stack.
  @inline(never)
  private func appendPending(_ modifier: RemoteModifierElement) {
    guard case .themePadding(let edges) = modifier else { return pendingModifiers.append(modifier) }
    pendingModifiers.append(
      .padding(RemoteEdgeInsets(edges, environment.nearestMetricsOwner.metrics.defaultPadding)))
  }

  /// The root: every view of the document, under `RootLayout`.
  func writeRoot(_ content: any RemoteView) throws(RemoteEncodingError) {
    emit(.rootLayout(RootLayout(componentId: newComponentID())))
    parents.append(OpenComponent(kind: .root))
    try write(content)
    parents.removeLast()
    emit(.containerEnd(ContainerEnd()))
  }

  /// A built-in view: `layout`, the modifiers waiting for it, `LayoutContent`, its children,
  /// then two `ContainerEnd`s, as AndroidX's writer shapes a component. For `layoutInBox` see
  /// `writeComponent`.
  func writeLayout<Content: RemoteStackContent>(
    _ layout: WireOperation, kind: ParentKind, content: Content,
    layoutInBox: WireOperation? = nil, rowGap: Double = 0,
    flexibleMembers members: FlexibleMembers? = nil, drawBehind: DrawBehind? = nil,
    spacesAutomatically: Bool = false
  ) throws(RemoteEncodingError) {
    let isImage = if case .imageLayout = layout { true } else { false }
    try inAlignedFrames(isImage: isImage) { () throws(RemoteEncodingError) in
      let sharing = Self.stackAxisIsWidth(kind).map { isWidth in
        (members ?? flexibleMembers(content, alongWidth: isWidth)).sharing
      }
      try writeComponent(
        layout, kind: kind, layoutInBox: layoutInBox, rowGap: rowGap, sharing: sharing,
        drawBehind: drawBehind,
        spacesAutomatically: spacesAutomatically
      ) { () throws(RemoteEncodingError) in try write(content) }
    }
  }

  /// Writes `layout` with the waiting modifiers, and `body` as its children. A row or column
  /// passes `sharing`, how many of them share its leftover space. The box of an aligned frame passes
  /// `framedModifiers`, all that waited for its view, which decide how a row spaces it.
  ///
  /// A stack that centres one child itself, but not several, passes `layoutInBox`, its layout when
  /// a box centres them. Only the written children tell how many there are.
  func writeComponent(
    _ layout: WireOperation, kind: ParentKind, layoutInBox: WireOperation? = nil,
    rowGap: Double = 0, sharing: Int? = nil,
    drawBehind: DrawBehind? = nil, spacesAutomatically: Bool = false,
    framedModifiers: [RemoteModifierElement]? = nil,
    body writeChildren: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    let saved = pendingModifiers
    let modifiers = takeModifiers()
    defer { pendingModifiers = saved }

    let bodyIndex = body.count
    emit(layout)
    try writeModifiers(modifiers)
    // The draw-behind marker is the component's innermost modifier: its drawing covers the
    // component exactly, with no padding inside it to move or shrink it.
    if drawBehind != nil { emit(.drawContentOperation(DrawContentOperation())) }
    let contentID = newComponentID()
    emit(.layoutContent(LayoutContent(componentId: contentID)))
    try writeDrawBehind(drawBehind.map { [$0] } ?? [], contentID: contentID)
    try open(
      kind, spacesAutomatically: spacesAutomatically, rowGap: rowGap,
      isAlignedFrame: framedModifiers != nil)
    if let sharing { stackFlexibleMembers.append(sharing) }
    try writeChildren()
    if sharing != nil { stackFlexibleMembers.removeLast() }
    let closed = parents.removeLast()
    emit(.containerEnd(ContainerEnd()))
    emit(.containerEnd(ContainerEnd()))
    if let layoutInBox, closed.children > 1 {
      body[bodyIndex] = .boxLayout(box(at: Self.framePlacing(of: saved)))
      putInCentringBox(layoutInBox, contentID: contentID)
    }
    try addChild(
      // `saved` leaves out the row's gap padding, which is not the author's.
      edges: .spacingEdges(
        of: kind, childEdges: closed.childEdges,
        modifiedBy: childModifiers(framedModifiers ?? saved)),
      startingAt: bodyIndex)
  }

  /// Not inlined, for the reason of `addChild`.
  @inline(never)
  private func open(
    _ kind: ParentKind, spacesAutomatically: Bool, rowGap: Double, isAlignedFrame: Bool
  ) throws(RemoteEncodingError) {
    var automaticGap = spacesAutomatically ? try stackSpacing() : nil
    if automaticGap?.constant == 0 { automaticGap = nil }
    let isInAutomaticRow = automaticGap != nil || parents.last?.isInAutomaticRow == true
    parents.append(
      OpenComponent(
        kind: kind, isInAutomaticRow: isInAutomaticRow, isAlignedFrame: isAlignedFrame,
        rowGap: try pixels(rowGap), automaticGap: automaticGap))
  }

  /// Puts a box around the stack written last, which centres it in its frame as one block. The box
  /// takes all modifiers of the view in their order; the stack in it has none. A stack that
  /// writes `spacedBy` cannot find its middle: the players count a gap after a child that fills it.
  private func putInCentringBox(_ stack: WireOperation, contentID: Int32) {
    centredStacks[contentID] = [
      stack, .layoutContent(LayoutContent(componentId: newComponentID())),
    ]
    emit(.containerEnd(ContainerEnd()))
    emit(.containerEnd(ContainerEnd()))
  }

  /// Records `edges` as the open component's next child. An automatic row also inserts a gap box at
  /// `bodyIndex`, where that child starts, when SwiftUI would space it from the one before.
  /// Not inlined, as every stack around a view would keep its variables on the stack.
  @inline(never)
  func addChild(edges: @autoclosure () -> RemoteSpacingEdges, startingAt bodyIndex: Int)
    throws(RemoteEncodingError)
  {
    guard let row = parents.indices.last, parents[row].isInAutomaticRow else { return }
    let edges = edges()
    // A stack looks past a child that is no view; the writer's box counts it, as one of its states.
    if parents[row].kind != .wrapper, edges.leading == [.absent] { return }
    let previous = parents[row].childEdges.last
    parents[row].childEdges.append(edges)
    // A side that may be anything else takes no gap: a box could not follow it while playing.
    guard let gap = parents[row].automaticGap, previous?.trailing.isAlwaysSpaced == true,
      edges.leading.isAlwaysSpaced
    else { return }

    // What `RemoteSpacer(length:)` writes in a row.
    let box = BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: BoxLayout.start, verticalPositioning: BoxLayout.top)
    let width = WidthModifierOperation(
      type: WidthModifierOperation.exact, value: try pixelWord(gap))
    body.insert(
      contentsOf: [
        .boxLayout(box), .widthModifierOperation(width),
        .layoutContent(LayoutContent(componentId: newComponentID())),
        .containerEnd(ContainerEnd()), .containerEnd(ContainerEnd()),
      ], at: bodyIndex)
  }

  /// Writes a plain button's `label`. In an automatic row the button has the edges of an `HStack`
  /// around its label, as in SwiftUI, although no component is written for it.
  func writePlainButton(_ label: any RemoteView) throws(RemoteEncodingError) {
    guard let stack = parents.indices.last, parents[stack].isInAutomaticRow else {
      return try write(label)
    }
    let bodyIndex = body.count
    let (automaticGap, buttonModifiers) = (
      parents[stack].automaticGap, parents[stack].buttonModifiers
    )
    let button = RemoteSpacingEdges.spacingEdges(
      of: .leaf, childEdges: [], modifiedBy: childModifiers(pendingModifiers))
    // A gap box between the label's own views would stay when the button is gone.
    if button.leading.contains(.absent) { parents[stack].automaticGap = nil }
    var labelEdges: [RemoteSpacingEdges] = []
    swap(&parents[stack].childEdges, &labelEdges)
    parents[stack].buttonModifiers = pendingModifiers.count
    try write(label)
    swap(&parents[stack].childEdges, &labelEdges)
    parents[stack].automaticGap = automaticGap
    parents[stack].buttonModifiers = buttonModifiers

    try addChild(
      edges: .spacingEdges(
        of: .horizontalStack, childEdges: labelEdges, modifiedBy: childModifiers(pendingModifiers)),
      startingAt: bodyIndex)
  }

  /// `modifiers` without those of the button whose label is being written. In the box of an aligned
  /// frame, which applies them itself, only the scroll: a scroll view adds it inside its frames.
  func childModifiers(_ modifiers: [RemoteModifierElement]) -> [RemoteModifierElement] {
    if parents.last?.isAlignedFrame == true {
      return modifiers.filter { if case .scroll = $0 { true } else { false } }
    }
    return Array(modifiers.dropFirst(parents.last?.buttonModifiers ?? 0))
  }

  /// The gap, in pixels, a row writes as leading padding on the child written next; `nil` for none.
  var pendingRowGap: Float? {
    guard let row = parents.indices.last, parents[row].children > 0, parents[row].rowGap > 0
    else { return nil }

    return parents[row].rowGap
  }

  /// The modifiers the built-in view being written applies, leaving none for its children.
  ///
  /// A child of a row after the first also takes the row's gap, as leading padding outside its
  /// own modifiers. A row writes its spacing this way rather than as `spacedBy`, because a
  /// weighted row measures its children without the gaps and adds them as it places them (as
  /// AndroidX's reference player does), so flexible children would push the last one out by the
  /// total gap.
  func takeModifiers() -> [RemoteModifierElement] {
    var modifiers = pendingModifiers
    pendingModifiers = []
    if let gap = pendingRowGap {
      modifiers.insert(.padding(RemoteEdgeInsets(leading: RemoteFloat(gap / displayScale))), at: 0)
    }
    if let parent = parents.indices.last { parents[parent].children += 1 }
    return modifiers
  }

  /// `content` on a rounded background that does not clip it, as SwiftUI's `background(_:in:)`:
  /// a box whose only modifier is the draw-behind marker, with `content` as its child. The
  /// modifiers outside the background (padding, frame, weight) go on a box around that, so the
  /// background always draws over a component with no padding of its own.
  func writeRoundedBackground(
    _ color: RemoteColor, cornerRadius: Double, content: some RemoteView
  ) throws(RemoteEncodingError) {
    let background = RoundedBackgroundBox(
      drawBehind: DrawBehind(color: color, cornerRadius: try pixels(cornerRadius)), content: content
    )
    try writeInOuterBox(alignment: waitingFramePlacing, content: background)
  }

  /// `content`, with the modifiers waiting for it (and a row's gap) on a box around it rather than
  /// on it: for a component whose own modifiers would change what it draws, or that a player lays
  /// out without them (a `StateLayout`). Without modifiers, `content` alone.
  func writeInOuterBox(
    alignment: RemoteAlignment = .center, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    // A row's gap is padding too, so a later child of a row gets the outer box for it.
    if pendingModifiers.isEmpty, pendingRowGap == nil { return try write(content) }
    try writeAlignedBox(alignment: alignment, kind: .wrapper, content: content)
  }

  /// `content` in a box that places it at `alignment`.
  func writeAlignedBox(
    alignment: RemoteAlignment, kind: ParentKind, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    try writeLayout(.boxLayout(box(at: alignment)), kind: kind, content: content)
  }

  func box(at alignment: RemoteAlignment) -> BoxLayout {
    BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: alignment.horizontal.wire,
      verticalPositioning: alignment.vertical.wire)
  }

  /// A box that fills the space it is offered on every axis its frame does not fix, painted
  /// `background`: a ``RemoteColor`` used as a view.
  func writeFillingBox(background: RemoteColor) throws(RemoteEncodingError) {
    try withModifier(.background(background, .rectangle)) { () throws(RemoteEncodingError) in
      try withFillOnFreeAxes { () throws(RemoteEncodingError) in
        try writeBox(kind: .leaf)
      }
    }
  }

  func writeBox(kind: ParentKind) throws(RemoteEncodingError) {
    let layout = BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: BoxLayout.start, verticalPositioning: BoxLayout.top)
    try writeLayout(.boxLayout(layout), kind: kind, content: EmptyRemoteView())
  }

  /// Runs `body`, in the boxes of its aligned frames, with a fill on each axis the waiting frames
  /// leave free. A fill is innermost, so a frame or weight from outside still decides the size.
  func withFillOnFreeAxes(_ body: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    try inAlignedFrames(isImage: false) { () throws(RemoteEncodingError) in
      var fixed = pendingFrameAxes { _ in true }
      let isWeighted = pendingModifiers.contains { modifier in
        if case .flexWeight = modifier { true } else { false }
      }
      if isWeighted, let weightAxisIsWidth = Self.stackAxisIsWidth(parents.last?.kind) {
        // A flex weight sizes its stack's axis.
        if weightAxisIsWidth { fixed.width = true } else { fixed.height = true }
      }
      if fixed.width && fixed.height { return try body() }
      try withModifier(
        .frame(width: fixed.width ? nil : .fill(1), height: fixed.height ? nil : .fill(1)), body)
    }
  }

  /// The axes a waiting `.frame` modifier sets with a length `counts` accepts.
  func pendingFrameAxes(counting counts: (RemoteModifierElement.Length) -> Bool)
    -> (width: Bool, height: Bool)
  {
    var axes = (width: false, height: false)
    for case .frame(let width, let height, _, _) in pendingModifiers {
      axes.width = axes.width || width.map(counts) == true
      axes.height = axes.height || height.map(counts) == true
    }
    return axes
  }
}
