#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// A space a component was measured in, as a dictionary key.
  struct MacAvailableSpace: Hashable {
    let width: CGFloat
    let height: CGFloat

    init(_ size: CGSize) {
      width = size.width
      height = size.height
    }
  }

  /// The font size `CoreText` autosize chose, and the block the text takes at it.
  struct MacAutosizedText {
    let fontSize: CGFloat
    let size: CGSize
  }

  /// What one view measured of its text. Its text keeps its overflow and line limit.
  @MainActor final class NativeMacTextSizes {
    /// The size a text took in the width it was offered. TextKit may break its lines otherwise in
    /// any other width, even one the block fits.
    private struct Block {
      let offeredWidth: CGFloat
      let size: CGSize
    }

    private var words = ""
    private var font: NSFont?
    /// One layout may ask in three widths: none, for the text's natural size, the room's, and the
    /// text's own for the height of its label. In fields, as an array would be another allocation.
    private var latest: Block?
    private var earlier: Block?
    private var earliest: Block?
    /// What autosize chose for each measured space. Layout reuses it: searching again in the box it
    /// made would pick a smaller size, as a block there must be strictly shorter.
    var autosizedTexts: [MacAvailableSpace: MacAutosizedText] = [:]

    /// The block `text` takes within `width`, which `measure` lays out when it is not kept.
    func size(
      of text: String, font textFont: NSFont?, within width: CGFloat, measure: () -> CGSize
    ) -> CGSize {
      if !NativeRedrawEquality.same(words, text) || font != textFont {
        words = text
        font = textFont
        (latest, earlier, earliest) = (nil, nil, nil)
      }
      if let latest, latest.offeredWidth == width { return latest.size }

      let block: Block
      if let earlier, earlier.offeredWidth == width {
        block = earlier
      } else {
        if let earliest, earliest.offeredWidth == width {
          block = earliest
        } else {
          block = Block(offeredWidth: width, size: measure())
        }
        earliest = earlier
      }
      earlier = latest
      latest = block
      return block.size
    }
  }
#endif
