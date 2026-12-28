import CoreGraphics

extension NativeLayoutEngine {
  /// The box of `item` inside its padding, in the measure version of its document.
  ///
  /// A picture is cut to whole points from the size, so the size is AndroidX's `float`: its width
  /// less each padding (LayoutComponent.java:649 @81a15b38f0c7).
  func contentFrame<Item: NativeLayoutItem>(of item: Item, in bounds: CGRect) -> CGRect {
    if usesCompositionalMeasure(item.layoutNode) {
      return committedMeasurement(of: item, in: bounds).contentFrame
        .offsetBy(dx: bounds.minX, dy: bounds.minY)
    }
    let insets = scaledPadding(item.layoutNode)
    return CGRect(
      x: bounds.minX + insets.left, y: bounds.minY + insets.top,
      width: CGFloat(Float(bounds.size.width) - Float(insets.left) - Float(insets.right)),
      height: CGFloat(Float(bounds.size.height) - Float(insets.top) - Float(insets.bottom)))
  }
}
