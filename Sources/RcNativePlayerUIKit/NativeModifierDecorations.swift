import QuartzCore

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A component's background, border and clip, painted where its ordered modifier chain puts them.
///
/// AndroidX paints each decoration inset by the paddings written before it, and a clip clips what
/// is painted after it (`ComponentModifiers.paint` and `layout`). A decoration at the box's edge
/// stays on the component's own layer; an inset one gets a sublayer, and an inset clip a mask. The
/// UIKit and AppKit component views both apply it to their layer whenever their bounds change.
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

  private static let backgroundLayerName = "rc.modifier.background"
  private static let borderLayerName = "rc.modifier.border"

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
    let radius = max(min(cornerRadius, min(clipFrame.width, clipFrame.height) / 2), 0)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.backgroundColor = backgroundIsInset ? nil : background
    layer.borderColor = borderIsInset ? nil : border
    layer.borderWidth = borderIsInset || border == nil ? 0 : borderWidth
    layer.cornerRadius = clipIsInset ? 0 : radius
    layer.masksToBounds = clipsContentToBox || (clips && !clipIsInset)
    updateSublayer(
      named: Self.backgroundLayerName, in: layer, at: 0,
      frame: frame(in: layer.bounds, insetBy: insets.background),
      color: backgroundIsInset ? background : nil, borderWidth: 0)
    updateSublayer(
      named: Self.borderLayerName, in: layer,
      at: Self.sublayer(named: Self.backgroundLayerName, in: layer) == nil ? 0 : 1,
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

  /// `bounds` less `insets` in points, never negative.
  private func frame(in bounds: CGRect, insetBy insets: NativeSwiftInsets) -> CGRect {
    let left = CGFloat(insets.left) * insetScale
    let top = CGFloat(insets.top) * insetScale
    return CGRect(
      x: bounds.minX + left, y: bounds.minY + top,
      width: max(bounds.width - left - CGFloat(insets.right) * insetScale, 0),
      height: max(bounds.height - top - CGFloat(insets.bottom) * insetScale, 0))
  }

  /// Shows `color` in `frame` on the sublayer `name` as a fill, or as a border when `borderWidth`
  /// is positive. The sublayer exists only while there is a color.
  private func updateSublayer(
    named name: String, in layer: CALayer, at index: UInt32, frame: CGRect, color: CGColor?,
    borderWidth: CGFloat
  ) {
    guard let color else {
      Self.sublayer(named: name, in: layer)?.removeFromSuperlayer()
      return
    }
    let sublayer = Self.sublayer(named: name, in: layer) ?? CALayer()
    if sublayer.superlayer == nil {
      sublayer.name = name
      layer.insertSublayer(sublayer, at: index)
    }
    sublayer.frame = frame
    sublayer.backgroundColor = borderWidth > 0 ? nil : color
    sublayer.borderColor = borderWidth > 0 ? color : nil
    sublayer.borderWidth = borderWidth
  }

  private static func sublayer(named name: String, in layer: CALayer) -> CALayer? {
    layer.sublayers?.first { $0.name == name }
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
