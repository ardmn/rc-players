import RcWireOperations

extension RemoteModifierElement {
  /// The least and most a parent may offer on one axis, in points; `nil` leaves that end open.
  struct SizeBounds: Sendable {
    let min: Double?
    let max: Double?

    /// The words AndroidX's `RemoteModifier.widthIn` writes for an open end (`WidthInModifier.kt`):
    /// its measure policy clamps the offer to the maximum word as is, so the schema's -1 collapses.
    private static let openMinimum: Float = 0
    private static let openMaximum: Float = .greatestFiniteMagnitude

    func widthIn(_ pixels: (Double) throws(RemoteEncodingError) -> Float)
      throws(RemoteEncodingError) -> WidthInModifierOperation
    {
      let (min, max) = try words(pixels)
      return WidthInModifierOperation(min: min, max: max)
    }

    func heightIn(_ pixels: (Double) throws(RemoteEncodingError) -> Float)
      throws(RemoteEncodingError) -> HeightInModifierOperation
    {
      let (min, max) = try words(pixels)
      return HeightInModifierOperation(min: min, max: max)
    }

    private func words(_ pixels: (Double) throws(RemoteEncodingError) -> Float)
      throws(RemoteEncodingError) -> (min: Float, max: Float)
    {
      (
        try min.map { points throws(RemoteEncodingError) in try pixels(points) }
          ?? Self.openMinimum,
        try max.map { points throws(RemoteEncodingError) in try pixels(points) } ?? Self.openMaximum
      )
    }
  }
}
