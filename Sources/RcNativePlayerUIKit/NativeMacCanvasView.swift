#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import CoreText
#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif
#if canImport(RcPlayerAppleFonts)
  import RcPlayerAppleFonts
#endif

extension NSColor {
  /// The color for an ARGB value as a document stores it.
  convenience init(remoteComposeARGB argb: Int32) {
    let value = UInt32(bitPattern: argb)
    self.init(
      red: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
      blue: CGFloat(value & 0xff) / 255, alpha: CGFloat((value >> 24) & 0xff) / 255)
  }
}

typealias NativeMacDrawCommand = NativeSwiftDrawCommandSnapshot
typealias NativeMacPathCommand = NativeSwiftPathElementSnapshot

final class NativeMacCanvasView: NSView {
  private(set) var commands: [NativeSwiftDrawCommandSnapshot]
  let images: [Int: NSImage]
  /// The face every label uses under the conformance lane (Ahem), so canvas text measures the same.
  ///
  /// Canvas text has no family of its own to look up in the registry's `fontNames`: the core skips
  /// the paint's typeface command, so a draw-command snapshot carries no family ID. UIKit's canvas
  /// looks one up with the default style's family (-1), which never matches.
  let conformanceFontName: String?
  /// The bitmaps `DrawToBitmap` commands draw into: the document view's pool, shared by every
  /// canvas in its tree and kept between draws.
  private let offscreenTargets: NativeOffscreenTargets
  /// The circle strings this canvas typeset, reused while they are unchanged.
  let typesetCircleStrings = NativeTextOnCircle.TypesetStringCache()
  nonisolated override var isFlipped: Bool { true }
  init(
    commands: [NativeSwiftDrawCommandSnapshot], images: [Int: NSImage], conformanceFontName: String?,
    offscreenTargets: NativeOffscreenTargets
  ) {
    self.commands = commands
    self.images = images
    self.conformanceFontName = conformanceFontName
    self.offscreenTargets = offscreenTargets
    super.init(frame: .zero)
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  /// A newer frame's commands for the same component. Skips redrawing when the resolved commands
  /// are unchanged (including NaN sentinels such as `DrawTextAnchored`'s unset `panY`), unless the
  /// canvas writes or reads a shared offscreen target whose pixels another component may have
  /// updated.
  func update(commands: [NativeSwiftDrawCommandSnapshot]) {
    let usesOffscreenTarget =
      offscreenTargets.hasAnyTarget
      && commands.contains { command in
        command.offscreenTarget != nil
          || (command.image.map { offscreenTargets.contains($0.imageID) } ?? false)
          || (command.textureImageID.map { offscreenTargets.contains($0) } ?? false)
      }
    guard usesOffscreenTarget || self.commands != commands else { return }
    self.commands = commands
    needsDisplay = true
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    typesetCircleStrings.beginPass()
    // A `DrawToBitmap` sends the commands after it to an offscreen bitmap until the next one;
    // drawing returns to this canvas at the end of the node's commands, as the CMP player's
    // draw-target scope does. The target becomes AppKit's current context, flipped as this view
    // is, because image draws go through `NSGraphicsContext.current` rather than the context
    // passed. A target that cannot be allocated drops its commands rather than drawing them here.
    var redirect = NativeOffscreenRedirect.canvas
    for command in commands {
      guard command.kind == NativeSwiftDrawKind.drawToBitmap else {
        switch redirect {
        case .canvas: draw(command, context)
        case .offscreen(let target): draw(command, target)
        case .dropped: break
        }
        continue
      }
      if case .offscreen = redirect { NSGraphicsContext.restoreGraphicsState() }
      redirect =
        command.offscreenTarget.map { next in
          offscreenTargets.begin(next, seed: images[next.bitmapID].flatMap { Self.cgImage($0) })
        } ?? NativeOffscreenRedirect.canvas
      if case .offscreen(let target) = redirect {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: target, flipped: true)
      }
    }
    if case .offscreen = redirect { NSGraphicsContext.restoreGraphicsState() }
  }

  private func draw(_ command: NativeMacDrawCommand, _ context: CGContext) {
    let v = [
      command.first, command.second, command.third, command.fourth, command.fifth, command.sixth,
    ].map(CGFloat.init)
    let color = NSColor(remoteComposeARGB: command.color).cgColor
    context.setAlpha(CGFloat(command.alpha))
    context.setFillColor(color)
    context.setStrokeColor(color)
    NativeGraphicsState.apply(
      to: context, strokeWidth: CGFloat(command.strokeWidth), strokeCap: command.strokeCap,
      strokeJoin: command.strokeJoin, blendMode: command.blendMode)
    // DESTINATION leaves the buffer unchanged, so a draw under it paints nothing (UIKit's canvas
    // skips it the same way). Kinds 0-8 are matrix, clip and save/restore state, which must still
    // apply; every kind from 10 up is a draw.
    if command.kind >= NativeSwiftDrawKind.rect,
      command.blendMode == NativeSwiftPaintBlendMode.destination
    {
      return
    }
    switch command.kind {
    case NativeSwiftDrawKind.matrixSave: context.saveGState()
    case NativeSwiftDrawKind.matrixRestore: context.restoreGState()
    case NativeSwiftDrawKind.matrixTranslate: context.translateBy(x: v[0], y: v[1])
    case NativeSwiftDrawKind.matrixScale:
      let pivot = CGPoint(x: v[2].isNaN ? 0 : v[2], y: v[3].isNaN ? 0 : v[3])
      context.translateBy(x: pivot.x, y: pivot.y)
      context.scaleBy(x: v[0], y: v[1])
      context.translateBy(x: -pivot.x, y: -pivot.y)
    case NativeSwiftDrawKind.matrixRotate:
      let pivot = CGPoint(x: v[1].isNaN ? 0 : v[1], y: v[2].isNaN ? 0 : v[2])
      context.translateBy(x: pivot.x, y: pivot.y)
      context.rotate(by: v[0] * .pi / 180)
      context.translateBy(x: -pivot.x, y: -pivot.y)
    case NativeSwiftDrawKind.matrixSkew:
      context.concatenate(CGAffineTransform(a: 1, b: v[1], c: v[0], d: 1, tx: 0, ty: 0))
    case NativeSwiftDrawKind.matrixFromPath:
      // The core measured the path; its six values are the affine matrix, in this order.
      context.concatenate(
        CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]))
    case NativeSwiftDrawKind.clipRect:
      context.clip(to: CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]))
    case NativeSwiftDrawKind.clipPath:
      NativeGraphicsState.clip(
        context, to: path(command.path), winding: command.pathWinding,
        regionOp: command.values.first.map { Int($0) } ?? NativeSwiftClipRegionOp.intersect)
    case NativeSwiftDrawKind.rect:
      paint(
        CGPath(
          rect: CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]), transform: nil),
        command, context)
    case NativeSwiftDrawKind.oval:
      paint(
        CGPath(
          ellipseIn: CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]),
          transform: nil), command, context)
    case NativeSwiftDrawKind.circle:
      paint(
        CGPath(
          ellipseIn: CGRect(x: v[0] - v[2], y: v[1] - v[2], width: v[2] * 2, height: v[2] * 2),
          transform: nil), command, context)
    case NativeSwiftDrawKind.line:
      let path = CGMutablePath()
      path.move(to: CGPoint(x: v[0], y: v[1]))
      path.addLine(to: CGPoint(x: v[2], y: v[3]))
      // DrawLine is a stroke operation regardless of the current paint style: an open path has no
      // fill area. It still goes through `paint` so a gradient shader strokes it, as in UIKit.
      paint(path, command, context, forceStroke: true)
    case NativeSwiftDrawKind.roundRect:
      paint(
        NativeGraphicsState.roundedRectPath(
          CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]),
          cornerWidth: v[4], cornerHeight: v[5]), command,
        context)
    case NativeSwiftDrawKind.arc, NativeSwiftDrawKind.sector:
      let center = CGPoint(x: (v[0] + v[2]) / 2, y: (v[1] + v[3]) / 2)
      let path = CGMutablePath()
      if command.kind == NativeSwiftDrawKind.sector { path.move(to: center) }
      path.addArc(
        center: center, radius: min(v[2] - v[0], v[3] - v[1]) / 2, startAngle: v[4] * .pi / 180,
        endAngle: (v[4] + v[5]) * .pi / 180, clockwise: false)
      if command.kind == NativeSwiftDrawKind.sector { path.closeSubpath() }
      paint(path, command, context)
    case NativeSwiftDrawKind.text: drawText(command, context)
    case NativeSwiftDrawKind.textOnCircle: drawTextOnCircle(command, context)
    case NativeSwiftDrawKind.textOnPath: drawTextOnPath(command, context)
    case NativeSwiftDrawKind.path, NativeSwiftDrawKind.tweenPath:
      paint(path(command.path), command, context)
    case NativeSwiftDrawKind.bitmap: drawImage(command, context)
    default: break
    }
  }

  private func paint(
    _ path: CGPath, _ command: NativeMacDrawCommand, _ context: CGContext,
    forceStroke: Bool = false
  ) {
    let stroke = command.stroke || forceStroke
    if let imageID = command.textureImageID, let image = images[imageID], !stroke {
      context.saveGState()
      context.addPath(path)
      context.clip(using: NativeGraphicsState.fillRule(command.pathWinding))
      // `respectFlipped` because this view is flipped: without it the texture paints upside down.
      // Fraction 1 because the paint alpha is already the context's alpha (`draw` sets it).
      image.draw(
        in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
        hints: nil)
      context.restoreGState()
      return
    }
    context.addPath(path)
    let fillRule: CGPathFillRule =
      command.pathWinding == NativeSwiftPathWinding.evenOdd ? .evenOdd : .winding
    // A gradient shader paints inside the shape, or inside its stroke outline, as UIKit's canvas
    // does. Without this every gradient drew as the paint's flat colour.
    if let gradient = command.gradient {
      context.saveGState()
      if stroke { context.replacePathWithStrokedPath() }
      context.clip(using: stroke ? .winding : fillRule)
      NativeGradientRenderer.draw(Self.gradient(gradient), in: context)
      context.restoreGState()
      return
    }
    context.drawPath(using: stroke ? .stroke : (fillRule == .evenOdd ? .eoFill : .fill))
  }

  /// The renderer's gradient for a decoded shader, its colours in sRGB as the reference's are.
  private static func gradient(_ snapshot: NativeSwiftGradientSnapshot) -> NativeGradient {
    NativeGradient(
      kind: snapshot.kind,
      colors: snapshot.colorsARGB.map { argb in
        CGColor(
          srgbRed: CGFloat((argb >> 16) & 0xff) / 255, green: CGFloat((argb >> 8) & 0xff) / 255,
          blue: CGFloat(argb & 0xff) / 255, alpha: CGFloat((argb >> 24) & 0xff) / 255)
      },
      stops: snapshot.stops.map { CGFloat($0) },
      values: snapshot.values.map { CGFloat($0) },
      tileMode: snapshot.tileMode)
  }

  private func drawImage(_ command: NativeMacDrawCommand, _ context: CGContext) {
    // The source rectangle is in bitmap pixels from the top-left, as AndroidX and UIKit read it.
    // NSImage's `from:` rectangle is in points from the bottom-left, so crop the pixels instead and
    // draw the cropped image whole. A bitmap a `DrawToBitmap` drew into shows what it holds now.
    guard let draw = command.image,
      let bitmap = offscreenTargets.image(draw.imageID)
        ?? images[draw.imageID].flatMap({ Self.cgImage($0) })
    else { return }
    let source =
      draw.sourceIsWholeBitmap
      ? NSRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height)
      : NSRect(
        x: CGFloat(draw.sourceLeft), y: CGFloat(draw.sourceTop),
        width: CGFloat(draw.sourceRight - draw.sourceLeft),
        height: CGFloat(draw.sourceBottom - draw.sourceTop))
    let destination = NSRect(
      x: CGFloat(draw.destinationLeft), y: CGFloat(draw.destinationTop),
      width: CGFloat(draw.destinationRight - draw.destinationLeft),
      height: CGFloat(draw.destinationBottom - draw.destinationTop))
    guard let cropped = bitmap.cropping(to: source) else { return }
    // AndroidX clips every image scaling mode to the declared destination. Crop may deliberately
    // overflow it, while a malformed or fixed draw must never leak outside it.
    context.saveGState()
    context.clip(to: destination)
    let target = NativeImageGeometry.destination(
      source: source, destination: destination, scaleType: draw.scaleType,
      scaleFactor: CGFloat(draw.scaleFactor))
    // The paint's filter quality, bilinear when it named none, as the reference players filter;
    // Core Graphics' own interpolation at that level draws it. NSImage takes its interpolation
    // from the hint rather than the context, so both are set.
    let quality = NativeTexturePolicy.interpolationQuality(
      forFilterQuality: command.filterQuality)
    context.interpolationQuality = quality
    // Fraction 1: the paint alpha is already the context's alpha, as it is for UIKit's image draw.
    NSImage(cgImage: cropped, size: target.size).draw(
      in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
      hints: [.interpolation: NSNumber(value: Self.imageInterpolation(quality).rawValue)])
    context.restoreGState()
  }

  /// AppKit's name for a Core Graphics interpolation quality.
  private static func imageInterpolation(
    _ quality: CGInterpolationQuality
  ) -> NSImageInterpolation {
    switch quality {
    case CGInterpolationQuality.none: return NSImageInterpolation.none
    case .low: return .low
    case .medium: return .medium
    case .high: return .high
    default: return .default
    }
  }

  /// The pixel image behind a decoded bitmap, at its native pixel size rather than its point size.
  private static func cgImage(_ image: NSImage) -> CGImage? {
    if let bitmap = image.representations.lazy.compactMap({ $0 as? NSBitmapImageRep }).first,
      let cgImage = bitmap.cgImage
    {
      return cgImage
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
  }

  private func path(_ commands: [NativeMacPathCommand]) -> CGPath {
    let path = CGMutablePath()
    for item in commands {
      switch item.kind {
      case NativeSwiftPathCommand.move:
        path.move(to: CGPoint(x: CGFloat(item.first), y: CGFloat(item.second)))
      case NativeSwiftPathCommand.line:
        path.addLine(to: CGPoint(x: CGFloat(item.first), y: CGFloat(item.second)))
      case NativeSwiftPathCommand.quadratic, NativeSwiftPathCommand.conic:
        path.addQuadCurve(
          to: CGPoint(x: CGFloat(item.third), y: CGFloat(item.fourth)),
          control: CGPoint(x: CGFloat(item.first), y: CGFloat(item.second)))
      case NativeSwiftPathCommand.cubic:
        path.addCurve(
          to: CGPoint(x: CGFloat(item.fifth), y: CGFloat(item.sixth)),
          control1: CGPoint(x: CGFloat(item.first), y: CGFloat(item.second)),
          control2: CGPoint(x: CGFloat(item.third), y: CGFloat(item.fourth)))
      case NativeSwiftPathCommand.close: path.closeSubpath()
      default: break
      }
    }
    return path
  }

  private func drawText(_ command: NativeMacDrawCommand, _ context: CGContext) {
    guard let line = textLine(command) else { return }
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    var leading: CGFloat = 0
    let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
    let x = CGFloat(command.first) - width * ((CGFloat(command.third) + 1) / 2)
    // The vertical pan places the text's ink, as `DrawTextAnchored.getVerticalOffset` does; a
    // NaN panY (a plain `DrawText` too) keeps y as the baseline. Core Text's bounds are y-up.
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    let baseline = CGFloat(
      NativeSwiftAnchoredText.baseline(
        anchorY: command.second, panY: command.fourth,
        inkTop: Float(-ink.maxY), inkBottom: Float(-ink.minY), flags: command.textFlags))
    context.saveGState()
    context.textMatrix = .identity
    context.translateBy(x: 0, y: baseline * 2)
    context.scaleBy(x: 1, y: -1)
    context.textPosition = CGPoint(x: x, y: baseline)
    CTLineDraw(line, context)
    context.restoreGState()
  }

  /// Draws a `DrawTextOnCircle`: the string typeset as `drawText` does, laid on its circle.
  private func drawTextOnCircle(_ command: NativeMacDrawCommand, _ context: CGContext) {
    guard let circle = NativeSwiftTextOnCircle(drawing: command),
      let string = textString(command, outlinesStroke: true)
    else { return }
    NativeTextOnCircle.draw(typesetCircleStrings.typeset(string), along: circle, in: context)
  }

  /// Draws a `DrawTextOnPath`: the string typeset as `drawText` does, each glyph moved onto the
  /// path where `NativeSwiftTextOnPath` places it.
  private func drawTextOnPath(_ command: NativeMacDrawCommand, _ context: CGContext) {
    guard let layout = NativeSwiftTextOnPath(drawing: command),
      let string = textString(command, outlinesStroke: true)
    else { return }
    let typeset = typesetCircleStrings.typeset(string)
    let placements = layout.glyphs(
      lineOffsets: typeset.glyphs.map { Float($0.lineX) }, advances: typeset.advances)
    for (glyph, placement) in zip(typeset.glyphs, placements) {
      context.saveGState()
      context.translateBy(x: CGFloat(placement.x), y: CGFloat(placement.y))
      context.rotate(by: CGFloat(placement.rotationRadians))
      // CoreText draws y-up: flip so the glyph stands on its baseline.
      context.scaleBy(x: 1, y: -1)
      context.textMatrix = .identity
      // The run draws at its line x: shift so the glyph's origin is on the placement.
      context.textPosition = CGPoint(x: -glyph.lineX, y: 0)
      CTRunDraw(glyph.run, context, CFRange(location: glyph.index, length: 1))
      context.restoreGState()
    }
  }

  /// The command's string typeset in its font and colour; nil when it has no text.
  private func textLine(_ command: NativeMacDrawCommand) -> CTLine? {
    textString(command).map(CTLineCreateWithAttributedString)
  }

  /// The command's string in its font and colour, outlined for a stroke paint when
  /// `outlinesStroke`; nil when it has no text.
  private func textString(_ command: NativeMacDrawCommand, outlinesStroke: Bool = false)
    -> NSAttributedString?
  {
    guard let text = command.text, !text.isEmpty else { return nil }
    let size = max(CGFloat(command.textSize), 1)
    let font =
      conformanceFontName.flatMap { NSFont(name: $0, size: size) }
      ?? NSFont.systemFont(ofSize: size)
    let paragraph = NSMutableParagraphStyle()
    if command.textFlags & NativeSwiftDrawTextAnchoredFlag.textRTL != 0 {
      paragraph.baseWritingDirection = .rightToLeft
    }
    // Keeps the colour's alpha: `draw` already put the paint alpha on the context.
    let color = NSColor(remoteComposeARGB: command.color)
    var attributes: [NSAttributedString.Key: Any] = [
      .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
    ]
    if outlinesStroke && command.isStroke {
      attributes[.strokeColor] = color
      attributes[.strokeWidth] = NativeTextOnCircle.outlineStrokeWidth(
        strokeWidth: CGFloat(command.strokeWidth), pointSize: size)
    }
    return NSAttributedString(string: text, attributes: attributes)
  }
}

private extension NativeSwiftDrawCommandSnapshot {
  var first: Float { values[safe: 0] ?? 0 }
  var second: Float { values[safe: 1] ?? 0 }
  var third: Float { values[safe: 2] ?? 0 }
  var fourth: Float { values[safe: 3] ?? 0 }
  var fifth: Float { values[safe: 4] ?? 0 }
  var sixth: Float { values[safe: 5] ?? 0 }
  var color: Int32 { Int32(bitPattern: colorARGB) }
  var stroke: Bool { isStroke }
}

private extension NativeSwiftPathElementSnapshot {
  var first: Float { values[safe: 0] ?? 0 }
  var second: Float { values[safe: 1] ?? 0 }
  var third: Float { values[safe: 2] ?? 0 }
  var fourth: Float { values[safe: 3] ?? 0 }
  var fifth: Float { values[safe: 4] ?? 0 }
  var sixth: Float { values[safe: 5] ?? 0 }
}

#endif
