#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// Stands in the place of what a text keeps and counts what is laid out. Its blocks are higher,
  /// so a size that was laid out past it is seen on the screen.
  @MainActor final class CountedTextSizes: NativeMacTextSizes {
    static let addedHeight: CGFloat = 40

    private(set) var laidOutWidths: [CGFloat] = []

    /// Keeps what a layout asks for of a line's text, in a window a point wider: the engine knows
    /// the size in the width it was opened at.
    static func standing(in player: TextOncePlayer, line: Int = 0) throws -> CountedTextSizes {
      let sizes = CountedTextSizes()
      try player.textView(line).textSizes = sizes
      player.resize(width: player.view.bounds.width + 1)
      try #require(!sizes.laidOutWidths.isEmpty)
      sizes.laidOutWidths = []
      return sizes
    }

    /// Whether the text still keeps its sizes here.
    func stands(in player: TextOncePlayer, line: Int = 0) throws -> Bool {
      try player.textView(line).textSizes === self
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
