#if canImport(UIKit)
  import CoreText
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif
  #if canImport(RcPlayerAppleFonts)
    import RcPlayerAppleFonts
  #endif
  import UIKit

  /// Everything a `NativeCanvasView` draw depends on, compared exactly so no change is missed.
  ///
  /// Images are compared by identity, and only those a command references. The key holds the
  /// images themselves rather than `ObjectIdentifier`s so a freed image's address cannot be reused
  /// by a new one and read as unchanged.
  private struct NativeCanvasRenderKey: Equatable {
    let commands: [NativeDrawCommand]
    let images: [Int: UIImage]
    let fontNames: [Int: String]

    init(commands: [NativeDrawCommand], images: [Int: UIImage], fontNames: [Int: String]) {
      self.commands = commands
      var referenced: [Int: UIImage] = [:]
      for command in commands {
        // A `DrawToBitmap` target starts from its declared image, so that image is read too.
        if let id = command.image?.imageID ?? command.textureImageID
          ?? command.offscreenTarget?.bitmapID,
          let image = images[id]
        {
          referenced[id] = image
        }
      }
      self.images = referenced
      self.fontNames = fontNames
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.commands == rhs.commands && lhs.fontNames == rhs.fontNames
        && lhs.images.count == rhs.images.count
        && lhs.images.allSatisfy { id, image in rhs.images[id] === image }
    }
  }

  /// A component target a canvas's redirects have entered: the bitmap it draws into, and the
  /// component a `DrawContent` inside it draws.
  private struct NativeCanvasComponentTarget {
    let bitmapID: Int
    let component: NativeComponentView?
  }

  final class NativeCanvasView: UIView {
    private var commands: [NativeDrawCommand]
    private var images: [Int: UIImage]
    private var fontNames: [Int: String]
    /// What the view last drew: `setNeedsDisplay()` runs only when the next update differs.
    private var rendered: NativeCanvasRenderKey
    /// The circle strings this canvas typeset, reused while they are unchanged.
    let typesetCircleStrings = NativeTextOnCircle.TypesetStringCache()
    /// The bitmaps `DrawToBitmap` commands draw into: the document view's pool, shared by every
    /// canvas in its tree and kept between draws.
    private let offscreenTargets: NativeOffscreenTargets
    var documentScale: CGFloat = 1 {
      didSet { if documentScale != oldValue { setNeedsDisplay() } }
    }
    var fontCompatibility: RemoteComposeAppleFontCompatibility = .standard {
      didSet { if fontCompatibility != oldValue { setNeedsDisplay() } }
    }
    /// The component this canvas draws for: the one a component offscreen target or `DrawContent`
    /// that names no component means, as the reference's `mLastComponent` is the component painting.
    weak var owner: NativeComponentView?
    /// Set when this canvas draws a component's custom visibility animation in its parent, in the
    /// parent's space: the component the function's `DrawContent` draws, and the one it means by
    /// "the active component".
    private(set) weak var animatingComponent: NativeComponentView?
    /// Whether the animating component is drawn as it is rather than through commands: an `after`
    /// exit holding, or a function that is undefined or cannot be evaluated.
    private var drawsAnimatingComponentAsItIs = false
    /// The component this canvas means when a target or `DrawContent` names none.
    private var activeComponent: NativeComponentView? { animatingComponent ?? owner }

    init(
      commands: [NativeDrawCommand], images: [Int: UIImage], fontNames: [Int: String],
      offscreenTargets: NativeOffscreenTargets
    ) {
      self.commands = commands
      self.images = images
      self.fontNames = fontNames
      self.offscreenTargets = offscreenTargets
      rendered = NativeCanvasRenderKey(commands: commands, images: images, fontNames: fontNames)
      super.init(frame: .zero)
      isOpaque = false
      backgroundColor = .clear
      contentMode = .redraw
      isUserInteractionEnabled = false
      accessibilityIdentifier = "rc-native-canvas"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("init(coder:) is not supported")
    }

    func update(
      commands: [NativeDrawCommand], images: [Int: UIImage], fontNames: [Int: String]
    ) {
      let next = NativeCanvasRenderKey(commands: commands, images: images, fontNames: fontNames)
      self.commands = commands
      self.images = images
      self.fontNames = fontNames
      // A canvas that draws components shows what they display now, which its commands do not
      // capture, so it redraws with every frame.
      guard next != rendered || drawsComponents else { return }
      rendered = next
      setNeedsDisplay()
    }

    /// Shows `component`'s custom visibility animation for this frame: `commands`, the function's
    /// drawing in this canvas's space, or the component as it is when `commands` is nil. An empty
    /// list draws nothing, as an `after` enter waits.
    func showVisibilityTransition(
      of component: NativeComponentView, commands: [NativeDrawCommand]?,
      images: [Int: UIImage], fontNames: [Int: String]
    ) {
      animatingComponent = component
      drawsAnimatingComponentAsItIs = commands == nil
      self.commands = commands ?? []
      self.images = images
      self.fontNames = fontNames
      rendered = NativeCanvasRenderKey(
        commands: self.commands, images: images, fontNames: fontNames)
      setNeedsDisplay()
    }

    /// Whether any command draws a component: a `DrawContent`, or a redirect into a component
    /// target.
    private var drawsComponents: Bool {
      commands.contains {
        $0.kind == NativeSwiftDrawKind.drawContent || $0.offscreenTarget?.capturesComponent == true
      }
    }

    override func draw(_ rect: CGRect) {
      guard let context = UIGraphicsGetCurrentContext() else { return }
      context.scaleBy(x: documentScale, y: documentScale)
      typesetCircleStrings.beginPass()
      if drawsAnimatingComponentAsItIs {
        // The reference paints the component itself, at its bounds in the parent.
        if let component = animatingComponent {
          component.renderContent(
            in: context, at: component.documentFrame(documentScale: documentScale).origin,
            documentScale: documentScale)
        }
        return
      }
      // A custom visibility animation's call binds its component buffers in a scope of its own
      // (`BitmapData.pushOffscreenScope`), so a nested component animating with the same function
      // and buffer does not draw over this one's.
      let scoped = animatingComponent != nil
      if scoped { offscreenTargets.pushScope() }
      defer { if scoped { offscreenTargets.popScope() } }
      // A `DrawToBitmap` sends the commands after it to an offscreen bitmap until the next one;
      // drawing returns to this canvas at the end of the node's commands, as the CMP player's
      // draw-target scope does. The target is pushed as UIKit's current context because text and
      // image draws go through `UIGraphicsGetCurrentContext()` rather than the context passed.
      // A target that cannot be allocated drops its commands rather than drawing them here.
      var redirect = NativeOffscreenRedirect.canvas
      var componentTargets: [NativeCanvasComponentTarget] = []
      for command in commands {
        switch command.kind {
        case NativeSwiftDrawKind.drawToBitmap:
          if case .offscreen = redirect { UIGraphicsPopContext() }
          redirect = self.redirect(to: command.offscreenTarget, targets: &componentTargets)
          if case .offscreen(let target) = redirect { UIGraphicsPushContext(target) }
        case NativeSwiftDrawKind.drawContent:
          switch redirect {
          case .canvas: drawContent(command, in: context, target: componentTargets.last)
          case .offscreen(let target):
            drawContent(command, in: target, target: componentTargets.last)
          case .dropped: break
          }
        default:
          switch redirect {
          case .canvas: draw(command, in: context)
          case .offscreen(let target): draw(command, in: target)
          case .dropped: break
          }
        }
      }
      if case .offscreen = redirect { UIGraphicsPopContext() }
    }

    /// Where drawing goes after a `DrawToBitmap`, as `DrawToBitmap.paint` decides.
    ///
    /// A target that captures a component — a component offscreen buffer, or a redirect naming a
    /// component — is pushed on `targets`; a buffer is sized to its component: the one its payload
    /// names, else the redirect's, else the active one (`BitmapData.ensureOffscreenBitmap`). The
    /// component `DrawContent` then draws is the redirect's, else the active one. The redirect back
    /// to bitmap 0 leaves the innermost component target and resumes the one enclosing it, without
    /// erasing it, or returns to the canvas.
    private func redirect(
      to target: NativeSwiftOffscreenTargetSnapshot?,
      targets: inout [NativeCanvasComponentTarget]
    ) -> NativeOffscreenRedirect {
      guard let target else { return .canvas }
      if target.returnsToCanvas {
        guard targets.popLast() != nil, let enclosing = targets.last else { return .canvas }
        return offscreenTargets.resume(enclosing.bitmapID)
      }
      let seed = images[target.bitmapID]?.cgImage
      guard target.capturesComponent else { return offscreenTargets.begin(target, seed: seed) }
      let captured = target.capturedComponentID.flatMap(componentView(withID:))
      let buffered =
        target.bufferComponentID == NativeSwiftComponentOffscreenBuffer.activeComponent
        ? nil : componentView(withID: target.bufferComponentID)
      let drawn = captured ?? activeComponent
      let sized = (buffered ?? drawn)?.documentFrame(documentScale: documentScale)
      let size = sized.flatMap {
        NativeSwiftComponentOffscreenBuffer.size(
          x: Float($0.minX), y: Float($0.minY), width: Float($0.width), height: Float($0.height))
      }
      targets.append(NativeCanvasComponentTarget(bitmapID: target.bitmapID, component: drawn))
      return offscreenTargets.begin(target, seed: seed, componentSize: size)
    }

    /// `DrawContent`: inside a component target, the target's component at the target's origin —
    /// its pixel-aligned bounds' corner (`DrawContent.paint`'s offscreen root). Otherwise, in a
    /// custom visibility animation, the animating component at its bounds in the parent, clipped to
    /// them in a layer at the paint's alpha, as `DrawContent` composites an animating component.
    /// Anywhere else it draws nothing: the component views draw a component's own content.
    private func drawContent(
      _ command: NativeDrawCommand, in context: CGContext, target: NativeCanvasComponentTarget?
    ) {
      if let target {
        guard let component = target.component else { return }
        let frame = component.documentFrame(documentScale: documentScale)
        let offset = CGPoint(
          x: frame.minX - frame.minX.rounded(.down), y: frame.minY - frame.minY.rounded(.down))
        component.renderContent(in: context, at: offset, documentScale: documentScale)
        return
      }
      guard let component = animatingComponent else { return }
      let frame = component.documentFrame(documentScale: documentScale)
      context.saveGState()
      context.clip(to: frame)
      context.setAlpha(command.alpha)
      context.beginTransparencyLayer(in: frame, auxiliaryInfo: nil)
      component.renderContent(in: context, at: frame.origin, documentScale: documentScale)
      context.endTransparencyLayer()
      context.restoreGState()
    }

    /// The component `id` names anywhere in this canvas's document.
    private func componentView(withID id: Int) -> NativeComponentView? {
      (owner ?? animatingComponent)?.rootComponentView.descendant(withID: id)
    }

    private func draw(_ command: NativeDrawCommand, in context: CGContext) {
      let v = command.values
      context.setAlpha(command.alpha)
      context.setStrokeColor(command.color.cgColor)
      context.setFillColor(command.color.cgColor)
      NativeGraphicsState.apply(
        to: context,
        strokeWidth: command.strokeWidth,
        strokeCap: command.strokeCap,
        strokeJoin: command.strokeJoin,
        blendMode: command.blendMode)
      // Filter quality is paint state, so a command that does not name one takes the reference
      // default rather than whatever the previous command left behind.
      context.interpolationQuality = command.interpolationQuality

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
          context, to: NativePathBuilder.make(command.path), winding: command.pathWinding,
          regionOp: v.first.map { Int($0) } ?? NativeSwiftClipRegionOp.intersect)
      case NativeSwiftDrawKind.rect:
        paint(CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]), command, context)
      case NativeSwiftDrawKind.oval:
        paintEllipse(
          CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1]), command, context)
      case NativeSwiftDrawKind.circle:
        paintEllipse(
          CGRect(x: v[0] - v[2], y: v[1] - v[2], width: v[2] * 2, height: v[2] * 2), command,
          context)
      case NativeSwiftDrawKind.line:
        let path = CGMutablePath()
        path.move(to: CGPoint(x: v[0], y: v[1]))
        path.addLine(to: CGPoint(x: v[2], y: v[3]))
        // DrawLine is a stroke regardless of the paint style: a fill of an open path draws nothing.
        paint(path, command, context, forceStroke: true)
      case NativeSwiftDrawKind.roundRect:
        let rect = CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
        let radii = NativeGraphicsState.clampedCornerRadii(
          in: rect, cornerWidth: v[4], cornerHeight: v[5])
        let path = UIBezierPath(roundedRect: rect, cornerRadius: max(radii.width, radii.height))
        paint(path.cgPath, command, context)
      case NativeSwiftDrawKind.arc, NativeSwiftDrawKind.sector: drawArc(command, context)
      case NativeSwiftDrawKind.text: drawText(command)
      case NativeSwiftDrawKind.textOnCircle: drawTextOnCircle(command, context)
      case NativeSwiftDrawKind.path, NativeSwiftDrawKind.tweenPath:
        paint(
          NativePathBuilder.make(command.path), command, context,
          fillRule: NativeGraphicsState.fillRule(command.pathWinding))
      case NativeSwiftDrawKind.bitmap: drawImage(command, context)
      default: break
      }
    }

    private func paint(_ rect: CGRect, _ command: NativeDrawCommand, _ context: CGContext) {
      paint(CGPath(rect: rect, transform: nil), command, context)
    }

    private func paintEllipse(_ rect: CGRect, _ command: NativeDrawCommand, _ context: CGContext) {
      paint(CGPath(ellipseIn: rect, transform: nil), command, context)
    }

    private func paint(
      _ path: CGPath,
      _ command: NativeDrawCommand,
      _ context: CGContext,
      fillRule: CGPathFillRule = .winding,
      forceStroke: Bool = false
    ) {
      let isStroke = command.isStroke || forceStroke
      // Destination leaves the existing buffer unchanged, but must not suppress ordered
      // transforms, clipping, or save/restore commands around the draw.
      guard command.blendMode != NativeSwiftPaintBlendMode.destination else { return }
      // Component-value expressions are resolved before UIKit performs its intrinsic-size pass, so
      // a background path built from them is stale in whichever dimension layout later decided.
      // The owning component has the final bounds now; use them for this background case and let
      // the component's rounded clip preserve its shape.
      //
      // Either dimension can be the stale one, and both can be at once. This originally required
      // the width to match and only rescued a stale height, which covered a wrap-content component
      // whose height had not been measured yet. A component that is stale in width as well fell
      // straight through to the pre-layout path: on the catalog corpus that drew `button-filled`
      // and its filled siblings at roughly half size, anchored at the right origin, while the
      // label drawn over them sat at full scale.
      //
      // The origin still has to match. That is what separates a background whose size layout has
      // not yet decided from a shape genuinely inset within its component, which must be left
      // alone.
      let pathBounds = path.boundingBoxOfPath
      let isDeferredComponentBackground =
        !isStroke && command.usesComponentGeometry
        && abs(pathBounds.minX - bounds.minX) <= 1 && abs(pathBounds.minY - bounds.minY) <= 1
        && (abs(pathBounds.width - bounds.width) > 1 || abs(pathBounds.height - bounds.height) > 1)
      let isDeferredShaderBackground =
        !isStroke && (command.textureImageID != nil || command.gradient != nil)
        && (pathBounds.width <= 0 || pathBounds.height <= 0) && !bounds.isEmpty
      let effectivePath =
        isDeferredComponentBackground || isDeferredShaderBackground
        ? CGPath(rect: bounds, transform: nil) : path
      context.addPath(effectivePath)
      // A texture names any bitmap, a `DrawToBitmap` target or component buffer included, which
      // shows what it holds now, as `drawImage` reads one.
      if let textureImageID = command.textureImageID,
        let image = offscreenTargets.image(textureImageID) ?? images[textureImageID]?.cgImage
      {
        context.saveGState()
        if isStroke { context.replacePathWithStrokedPath() }
        context.clip(using: isStroke ? .winding : fillRule)
        NativeTexturePolicy.paint(
          image: image,
          transform: command.textureTransform,
          tileModeX: command.textureTileModeX,
          tileModeY: command.textureTileModeY,
          in: context)
        context.restoreGState()
        return
      }
      guard let gradient = command.gradient else {
        context.drawPath(
          using: isStroke ? .stroke : (fillRule == .evenOdd ? .eoFill : .fill))
        return
      }
      context.saveGState()
      if isStroke { context.replacePathWithStrokedPath() }
      context.clip(using: isStroke ? .winding : fillRule)
      NativeGradientRenderer.draw(gradient, in: context)
      context.restoreGState()
    }

    private func drawArc(_ command: NativeDrawCommand, _ context: CGContext) {
      let v = command.values
      let center = CGPoint(x: (v[0] + v[2]) / 2, y: (v[1] + v[3]) / 2)
      let radius = min(v[2] - v[0], v[3] - v[1]) / 2
      let start = v[4] * .pi / 180
      let end = (v[4] + v[5]) * .pi / 180
      if command.kind == NativeSwiftDrawKind.sector { context.move(to: center) }
      context.addArc(
        center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
      if command.kind == NativeSwiftDrawKind.sector { context.closePath() }
      let path = context.path
      context.beginPath()
      if let path { paint(path, command, context) }
    }

    private func drawText(_ command: NativeDrawCommand) {
      guard command.blendMode != NativeSwiftPaintBlendMode.destination else { return }
      guard command.text != nil, let context = UIGraphicsGetCurrentContext() else { return }
      let font = NativeTextAttributes.font(
        for: command, scale: 1, fontNames: fontNames, fontCompatibility: fontCompatibility)
      let attributed = NativeTextAttributes.string(
        for: command, font: font, scale: 1,
        layoutDirection: effectiveUserInterfaceLayoutDirection)
      let line = CTLineCreateWithAttributedString(attributed)
      var ascent: CGFloat = 0
      var descent: CGFloat = 0
      var leading: CGFloat = 0
      let width = CGFloat(
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
      let height = ascent + descent + leading
      let panX = command.values[2]
      let panY = command.values[3]
      let x = command.values[0] - width * ((panX + 1) / 2)
      // A NaN panY is the reference's "no vertical pan": the y given is the baseline.
      let baseline =
        panY.isNaN ? command.values[1] : command.values[1] - height * ((panY + 1) / 2)
      context.saveGState()
      context.textMatrix = .identity
      context.translateBy(x: 0, y: baseline * 2)
      context.scaleBy(x: 1, y: -1)
      context.textPosition = CGPoint(x: x, y: baseline)
      CTLineDraw(line, context)
      context.restoreGState()
    }

    /// Draws a `DrawTextOnCircle`: the string typeset as `drawText` does, laid on its circle.
    private func drawTextOnCircle(_ command: NativeDrawCommand, _ context: CGContext) {
      guard command.blendMode != NativeSwiftPaintBlendMode.destination,
        let circle = command.textOnCircle, let text = command.text, !text.isEmpty
      else { return }
      let font = NativeTextAttributes.font(
        for: command, scale: 1, fontNames: fontNames, fontCompatibility: fontCompatibility)
      let string = NativeTextAttributes.circleString(
        for: command, font: font, layoutDirection: effectiveUserInterfaceLayoutDirection)
      NativeTextOnCircle.draw(typesetCircleStrings.typeset(string), along: circle, in: context)
    }

    private func drawImage(_ command: NativeDrawCommand, _ context: CGContext) {
      guard
        command.blendMode != NativeSwiftPaintBlendMode.destination,
        let draw = command.image,
        // A bitmap a `DrawToBitmap` drew into shows what it holds now.
        let source = offscreenTargets.image(draw.imageID) ?? images[draw.imageID]?.cgImage,
        let cropped = source.cropping(to: draw.source(in: source))
      else { return }
      let destination = NativeImageGeometry.destination(
        source: draw.source(in: source),
        destination: draw.destination,
        scaleType: draw.scaleType,
        scaleFactor: draw.scaleFactor)
      guard !destination.isEmpty else { return }
      context.saveGState()
      context.clip(to: draw.destination)
      UIImage(cgImage: cropped, scale: 1, orientation: .up).draw(
        in: destination,
        blendMode: NativeGraphicsState.blendMode(command.blendMode),
        alpha: 1)
      context.restoreGState()
    }

  }
#endif
