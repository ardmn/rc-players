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

    private static let capacity = 16
    private var words = ""
    /// Whether the words are plain (`isPlain`); nil until another width than a stored one is asked.
    private var wordsArePlain: Bool?
    private var font: NSFont?
    /// The block at each width the label's text was offered, so one width is laid out once.
    private var measured: [(offeredWidth: CGFloat, found: Measurement)] = []
    /// What autosize chose for each measured space. Layout reuses it: searching again in the box it
    /// made would pick a smaller size, as a block there must be strictly shorter.
    var autosizedTexts: [MacAvailableSpace: MacAutosizedText] = [:]

    /// The height of the text within `width`.
    func height(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      measure: (CGFloat) -> Measurement
    ) -> CGFloat {
      // Dots change a block's width and keep its height, so a height is asked as of clipped text.
      size(of: label, text: text, within: width, lineBreak: .clip, measure: measure).height
    }

    /// The block the text takes within `width`, which `measure` lays out when no stored one serves.
    func size(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      lineBreak: NativeResolvedLineBreak? = nil, measure: (CGFloat) -> Measurement
    ) -> CGSize {
      guard width > 0 else { return .zero }
      if !NativeRedrawEquality.same(words, text.value) || font != label.font {
        words = text.value
        wordsArePlain = nil
        font = label.font
        measured.removeAll(keepingCapacity: true)
      }
      if let known = measured.first(where: { $0.offeredWidth == width }) { return known.found.size }
      if !measured.isEmpty {
        let isPlain = wordsArePlain ?? Self.isPlain(words)
        wordsArePlain = isPlain
        // Where dots go depends on the room, so with dots a block's width serves its offer alone.
        let lineBreak = lineBreak ?? NativeTextPolicy.lineBreak(overflow: text.overflow)
        let servesNarrower = lineBreak == .clip || lineBreak == .wordWrap
        // A text that stood whole on one line takes the same block in any wider room.
        if isPlain,
          let known = measured.first(where: {
            let narrowest =
              servesNarrower || $0.found.fitsOnOneLine
              ? min($0.found.size.width, $0.offeredWidth) : $0.offeredWidth
            return narrowest <= width && ($0.found.fitsOnOneLine || width <= $0.offeredWidth)
          })
        {
          return known.found.size
        }
      }
      let found = measure(width)
      if measured.count == Self.capacity { measured.removeAll(keepingCapacity: true) }
      measured.append((offeredWidth: width, found: found))
      return found.size
    }

    /// Whether the words stand alike in any room their block fits: TextKit breaks the others anew.
    private static func isPlain(_ words: String) -> Bool {
      words.unicodeScalars.allSatisfy { scalar in
        switch scalar.value {
        case 0x0A, 0x0D: true  // line breaks, the only control characters allowed
        case 0x00...0x1F, 0x7F...0x9F, 0xAD, 0xFFFC: false  // controls, soft hyphen, attachment
        // The Unicode blocks of right-to-left scripts.
        case 0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFE: false
        case 0x10800...0x10FFF, 0x1E800...0x1EFFF: false
        // Direction marks, embeddings, overrides and isolates (UAX #9).
        case 0x200E...0x200F, 0x202A...0x202E, 0x2066...0x2069: false
        default: true
        }
      }
    }
  }
#endif
