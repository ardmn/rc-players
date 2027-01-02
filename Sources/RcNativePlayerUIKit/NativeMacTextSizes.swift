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
    /// What one layout found: the block, and whether the text stood whole on one line.
    struct Measurement {
      let size: CGSize
      let fitsOnOneLine: Bool
    }

    /// A block, and the width its text was offered for it.
    private struct Block {
      let offeredWidth: CGFloat
      let found: Measurement

      /// Whether a plain text takes this block within `width`.
      func serves(_ width: CGFloat, servesNarrower: Bool) -> Bool {
        // A text that stood whole on one line takes the same block in any wider room.
        let isHeld = servesNarrower || found.fitsOnOneLine
        let narrowest = isHeld ? min(found.size.width, offeredWidth) : offeredWidth
        return narrowest <= width && (found.fitsOnOneLine || width <= offeredWidth)
      }
    }

    private static let capacity = 16
    private var words = ""
    /// Whether the words are plain (`isPlain`); nil until a layout asks.
    private var isPlain: Bool?
    private var font: NSFont?
    /// The block at each width the label's text was offered, so one width is laid out once.
    private var measured: [Block] = []
    /// What autosize chose for each measured space. Layout reuses it: searching again in the box it
    /// made would pick a smaller size, as a block there must be strictly shorter.
    var autosizedTexts: [MacAvailableSpace: MacAutosizedText] = [:]

    /// The height of the text within `width`.
    func height(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      measure: (CGFloat, _ isPlain: () -> Bool) -> Measurement
    ) -> CGFloat {
      // Dots change a block's width and keep its height, so any narrower block serves a height.
      size(of: label, text: text, within: width, isHeightOnly: true, measure: measure).height
    }

    /// The block the text takes within `width`, which `measure` lays out when no stored one serves.
    func size(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      isHeightOnly: Bool = false, measure: (CGFloat, _ isPlain: () -> Bool) -> Measurement
    ) -> CGSize {
      guard width > 0 else { return .zero }
      if !NativeRedrawEquality.same(words, text.value) || font != label.font {
        words = text.value
        isPlain = nil
        font = label.font
        measured.removeAll(keepingCapacity: true)
      }
      if let known = measured.first(where: { $0.offeredWidth == width }) { return known.found.size }
      if !measured.isEmpty, hasPlainWords() {
        // Where dots go depends on the room, so with dots a block's width serves its offer alone.
        let lineBreak = NativeTextPolicy.lineBreak(overflow: text.overflow)
        let servesNarrower = isHeightOnly || lineBreak == .clip || lineBreak == .wordWrap
        if let known = measured.first(where: {
          $0.serves(width, servesNarrower: servesNarrower)
        }) {
          return known.found.size
        }
      }
      let found = measure(width, hasPlainWords)
      // Other words serve no second width, so the last two, a size's and a height's, are enough.
      if measured.count > 1, !hasPlainWords() { measured.removeFirst() }
      if measured.count == Self.capacity { measured.removeAll(keepingCapacity: true) }
      measured.append(Block(offeredWidth: width, found: found))
      return found.size
    }

    /// Whether the words are plain, scanned once.
    private func hasPlainWords() -> Bool {
      let known = isPlain ?? Self.isPlain(words)
      isPlain = known
      return known
    }

    /// Whether every letter is of a kind whose lines break alike in any room their block fits.
    private static func isPlain(_ words: String) -> Bool {
      words.unicodeScalars.allSatisfy { scalar in
        switch scalar.value {
        case 0x0A: true
        // Latin, Greek and Cyrillic with their marks, without the soft hyphen.
        case 0x20...0x7E, 0xA0...0xAC, 0xAE...0x52F, 0x1E00...0x1FFF: true
        // Punctuation, currency signs and symbols.
        case 0x2010...0x2027, 0x2030...0x205E, 0x20A0...0x2BFF: true
        // Kana, Han and Hangul with their punctuation, and the full-width forms.
        case 0x1100...0x11FF, 0x3000...0x30FF, 0x3130...0x318F, 0x31F0...0x31FF: true
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7A3, 0xF900...0xFAFF: true
        case 0xFF00...0xFFEF, 0x20000...0x3FFFF: true
        // Emoji with their joiner and variation selectors.
        case 0x200D, 0xFE0E...0xFE0F, 0x1F000...0x1FAFF: true
        default: false
        }
      }
    }
  }
#endif
