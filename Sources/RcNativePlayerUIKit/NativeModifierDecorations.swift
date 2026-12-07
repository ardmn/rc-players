import QuartzCore

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A component's background, border and clip, each inset by the paddings written before it, as
/// AndroidX `ComponentModifiers.paint` paints them; shared by the UIKit and AppKit views.
struct NativeModifierDecorations {
  var background: CGColor?
  var border: CGColor?
  /// The border's width in points.
  var borderWidth: CGFloat = 0
  /// The border's own corner radius in points, infinite for a circle; drawn at most half its
  /// shorter side.
  var borderCornerRadius: CGFloat = 0
  /// The clip's corner radius in points: 0 for a rectangle.
  var cornerRadius: CGFloat = 0
  /// Whether the host clips for the component's clip modifier (AppKit honours only a rounded one).
  var clips = false
  /// Whether the host clips the content to the box whatever the modifiers say: a scroll or marquee.
  var clipsContentToBox = false
  /// The paddings written before each decoration and the clip, from the modifier chain.
  var insets: NativeSwiftModifierChainInsets
  /// Points per document unit of padding.
  var insetScale: CGFloat = 1

  /// A zPosition no child's zIndex is below; a tie keeps the decorations first in sublayer order.
  private static let belowEveryChild = -CGFloat.infinity
  /// Keys under which the layer holds its inset decoration sublayers (CALayer stores any key).
  static let backgroundLayerKey = "rc.modifier.background"
  private static let borderLayerKey = "rc.modifier.border"

  /// Whether the clip is inset from the box. A mask also cuts the layer's own decorations, so when
  /// one written before the clip sits at another inset the clip stays on the box: a compromise
  /// that rounds that decoration's corners and lets content reach the padding, unlike AndroidX.
  var clipIsInset: Bool {
    let backgroundOutsideClip =
      background != nil && insets.backgroundPrecedesClip && insets.background != insets.clip
    let borderOutsideClip =
      border != nil && insets.borderPrecedesClip && insets.border != insets.clip
    return clips && !insets.clip.isZero && !backgroundOutsideClip
      && !borderOutsideClip
  }

  /// Whether a drawn background or border sits inside the box, on a sublayer of its own.
  private var backgroundIsInset: Bool { background != nil && !insets.background.isZero }
  private var borderIsInset: Bool { border != nil && !insets.border.isZero }

  func apply(to layer: CALayer) {
    let clipFrame = clipIsInset ? frame(in: layer.bounds, insetBy: insets.clip) : layer.bounds
    let radius = cornerRadius(in: clipFrame)
    layer.backgroundColor = backgroundIsInset ? nil : background
    layer.borderColor = borderIsInset ? nil : border
    layer.borderWidth = borderIsInset || border == nil ? 0 : borderWidth
    layer.cornerRadius = clipIsInset ? 0 : radius
    layer.masksToBounds = clipsContentToBox || (clips && !clipIsInset)
    let hasInsetLayers =
      layer.mask != nil || layer.value(forKey: Self.backgroundLayerKey) != nil
      || layer.value(forKey: Self.borderLayerKey) != nil
    // Most components have no inset decoration: their layer's own properties are all they need.
    guard backgroundIsInset || borderIsInset || clipIsInset || hasInsetLayers else { return }
    // Sublayers and masks are not a view's own layer, so they would animate every change.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let backgroundLayer = updateSublayer(
      Self.backgroundLayerKey, in: layer, above: nil,
      frame: frame(in: layer.bounds, insetBy: insets.background),
      color: backgroundIsInset ? background : nil, borderWidth: 0, cornerRadius: 0)
    let borderFrame = frame(in: layer.bounds, insetBy: insets.border)
    updateSublayer(
      Self.borderLayerKey, in: layer, above: backgroundLayer, frame: borderFrame,
      color: borderIsInset ? border : nil, borderWidth: borderWidth,
      cornerRadius: Self.radius(borderCornerRadius, fittingIn: borderFrame))
    if clipIsInset {
      let mask = layer.mask as? CAShapeLayer ?? CAShapeLayer()
      mask.path = CGPath(
        roundedRect: clipFrame, cornerWidth: radius, cornerHeight: radius, transform: nil)
      layer.mask = mask
    } else {
      layer.mask = nil
    }
    CATransaction.commit()
  }

  /// Refits `layer` after its bounds change. With no inset decoration only the corner radius
  /// depends on the bounds, so a layout pass skips the rest of `apply(to:)`.
  func layout(_ layer: CALayer) {
    guard !backgroundIsInset, !borderIsInset, !clipIsInset else {
      return apply(to: layer)
    }

    layer.cornerRadius = cornerRadius(in: layer.bounds)
  }

  /// The clip's corner radius, at most half the shorter side of `frame`.
  private func cornerRadius(in frame: CGRect) -> CGFloat {
    Self.radius(cornerRadius, fittingIn: frame)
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
    [outerPadding, background, border, clip].flatMap { [$0.left, $0.top, $0.right, $0.bottom] }
  }
}
