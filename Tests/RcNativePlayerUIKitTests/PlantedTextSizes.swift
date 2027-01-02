#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// Higher blocks in the place of those a text keeps. A layout that shows them has laid out
  /// nothing, and while they stay nothing was laid out.
  @MainActor struct PlantedTextSizes {
    static let addedHeight: CGFloat = 40

    private struct Block: Equatable {
      let offeredWidth: CGFloat
      let size: CGSize
    }

    private let sizes: NativeMacTextSizes
    private let planted: [Block]

    /// Plants them in the text component `view`.
    init(in view: NSView) throws {
      sizes = try #require(Self.sizes(in: view))
      let font = try #require(view.subviews.lazy.compactMap { $0 as? NSTextField }.first?.font)
      let kept = Self.blocks(of: sizes)
      try #require(!kept.isEmpty)
      planted = kept.map {
        let size = CGSize(width: $0.size.width, height: $0.size.height + Self.addedHeight)
        return Block(offeredWidth: $0.offeredWidth, size: size)
      }
      sizes.forgetBlocks()
      for block in planted {
        _ = sizes.size(font: font, within: block.offeredWidth) { block.size }
      }
      try #require(areAllThatIsKept)
    }

    /// What the text component `view` keeps; nil when it keeps nothing.
    static func sizes(in view: NSView) -> NativeMacTextSizes? {
      Mirror(reflecting: view).descendant("textSizes") as? NativeMacTextSizes
    }

    var areAllThatIsKept: Bool {
      let kept = Self.blocks(of: sizes)
      return kept.count == planted.count && kept.allSatisfy(planted.contains)
    }

    /// The widths a new layout was made in since.
    var widthsLaidOutSince: [CGFloat] {
      Self.blocks(of: sizes).filter { !planted.contains($0) }.map(\.offeredWidth)
    }

    /// The one asked for longest ago first.
    private static func blocks(of sizes: NativeMacTextSizes) -> [Block] {
      let store = Mirror(reflecting: sizes)
      return ["earliest", "earlier", "latest"].compactMap { name in
        guard let width = store.descendant(name, "some", "offeredWidth") as? CGFloat,
          let size = store.descendant(name, "some", "size") as? CGSize
        else { return nil }
        return Block(offeredWidth: width, size: size)
      }
    }
  }
#endif
