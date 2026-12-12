import QuartzCore

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A component's background, border and clips, each inset by the paddings written before it, as
/// AndroidX `ComponentModifiers.paint` paints them; shared by the UIKit and AppKit views.
struct NativeModifierDecorations {
  var background: CGColor?
  var border: CGColor?
  /// The border's width in points.
  var borderWidth: CGFloat = 0
  /// The border's own corner radius in points, infinite for a circle; drawn at most half its
  /// shorter side.
  var borderCornerRadius: CGFloat = 0
  /// Whether the host clips the content to the box whatever the modifiers say: a scroll or marquee.
  var clipsContentToBox = false
  /// The paddings written before each decoration, and the clips, from the modifier chain.
  var chain: NativeSwiftModifierChainGeometry
  /// Points per document unit of padding and clip corner radius.
  var insetScale: CGFloat = 1

  /// A zPosition no child's zIndex is below; a tie keeps the decorations first in sublayer order.
  private static let belowEveryChild = -CGFloat.infinity
  /// Keys under which the layer holds its inset decoration sublayers (CALayer stores any key).
  static let backgroundLayerKey = "rc.modifier.background"
  private static let borderLayerKey = "rc.modifier.border"

  /// A clip as the host draws it, with its corner radius in points.
  private struct DrawnClip {
    let inset: NativeSwiftInsets
    let cornerRadius: CGFloat
  }

  /// Every clip, in chain order.
  private var drawnClips: [DrawnClip] {
    chain.clips.map {
      DrawnClip(inset: $0.inset, cornerRadius: CGFloat($0.cornerRadius) * insetScale)
    }
  }

  /// Whether a clip is drawn on a mask rather than on the layer's own bounds: an inset clip, or any
  /// clip once the content has its own container.
  func masksContent(inContainer: Bool) -> Bool {
    !chain.clips.isEmpty && (inContainer || chain.clips.contains { !$0.inset.isZero })
  }

  /// Where each decoration is drawn, decided only here. A border is always a sublayer: the layer's
  /// own border takes the clip's corner, not its shape, and draws above the children.
  private func backgroundOnSublayer(inContainer: Bool) -> Bool {
    background != nil && (inContainer || !chain.background.isZero)
  }
  private var borderOnSublayer: Bool { border != nil }

  /// Applies the decorations and clips to `layer`. With `content`, the layer of the view holding
  /// the component's content, every clip masks `content` and each decoration only by the clips
  /// written before it; without, every clip cuts the whole layer, decorations included.
  func apply(to layer: CALayer, content: CALayer? = nil) {
    let clips = drawnClips
    let inContainer = content != nil
    let backgroundOnSublayer = backgroundOnSublayer(inContainer: inContainer)
    let boxClips = inContainer ? [] : clips.filter(\.inset.isZero)
    let maskedClips = inContainer ? clips : clips.filter { !$0.inset.isZero }
    layer.backgroundColor = backgroundOnSublayer ? nil : background
    layer.cornerRadius = boxCornerRadius(of: boxClips, in: layer.bounds)
    layer.masksToBounds = (clipsContentToBox && !inContainer) || !boxClips.isEmpty
    content?.masksToBounds = clipsContentToBox
    let hasMaskedLayers =
      layer.mask != nil || content?.mask != nil
      || layer.value(forKey: Self.backgroundLayerKey) != nil
      || layer.value(forKey: Self.borderLayerKey) != nil
    // Most components have no border or inset decoration: their layer's own properties suffice.
    guard backgroundOnSublayer || borderOnSublayer || !maskedClips.isEmpty || hasMaskedLayers else {
      return
    }
    // Sublayers and masks are not a view's own layer, so they would animate every change.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let backgroundLayer = updateSublayer(
      Self.backgroundLayerKey, in: layer, above: nil,
      frame: frame(in: layer.bounds, insetBy: chain.background),
      color: backgroundOnSublayer ? background : nil, borderWidth: 0, cornerRadius: 0,
      clips: inContainer ? zip(clips, chain.clips).filter { !$1.backgroundPrecedes }.map(\.0) : [])
    let borderFrame = frame(in: layer.bounds, insetBy: chain.border)
    updateSublayer(
      Self.borderLayerKey, in: layer, above: backgroundLayer, frame: borderFrame,
      color: borderOnSublayer ? border : nil, borderWidth: borderWidth,
      cornerRadius: Self.radius(borderCornerRadius, fittingIn: borderFrame),
      clips: inContainer ? zip(clips, chain.clips).filter { !$1.borderPrecedes }.map(\.0) : [])
    if let content {
      layer.mask = nil
      content.mask = mask(cuttingTo: clips, in: content.bounds, reusing: content.mask)
    } else {
      layer.mask = mask(cuttingTo: maskedClips, in: layer.bounds, reusing: layer.mask)
    }
    CATransaction.commit()
  }

  /// A mask that cuts to every one of `clips`: each later clip masks the earlier one's layer, so
  /// they intersect as AndroidX's canvas clips do. Reuses the shape layers of `existing`.
  private func mask(cuttingTo clips: [DrawnClip], in bounds: CGRect, reusing existing: CALayer?)
    -> CALayer?
  {
    let local = CGRect(origin: .zero, size: bounds.size)
    var reusable = existing as? CAShapeLayer
    var (first, previous): (CAShapeLayer?, CAShapeLayer?) = (nil, nil)
    for clip in clips {
      let shape = reusable ?? CAShapeLayer()
      reusable = shape.mask as? CAShapeLayer
      // The first mask sits in the layer's coordinates, each nested one in its parent mask's.
      shape.frame = previous == nil ? bounds : local
      let clipFrame = frame(in: local, insetBy: clip.inset)
      let radius = Self.radius(clip.cornerRadius, fittingIn: clipFrame)
      shape.path = CGPath(
        roundedRect: clipFrame, cornerWidth: radius, cornerHeight: radius, transform: nil)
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
    guard content == nil, !backgroundOnSublayer(inContainer: false), !borderOnSublayer,
      !masksContent(inContainer: false)
    else {
      return apply(to: layer, content: content)
    }

    layer.cornerRadius = boxCornerRadius(of: drawnClips, in: layer.bounds)
  }

  /// The corner radius of `clips`, all on the box, fitted to `bounds`: the largest, as rounded
  /// rectangles at one bounds intersect to the most rounded.
  private func boxCornerRadius(of clips: [DrawnClip], in bounds: CGRect) -> CGFloat {
    let radius = clips.map(\.cornerRadius).max() ?? 0
    return Self.radius(radius, fittingIn: bounds)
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
    borderWidth: CGFloat, cornerRadius: CGFloat, clips: [DrawnClip]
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

extension NativeSwiftModifierChainGeometry {
  /// Whether a clip follows the background, or the border when `paintsBorder`: a clip cuts only
  /// what AndroidX paints after it, so the content then needs its own masked container.
  func clipFollowsADecoration(paintsBorder: Bool) -> Bool {
    clips.contains { $0.backgroundPrecedes || (paintsBorder && $0.borderPrecedes) }
  }

  /// Every inset's edges, for the coordinate limit: paddings that cancel out in the sum can still
  /// put a large one before a size or a decoration.
  var edges: [Float] {
    ([outerPadding, background, border] + clips.map(\.inset)).flatMap {
      [$0.left, $0.top, $0.right, $0.bottom]
    }
  }
}
