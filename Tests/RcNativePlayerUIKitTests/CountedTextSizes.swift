#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  @testable import RcNativePlayerUIKit

  /// Stands in the place of what a text keeps and counts what is laid out. Its blocks are higher,
  /// so a size that was laid out past it is seen on the screen.
  @MainActor final class CountedTextSizes: NativeMacTextSizes {
    static let addedHeight: CGFloat = 40

    private var laidOutWidths: [CGFloat] = []

    /// The widths that were laid out since the last call, in the order of their size.
    func takeLaidOutWidths() -> [CGFloat] {
      defer { laidOutWidths = [] }
      return laidOutWidths.sorted()
    }

    override func size(
      font: NSFont?, within width: CGFloat, measure: () -> CGSize
    ) -> CGSize {
      super.size(font: font, within: width) {
        laidOutWidths.append(width)
        let block = measure()
        return CGSize(width: block.width, height: block.height + Self.addedHeight)
      }
    }
  }
#endif
