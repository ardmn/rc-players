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
  /// The clip's corner radius in points: 0 for a rectangle.
  var cornerRadius: CGFloat = 0
  /// Whether the component has a clip modifier.
  var clips = false
  /// Whether the host clips the content to the box whatever the modifiers say: a scroll or marquee.
  var clipsContentToBox = false
  var insets: NativeSwiftModifierChainInsets
  /// Points per document unit of padding.
  var insetScale: CGFloat = 1

  /// Keys under which the layer holds its inset decoration sublayers (CALayer stores any key).
  private static let backgroundLayerKey = "rc.modifier.background"
  private static let borderLayerKey = "rc.modifier.border"

  /// Whether the clip is inset from the box. A mask would also cut a decoration written before
  /// the clip at a smaller inset, which AndroidX leaves whole, so the clip then stays on the box.
  var clipIsInset: Bool {
    let backgroundOutsideClip =
      background != nil && insets.backgroundPrecedesClip && insets.background != insets.clip
    let borderOutsideClip =
      border != nil && insets.borderPrecedesClip && insets.border != insets.clip
    return clips && !insets.clip.isZero && !backgroundOutsideClip
      && !borderOutsideClip
  }

  func apply(to layer: CALayer) {
    let backgroundIsInset = !insets.background.isZero
    let borderIsInset = !insets.border.isZero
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
      color: backgroundIsInset ? background : nil, borderWidth: 0)
    updateSublayer(
      Self.borderLayerKey, in: layer, above: backgroundLayer,
      frame: frame(in: layer.bounds, insetBy: insets.border),
      color: borderIsInset ? border : nil, borderWidth: borderWidth)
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
    guard insets.background.isZero, insets.border.isZero, !clipIsInset else {
      return apply(to: layer)
    }

    layer.cornerRadius = cornerRadius(in: layer.bounds)
  }

  /// The corner radius, at most half the shorter side of `frame`.
  private func cornerRadius(in frame: CGRect) -> CGFloat {
    max(min(cornerRadius, min(frame.width, frame.height) / 2), 0)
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

  /// Shows `color` in `frame` on the sublayer held under `key`, as a fill, or as a border when
  /// `borderWidth` is positive, above `lowerLayer` or at the back; removes it when there is no color.
  /// - Returns: The sublayer, if there is a color.
  @discardableResult
  private func updateSublayer(
    _ key: String, in layer: CALayer, above lowerLayer: CALayer?, frame: CGRect, color: CGColor?,
    borderWidth: CGFloat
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
