import QuartzCore

#if canImport(RcNativePlayerCore)
  @_spi(RemoteComposeController) import RcNativePlayerCore
#endif

/// A component's background, border and clips, each inset by the paddings written before it, as
/// AndroidX `ComponentModifiers.paint` paints them; shared by the UIKit and AppKit views.
struct NativeModifierDecorations {
  let background: CGColor?
  let border: CGColor?
  /// The border's width in points.
  let borderWidth: CGFloat
  /// The border's own corner radius in points, infinite for a circle; drawn at most half its
  /// shorter side.
  let borderCornerRadius: CGFloat
  /// Whether the host clips the content to the box whatever the modifiers say: a scroll or marquee.
  let clipsContentToBox: Bool
  /// The paddings written before each decoration, and the clips, from the modifier chain.
  let chain: NativeSwiftModifierChainGeometry
  /// Points per document unit of padding and clip corner radius.
  let insetScale: CGFloat
  private let maximumCanvasDimension: CGFloat
  /// Which layer draws each decoration and clip.
  let placement: Placement

  init(
    background: CGColor? = nil, border: CGColor? = nil, borderWidth: CGFloat = 0,
    borderCornerRadius: CGFloat = 0, clipsContentToBox: Bool = false,
    chain: NativeSwiftModifierChainGeometry, insetScale: CGFloat = 1,
    maximumCanvasDimension: CGFloat = CGFloat(
      RemoteComposeNativeExecutionLimits.Defaults.maximumCanvasDimension)
  ) {
    self.background = background
    self.border = border
    self.borderWidth = borderWidth
    self.borderCornerRadius = borderCornerRadius
    self.clipsContentToBox = clipsContentToBox
    self.chain = chain
    self.insetScale = insetScale
    self.maximumCanvasDimension = maximumCanvasDimension
    placement = Placement(chain: chain, hasBackground: background != nil, hasBorder: border != nil)
  }

  /// Whether this platform's view paints a border: the AppKit one does, the UIKit one not yet.
  #if canImport(UIKit)
    static let viewPaintsBorders = false
  #else
    static let viewPaintsBorders = true
  #endif
  /// A zPosition no child's zIndex is below; a tie keeps the decorations first in sublayer order.
  private static let belowEveryChild = -CGFloat.infinity
  /// Keys under which the layer holds its inset decoration sublayers (CALayer stores any key).
  static let backgroundLayerKey = "rc.modifier.background"
  private static let borderLayerKey = "rc.modifier.border"

  /// Which layer draws each decoration and clip, decided only here: `apply(to:content:)` draws it
  /// and the frame validators charge its layers before any view exists. The content has its own
  /// container view when `keepsContentInMaskedView`. Clips are indices into the chain's clips.
  struct Placement {
    /// Whether the background is drawn on its own sublayer rather than on the layer.
    let backgroundOnSublayer: Bool
    /// Whether the border is drawn, always on its own sublayer: the layer's own border takes the
    /// clip's corner, not its shape, and draws above the children.
    let borderOnSublayer: Bool
    /// The clips drawn by the layer's own bounds and corner radius.
    let boxClips: [Int]
    /// The clips masking the layer, or the content container, one nested mask each.
    let maskedClips: [Int]
    /// The clips masking the background sublayer: those written before the background.
    let backgroundClips: [Int]
    /// The clips masking the border sublayer: those written before the border.
    let borderClips: [Int]
    /// The layers drawing adds beside the component's own: the decoration sublayers, the content
    /// container and every mask.
    let addedLayerCount: Int
    /// How many views below the component's own its content sits: one in a content container.
    let contentDepth: Int

    init(chain: NativeSwiftModifierChainGeometry, hasBackground: Bool, hasBorder: Bool) {
      let clips = chain.clips.indices
      let inContainer = chain.keepsContentInMaskedView
      backgroundOnSublayer = hasBackground && (inContainer || !chain.background.isZero)
      borderOnSublayer = hasBorder
      func usesBoxBounds(_ index: Int) -> Bool {
        let clip = chain.clips[index]
        return !inContainer && clip.inset.isZero && clip.hasUniformCorners
      }
      boxClips = clips.filter(usesBoxBounds)
      maskedClips = clips.filter { !usesBoxBounds($0) }
      backgroundClips =
        inContainer && backgroundOnSublayer
        ? clips.filter { !chain.clips[$0].backgroundPrecedes } : []
      borderClips =
        inContainer && borderOnSublayer ? clips.filter { !chain.clips[$0].borderPrecedes } : []
      contentDepth = inContainer ? 1 : 0
      addedLayerCount =
        [backgroundOnSublayer, borderOnSublayer].filter { $0 }.count + contentDepth
        + maskedClips.count + backgroundClips.count + borderClips.count
    }

    /// How many levels below the component's view its deepest mask hangs: the nested masks on its
    /// layer or content container. A decoration sublayer's clips are among the container's.
    var maskDepth: Int { contentDepth + maskedClips.count }
  }

  /// Whether a clip is drawn on a mask rather than on the layer's own bounds: an inset clip, or any
  /// clip once the content has its own container.
  var masksContent: Bool { !placement.maskedClips.isEmpty }

  /// Applies the decorations and clips to `layer`. With `content`, the layer of the content
  /// container the chain keeps, every clip masks `content` and each decoration only by the clips
  /// written before it; without, every clip cuts the whole layer, decorations included.
  func apply(to layer: CALayer, content: CALayer? = nil) {
    let clips = chain.clips
    let boxClips = placement.boxClips.map { clips[$0] }
    let maskedClips = placement.maskedClips.map { clips[$0] }
    layer.backgroundColor = placement.backgroundOnSublayer ? nil : background
    layer.cornerRadius = boxCornerRadius(of: boxClips, in: layer.bounds)
    layer.masksToBounds = (clipsContentToBox && content == nil) || !boxClips.isEmpty
    content?.masksToBounds = clipsContentToBox
    let hasMaskedLayers =
      layer.mask != nil || content?.mask != nil
      || layer.value(forKey: Self.backgroundLayerKey) != nil
      || layer.value(forKey: Self.borderLayerKey) != nil
    // Most components have no border or inset decoration: their layer's own properties suffice.
    guard
      placement.backgroundOnSublayer || placement.borderOnSublayer || !maskedClips.isEmpty
        || hasMaskedLayers
    else {
      return
    }
    // Sublayers and masks are not a view's own layer, so they would animate every change.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let backgroundLayer = updateSublayer(
      Self.backgroundLayerKey, in: layer, above: nil,
      frame: frame(in: layer.bounds, insetBy: chain.background),
      color: placement.backgroundOnSublayer ? background : nil, borderWidth: 0, cornerRadius: 0,
      clips: placement.backgroundClips.map { clips[$0] })
    let borderFrame = frame(in: layer.bounds, insetBy: chain.border)
    updateSublayer(
      Self.borderLayerKey, in: layer, above: backgroundLayer, frame: borderFrame,
      color: placement.borderOnSublayer ? border : nil, borderWidth: borderWidth,
      cornerRadius: Self.radius(borderCornerRadius, fittingIn: borderFrame),
      clips: placement.borderClips.map { clips[$0] })
    if let content {
      layer.mask = nil
      content.mask = mask(cuttingTo: maskedClips, in: content.bounds, reusing: content.mask)
    } else {
      layer.mask = mask(cuttingTo: maskedClips, in: layer.bounds, reusing: layer.mask)
    }
    CATransaction.commit()
  }

  /// A mask that cuts to every one of `clips`: each later clip masks the earlier one's layer, so
  /// they intersect as AndroidX's canvas clips do. Reuses the shape layers of `existing`.
  private func mask(
    cuttingTo clips: [NativeSwiftModifierClip], in bounds: CGRect, reusing existing: CALayer?
  ) -> CALayer? {
    guard !clips.isEmpty else { return nil }
    let local = CGRect(origin: .zero, size: bounds.size)
    let clipFrames = clips.map { frame(in: local, insetBy: $0.inset) }
    let requested = clipFrames.reduce(local) { $0.union($1) }
    let surface = NativeLayoutEngine.boundedBackingFrame(
      requested, around: local, maximumDimension: maximumCanvasDimension)
    let maskFrame = surface.offsetBy(dx: bounds.minX, dy: bounds.minY)
    let localMask = CGRect(origin: .zero, size: surface.size)
    var reusable = existing as? CAShapeLayer
    var (first, previous): (CAShapeLayer?, CAShapeLayer?) = (nil, nil)
    for (clip, clipFrame) in zip(clips, clipFrames) {
      let shape = reusable ?? CAShapeLayer()
      reusable = shape.mask as? CAShapeLayer
      // The first mask sits in the layer's coordinates, each nested one in its parent mask's.
      shape.frame = previous == nil ? maskFrame : localMask
      shape.masksToBounds = surface != requested
      let pathFrame = clipFrame.offsetBy(dx: -surface.minX, dy: -surface.minY)
      shape.path = clipPath(for: clip, in: pathFrame)
      previous?.mask = shape
      previous = shape
      first = first ?? shape
    }
    previous?.mask = nil
    return first
  }

  /// Refits `layer` and `content` after their bounds change. With no sublayer or mask only the
  /// corner radius depends on the bounds, so a layout pass skips the rest of `apply(to:content:)`.
  func layout(_ layer: CALayer, content: CALayer? = nil) {
    guard content == nil, !placement.backgroundOnSublayer, !placement.borderOnSublayer,
      placement.maskedClips.isEmpty
    else {
      return apply(to: layer, content: content)
    }

    layer.cornerRadius = boxCornerRadius(of: chain.clips, in: layer.bounds)
  }

  /// The corner radius of `clips`, all on the box, fitted to `bounds`: the largest, as rounded
  /// rectangles at one bounds intersect to the most rounded.
  private func boxCornerRadius(of clips: [NativeSwiftModifierClip], in bounds: CGRect)
    -> CGFloat
  {
    let radius = clips.map(\.cornerRadius).max() ?? 0
    return Self.radius(CGFloat(radius) * insetScale, fittingIn: bounds)
  }

  private func clipPath(for clip: NativeSwiftModifierClip, in rect: CGRect) -> CGPath {
    if clip.hasUniformCorners {
      let radius = Self.radius(CGFloat(clip.cornerRadius) * insetScale, fittingIn: rect)
      return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    guard !rect.isEmpty else { return CGPath(rect: rect, transform: nil) }

    let radii = clip.cornerRadii.map { max(0, CGFloat($0) * insetScale) }
    var (topLeft, topRight, bottomLeft, bottomRight) = (radii[0], radii[1], radii[2], radii[3])
    // SkRRect scales every radius by the same factor when a pair does not fit its edge.
    let scale = min(
      1, rect.width / max(topLeft + topRight, bottomLeft + bottomRight),
      rect.height / max(topLeft + bottomLeft, topRight + bottomRight))
    topLeft *= scale
    topRight *= scale
    bottomLeft *= scale
    bottomRight *= scale
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX + topLeft, y: rect.minY))

    func addCorner(x: CGFloat, y: CGFloat, radius: CGFloat, start: CGFloat) {
      let center = CGPoint(x: x, y: y)
      if radius == 0 {
        path.addLine(to: center)
      } else {
        path.addRelativeArc(center: center, radius: radius, startAngle: start, delta: .pi / 2)
      }
    }
    addCorner(
      x: rect.maxX - topRight, y: rect.minY + topRight, radius: topRight, start: -.pi / 2)
    addCorner(x: rect.maxX - bottomRight, y: rect.maxY - bottomRight, radius: bottomRight, start: 0)
    addCorner(
      x: rect.minX + bottomLeft, y: rect.maxY - bottomLeft, radius: bottomLeft, start: .pi / 2)
    addCorner(x: rect.minX + topLeft, y: rect.minY + topLeft, radius: topLeft, start: .pi)
    path.closeSubpath()
    return path
  }

  /// `radius`, at most half the shorter side of `frame` and never negative.
  private static func radius(_ radius: CGFloat, fittingIn frame: CGRect) -> CGFloat {
    max(min(radius, min(frame.width, frame.height) / 2), 0)
  }

  /// `bounds` less `insets` in points, never negative.
  private func frame(in bounds: CGRect, insetBy insets: NativeSwiftInsets) -> CGRect {
    let left = CGFloat(insets.left) * insetScale
    let top = CGFloat(insets.top) * insetScale
    return CGRect(
      x: bounds.minX + left, y: bounds.minY + top,
      width: max(bounds.width - left - CGFloat(insets.right) * insetScale, 0),
      height: max(bounds.height - top - CGFloat(insets.bottom) * insetScale, 0))
  }

  /// Shows `color` in `frame`, with `cornerRadius` corners and cut to `clips`, on the sublayer held
  /// under `key`, as a fill, or as a border when `borderWidth` is positive, above `lowerLayer` or at
  /// the back; removes it when there is no color.
  /// - Returns: The sublayer, if there is a color.
  @discardableResult
  private func updateSublayer(
    _ key: String, in layer: CALayer, above lowerLayer: CALayer?, frame: CGRect, color: CGColor?,
    borderWidth: CGFloat, cornerRadius: CGFloat, clips: [NativeSwiftModifierClip]
  ) -> CALayer? {
    let existing = layer.value(forKey: key) as? CALayer
    guard let color else {
      existing?.removeFromSuperlayer()
      layer.setValue(nil, forKey: key)
      return nil
    }
    let sublayer = existing ?? CALayer()
    if existing == nil {
      layer.setValue(sublayer, forKey: key)
      // A child placed directly in the layout is a sibling layer sorted by its zIndex; AndroidX
      // paints the modifiers under every child.
      sublayer.zPosition = Self.belowEveryChild
      // Both decorations share one zPosition, so the sublayer order keeps the border on top.
      if let lowerLayer {
        layer.insertSublayer(sublayer, above: lowerLayer)
      } else {
        layer.insertSublayer(sublayer, at: 0)
      }
    }
    sublayer.frame = frame
    sublayer.backgroundColor = borderWidth > 0 ? nil : color
    sublayer.borderColor = borderWidth > 0 ? color : nil
    sublayer.borderWidth = borderWidth
    sublayer.cornerRadius = cornerRadius
    // The clips are drawn in the layer's coordinates, which start at minus the sublayer's origin.
    sublayer.mask = mask(
      cuttingTo: clips, in: layer.bounds.offsetBy(dx: -frame.minX, dy: -frame.minY),
      reusing: sublayer.mask)
    return sublayer
  }
}

extension NativeSwiftInsets {
  var isZero: Bool { left == 0 && top == 0 && right == 0 && bottom == 0 }
}

extension NativeSwiftNodeSnapshot {
  /// The border the view paints: one with a positive width, where the view paints borders.
  var paintedBorderARGB: UInt32? {
    NativeModifierDecorations.viewPaintsBorders && borderWidth > 0 ? borderARGB : nil
  }

  /// Where the view draws this node's decorations and clips, for the frame budget.
  var decorationPlacement: NativeModifierDecorations.Placement {
    NativeModifierDecorations.Placement(
      chain: modifierChain, hasBackground: backgroundARGB != nil,
      hasBorder: paintedBorderARGB != nil)
  }
}

extension NativeSwiftModifierChainGeometry {
  /// Whether the view moves its content into a masked view: a clip follows the background, or a
  /// border where the view paints one. A clip cuts only what AndroidX paints after it.
  var keepsContentInMaskedView: Bool {
    clips.contains {
      $0.backgroundPrecedes || (NativeModifierDecorations.viewPaintsBorders && $0.borderPrecedes)
    }
  }

  /// Every inset's edges, for the coordinate limit: paddings that cancel out in the sum can still
  /// put a large one before a size or a decoration.
  var edges: [Float] {
    ([outerPadding, background, border] + clips.map(\.inset)).flatMap {
      [$0.left, $0.top, $0.right, $0.bottom]
    }
  }
}
