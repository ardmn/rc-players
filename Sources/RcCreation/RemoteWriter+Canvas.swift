import RcWireOperations

extension RemoteWriter {
  /// `points + length` in pixels, as a wire word.
  private func pixelWord(_ points: RemoteFloat, plus length: RemoteFloat)
    throws(RemoteEncodingError) -> Float
  {
    if let start = points.constant, let length = length.constant {
      return try Self.finite((start + length) * displayScale)
    }
    return try pixelWord(points + length)
  }

  /// `points - length` in pixels, as a wire word.
  private func pixelWord(_ points: RemoteFloat, minus length: RemoteFloat)
    throws(RemoteEncodingError) -> Float
  {
    if let start = points.constant, let length = length.constant {
      return try Self.finite((start - length) * displayScale)
    }
    return try pixelWord(points - length)
  }

  /// A canvas: `CanvasLayout`, its modifiers, `LayoutContent`, then `CanvasContent` with the
  /// drawing, in the form every player profile reads.
  func writeCanvas(_ commands: [RemoteGraphicsContext.Command]) throws(RemoteEncodingError) {
    try withFillOnFreeAxes { () throws(RemoteEncodingError) in
      let canvasID = newComponentID()
      let saved = pendingModifiers
      let modifiers = takeModifiers()
      defer { pendingModifiers = saved }

      let bodyIndex = body.count
      emit(.canvasLayout(CanvasLayout(componentId: canvasID, animationId: IdEncoding.noId)))
      try writeModifiers(modifiers)
      emit(.layoutContent(LayoutContent(componentId: newComponentID())))
      let drawingID = newComponentID()
      emit(.canvasContent(CanvasContent(componentId: drawingID)))

      if commands.contains(where: \.readsCanvasSize) {
        canvasSize = (
          drawingSize(ComponentValue.width, of: drawingID),
          drawingSize(ComponentValue.height, of: drawingID)
        )
      }
      try writeDrawing(of: commands)
      emit(.containerEnd(ContainerEnd()))
      emit(.containerEnd(ContainerEnd()))
      emit(.containerEnd(ContainerEnd()))
      try addChild(
        edges: .spacingEdges(of: .leaf, childEdges: [], modifiedBy: childModifiers(saved)),
        startingAt: bodyIndex)
    }
  }

  /// Writes the commands of one canvas, the only ones that may read its size.
  private func writeDrawing(of commands: [RemoteGraphicsContext.Command])
    throws(RemoteEncodingError)
  {
    defer { canvasSize = nil }
    var paint: [Int32]? = nil
    for command in commands {
      let words = try paintWords(command)
      if words != paint {
        emit(.paintData(PaintData(words: words)))
        paint = words
      }
      emit(try drawOperation(command))
    }
  }

  /// The id of an inline PNG, declared once (`BitmapData`).
  func bitmapID(png: [UInt8], width: Int, height: Int) -> Int32 {
    if let id = bitmapIDs[png] { return id }
    let id = newDataID()
    typealias Layout = BitmapData.BitLayout
    let widthAndType =
      UInt32(width) << Layout.widthAndTypeWidthShift
      | UInt32(bitPattern: BitmapData.typePng8888) << Layout.widthAndTypeImageTypeShift
    let heightAndEncoding =
      UInt32(height) << Layout.heightAndEncodingHeightShift
      | UInt32(bitPattern: BitmapData.encodingInline) << Layout.heightAndEncodingBitmapEncodingShift
    declare(
      .bitmapData(
        BitmapData(
          imageId: id, widthAndType: Int32(bitPattern: widthAndType),
          heightAndEncoding: Int32(bitPattern: heightAndEncoding), bitmap: png)))
    bitmapIDs[png] = id
    return id
  }

  /// The id of `path`, declared once (`PathData`) in pixels, with the non-zero winding rule.
  private func pathID(_ path: RemotePath) throws(RemoteEncodingError) -> Int32 {
    if let id = pathIDs[path] { return id }
    let words = try path.pathWords(scale: displayScale)
    let id = newDataID()
    let idAndWinding =
      UInt32(bitPattern: id) & PathData.BitLayout.idAndWindingPathIdMask
      | UInt32(bitPattern: PathData.winding) << PathData.BitLayout.idAndWindingWindingShift
    declare(
      .pathData(
        PathData(
          idAndWinding: Int32(bitPattern: idAndWinding),
          pathData: words)))
    pathIDs[path] = id
    return id
  }

  /// The id of one dimension of the open `CanvasContent`: a canvas's size without its padding.
  private func drawingSize(_ type: Int32, of drawingID: Int32) -> Int32 {
    let sizeID = newDataID()
    // Not a declaration: AndroidX finds only a component it has read (CoreDocument.java:1564-1572).
    emit(.componentValue(ComponentValue(type: type, componentId: drawingID, valueId: sizeID)))
    return sizeID
  }

  private func componentValue(_ type: Int32, _ componentID: Int32) -> Int32 {
    let id = newDataID()
    declare(.componentValue(ComponentValue(type: type, componentId: componentID, valueId: id)))
    return id
  }

  private func drawOperation(_ command: RemoteGraphicsContext.Command)
    throws(RemoteEncodingError) -> WireOperation
  {
    func box(_ rect: RemoteRect) throws(RemoteEncodingError) -> (Float, Float, Float, Float) {
      (
        try pixelWord(rect.origin.x), try pixelWord(rect.origin.y),
        try pixelWord(rect.origin.x, plus: rect.size.width),
        try pixelWord(rect.origin.y, plus: rect.size.height)
      )
    }
    switch command.shape.kind {
    case .rect(let rect):
      let (left, top, right, bottom) = try box(rect)
      return .drawRect(DrawRect(left: left, top: top, right: right, bottom: bottom))
    case .roundedRect(let rect, let cornerRadius):
      let (left, top, right, bottom) = try box(rect)
      let radius = try pixels(cornerRadius)
      return .drawRoundRect(
        DrawRoundRect(
          left: left, top: top, right: right, bottom: bottom, radiusX: radius, radiusY: radius))
    case .ellipse(let rect):
      let (left, top, right, bottom) = try box(rect)
      return .drawOval(DrawOval(left: left, top: top, right: right, bottom: bottom))
    case .circle(let center, let radius):
      return .drawCircle(
        DrawCircle(
          centerX: try pixelWord(center.x), centerY: try pixelWord(center.y),
          radius: try pixelWord(radius)))
    case .line(let start, let end):
      return .drawLine(
        DrawLine(
          x1: try pixelWord(start.x), y1: try pixelWord(start.y), x2: try pixelWord(end.x),
          y2: try pixelWord(end.y)))
    case .path(let path):
      return .drawPath(DrawPath(id: try pathID(path)))
    case .arc(let center, let radius, let startAngle, let sweep):
      return .drawArc(
        DrawArc(
          left: try pixelWord(center.x, minus: radius),
          top: try pixelWord(center.y, minus: radius),
          right: try pixelWord(center.x, plus: radius),
          bottom: try pixelWord(center.y, plus: radius),
          startAngle: try floatWord(startAngle), sweepAngle: try floatWord(sweep)))
    }
  }

  /// The `PaintData` words for `command`: its colour, style and stroke width, anti-aliased.
  private func paintWords(_ command: RemoteGraphicsContext.Command)
    throws(RemoteEncodingError) -> [Int32]
  {
    func inline(_ tag: Int32, _ value: Int32) -> Int32 {
      tag | value << PaintCommandTags.inlineValueShift
    }
    var words: [Int32] = []
    switch try color(command.color) {
    case .literal(let argb): words += [PaintCommandTags.color, argb]
    case .id(let id): words += [PaintCommandTags.colorId, id]
    }
    switch command.style {
    case .fill:
      words.append(inline(PaintCommandTags.style, PaintConstants.styleFill))
    case .stroke(let lineWidth, let cap, let join):
      words.append(inline(PaintCommandTags.style, PaintConstants.styleStroke))
      words += [
        PaintCommandTags.strokeWidth, Int32(bitPattern: try pixels(lineWidth).bitPattern),
      ]
      // Always written: a paint's state carries over from the previous draw, so a default stroke
      // after a round one would otherwise keep its round caps.
      words.append(inline(PaintCommandTags.strokeCap, cap.wire))
      words.append(inline(PaintCommandTags.strokeJoin, join.wire))
    }
    words.append(inline(PaintCommandTags.antiAlias, 1))
    return words
  }

  /// A rounded background's colour and corner radius, in pixels.
  struct DrawBehind {
    let color: RemoteColor
    let cornerRadius: Float
  }

  /// A component's drawing behind its children, in AndroidX's `drawWithContent` shape:
  /// `CanvasOperations`, the component's size bound to its `LayoutContent`, each background as a
  /// `DrawRoundRect` over that size, then `DrawContent` where the children are drawn.
  func writeDrawBehind(_ drawBehinds: [DrawBehind], contentID: Int32)
    throws(RemoteEncodingError)
  {
    guard !drawBehinds.isEmpty else { return }
    emit(.canvasOperations(CanvasOperations()))
    let width = RemoteFloat(node: .declared(componentValue(ComponentValue.width, contentID)))
    let height = RemoteFloat(node: .declared(componentValue(ComponentValue.height, contentID)))
    var paint: [Int32]? = nil
    for drawBehind in drawBehinds {
      let words = try paintWords(
        RemoteGraphicsContext.Command(
          shape: .rect(RemoteRect(x: 0, y: 0, width: 0, height: 0)), color: drawBehind.color,
          style: .fill))
      if words != paint {
        emit(.paintData(PaintData(words: words)))
        paint = words
      }
      emit(
        .drawRoundRect(
          DrawRoundRect(
            left: 0, top: 0, right: try floatWord(width), bottom: try floatWord(height),
            radiusX: drawBehind.cornerRadius, radiusY: drawBehind.cornerRadius)))
    }
    emit(.drawContent(DrawContent()))
    emit(.containerEnd(ContainerEnd()))
  }
}
