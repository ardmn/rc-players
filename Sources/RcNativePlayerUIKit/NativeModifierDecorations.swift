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
  var insets: NativeSwiftModifierChainInsets
  /// Points per document unit of padding and clip corner radius.
  var insetScale: CGFloat = 1

  /// A zPosition no child's zIndex is below; a tie keeps the decorations first in sublayer order.
  private static let belowEveryChild = -CGFloat.infinity
  /// Keys under which the layer holds its inset decoration sublayers (CALayer stores any key).
  static let backgroundLayerKey = "rc.modifier.background"
  private static let borderLayerKey = "rc.modifier.border"

  /// A clip as the host draws it: on the box, or inset by the paddings before it on a mask, with
  /// its corner radius in points.
  private struct DrawnClip {
    let isOnBox: Bool
    let inset: NativeSwiftInsets
    let cornerRadius: CGFloat
  }

  /// Every clip, in chain order. A mask also cuts the layer's own decorations, so a clip with a
  /// decoration written before it at another inset stays on the box: a compromise that rounds
  /// that decoration's corners and lets content reach the padding, unlike AndroidX.
  private var drawnClips: [DrawnClip] {
    insets.clips.map { clip in
      let backgroundOutsideClip =
        background != nil && clip.backgroundPrecedes && insets.background != clip.inset
      let borderOutsideClip = border != nil && clip.borderPrecedes && insets.border != clip.inset
      return DrawnClip(
        isOnBox: clip.inset.isZero || backgroundOutsideClip || borderOutsideClip,
        inset: clip.inset, cornerRadius: CGFloat(clip.cornerRadius) * insetScale)
    }
  }

  /// Whether a clip is inset from the box, on a mask rather than the layer's own bounds.
  var hasInsetClip: Bool { drawnClips.contains { !$0.isOnBox } }

  /// Where each decoration is drawn, decided here only. An inset background is a sublayer; one on
  /// the box is the layer's own color, which the box clip's corner rounds. A border is always a
  /// sublayer: the layer's own border would take the clip's corner, not the border's shape
  /// (AndroidX `BorderModifierOperation`), and would draw above the children.
  private var backgroundOnSublayer: Bool { background != nil && !insets.background.isZero }
  private var borderOnSublayer: Bool { border != nil }

  func apply(to layer: CALayer) {
    let clips = drawnClips
    let insetClips = clips.filter { !$0.isOnBox }
    layer.backgroundColor = backgroundOnSublayer ? nil : background
    layer.cornerRadius = boxCornerRadius(of: clips, in: layer.bounds)
    layer.masksToBounds = clipsContentToBox || clips.count > insetClips.count
    let hasInsetLayers =
      layer.mask != nil || layer.value(forKey: Self.backgroundLayerKey) != nil
      || layer.value(forKey: Self.borderLayerKey) != nil
    // Most components have no border or inset decoration: their layer's own properties suffice.
    guard backgroundOnSublayer || borderOnSublayer || !insetClips.isEmpty || hasInsetLayers else {
      return
    }
    // Sublayers and masks are not a view's own layer, so they would animate every change.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let backgroundLayer = updateSublayer(
      Self.backgroundLayerKey, in: layer, above: nil,
      frame: frame(in: layer.bounds, insetBy: insets.background),
      color: backgroundOnSublayer ? background : nil, borderWidth: 0, cornerRadius: 0)
    let borderFrame = frame(in: layer.bounds, insetBy: insets.border)
    updateSublayer(
      Self.borderLayerKey, in: layer, above: backgroundLayer, frame: borderFrame,
      color: borderOnSublayer ? border : nil, borderWidth: borderWidth,
      cornerRadius: Self.radius(borderCornerRadius, fittingIn: borderFrame))
    layer.mask = mask(cuttingTo: insetClips, in: layer.bounds, reusing: layer.mask)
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

  /// Refits `layer` after its bounds change. With no sublayer or mask only the corner radius
  /// depends on the bounds, so a layout pass skips the rest of `apply(to:)`.
  func layout(_ layer: CALayer) {
    guard !backgroundOnSublayer, !borderOnSublayer, !hasInsetClip else {
      return apply(to: layer)
    }

    layer.cornerRadius = boxCornerRadius(of: drawnClips, in: layer.bounds)
  }

  /// The corner radius of the clips on the box, fitted to `bounds`: the largest, as rounded
  /// rectangles at one bounds intersect to the most rounded.
  private func boxCornerRadius(of clips: [DrawnClip], in bounds: CGRect) -> CGFloat {
    let radius = clips.filter(\.isOnBox).map(\.cornerRadius).max() ?? 0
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

  /// Shows `color` in `frame`, with `cornerRadius` corners, on the sublayer held under `key`, as a
  /// fill, or as a border when `borderWidth` is positive, above `lowerLayer` or at the back; removes
  /// it when there is no color.
  /// - Returns: The sublayer, if there is a color.
  @discardableResult
  private func updateSublayer(
    _ key: String, in layer: CALayer, above lowerLayer: CALayer?, frame: CGRect, color: CGColor?,
    borderWidth: CGFloat, cornerRadius: CGFloat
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
    return sublayer
  }
}

extension NativeSwiftInsets {
  var isZero: Bool { left == 0 && top == 0 && right == 0 && bottom == 0 }
}

extension NativeSwiftModifierChainInsets {
  /// Every inset's edges, for the coordinate limit: paddings that cancel out in the sum can still
  /// put a large one before a size or a decoration.
  var edges: [Float] {
    ([outerPadding, background, border] + clips.map(\.inset)).flatMap {
      [$0.left, $0.top, $0.right, $0.bottom]
    }
  }
}
