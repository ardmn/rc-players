import CoreGraphics

extension NativeLayoutEngine {
  /// The box of `item` inside its padding, in the measure version of its document. Its size is
  /// rounded as AndroidX's `float`s are, since a picture is cut to whole points from it.
  func contentFrame<Item: NativeLayoutItem>(of item: Item, in bounds: CGRect) -> CGRect {
    guard usesCompositionalMeasure(item.layoutNode) else {
      let insets = scaledPadding(item.layoutNode)
      // One side after the other, LayoutComponent.java:649-650 @81a15b38f0c7.
      let width = Float(bounds.size.width) - Float(insets.left) - Float(insets.right)
      let height = Float(bounds.size.height) - Float(insets.top) - Float(insets.bottom)
      return CGRect(
        x: bounds.origin.x + insets.left, y: bounds.origin.y + insets.top,
        width: CGFloat(width), height: CGFloat(height))
    }

    let content = committedMeasurement(of: item, in: bounds).contentFrame
    return CGRect(
      x: bounds.origin.x + content.origin.x, y: bounds.origin.y + content.origin.y,
      width: CGFloat(Float(content.size.width)), height: CGFloat(Float(content.size.height)))
  }
}
