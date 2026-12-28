import CoreGraphics

extension NativeLayoutEngine {
  /// The box of `item` inside its padding, in the measure version of its document.
  ///
  /// A picture is cut to whole points from the size, so a size that sums of fractions leave just
  /// under a whole number of points is that number.
  func contentFrame<Item: NativeLayoutItem>(of item: Item, in bounds: CGRect) -> CGRect {
    let content =
      usesCompositionalMeasure(item.layoutNode)
      ? committedMeasurement(of: item, in: bounds).contentFrame
        .offsetBy(dx: bounds.minX, dy: bounds.minY)
      : contentRect(of: item.layoutNode, in: bounds)
    return CGRect(
      x: content.origin.x, y: content.origin.y,
      width: Self.withoutRoundingError(content.size.width),
      height: Self.withoutRoundingError(content.size.height))
  }

  private static func withoutRoundingError(_ length: CGFloat) -> CGFloat {
    // More than a few `Float` sums of a screen's size are off by, less than anyone writes.
    let roundingError: CGFloat = 0.001
    let whole = length.rounded()
    return abs(length - whole) < roundingError ? whole : length
  }
}
