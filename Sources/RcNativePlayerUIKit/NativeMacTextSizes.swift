#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// The size a label's text takes at each width it was offered, so one width is laid out once.
  /// One store serves one view, whose text keeps its overflow and line limit.
  @MainActor struct NativeMacTextSizes {
    /// What one layout found: the block, and whether the text stood whole on one line.
    struct Measurement {
      let size: CGSize
      let fitsOnOneLine: Bool
    }

    private static let capacity = 16
    private var words = ""
    private var font: NSFont?
    private var measured: [(offeredWidth: CGFloat, size: CGSize, fitsOnOneLine: Bool)] = []

    /// The height of the text within `width`.
    mutating func height(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      measure: (CGFloat) -> Measurement
    ) -> CGFloat {
      // Dots change a block's width and keep its height, so a height is asked as of clipped text.
      size(of: label, text: text, within: width, lineBreak: .clip, measure: measure).height
    }

    /// The block the text takes within `width`, which `measure` lays out when no stored one serves.
    mutating func size(
      of label: NSTextField, text: NativeSwiftTextSnapshot, within width: CGFloat,
      lineBreak: NativeResolvedLineBreak? = nil, measure: (CGFloat) -> Measurement
    ) -> CGSize {
      guard width > 0 else { return .zero }
      if !NativeRedrawEquality.same(words, text.value) || font != label.font {
        words = text.value
        font = label.font
        measured.removeAll(keepingCapacity: true)
      }
      // Where dots go depends on the room, so with dots a block's width serves its offer alone.
      let lineBreak = lineBreak ?? NativeTextPolicy.lineBreak(overflow: text.overflow)
      let servesNarrower = lineBreak == .clip || lineBreak == .wordWrap
      // A text that stood whole on one line takes the same block in any wider room.
      if let known = measured.first(where: {
        let narrowest =
          servesNarrower || $0.fitsOnOneLine ? min($0.size.width, $0.offeredWidth) : $0.offeredWidth
        return narrowest <= width && ($0.fitsOnOneLine || width <= $0.offeredWidth)
      }) {
        return known.size
      }
      let found = measure(width)
      if measured.count == Self.capacity { measured.removeAll(keepingCapacity: true) }
      measured.append((offeredWidth: width, size: found.size, fitsOnOneLine: found.fitsOnOneLine))
      return found.size
    }
  }
#endif
