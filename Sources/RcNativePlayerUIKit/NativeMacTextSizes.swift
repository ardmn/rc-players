#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// What one view measured of its text. Its text keeps its overflow and line limit.
  @MainActor final class NativeMacTextSizes<Space: Hashable, Autosized> {
    /// What one layout found: the block, and whether the text stood whole on one line.
    struct Measurement {
      let size: CGSize
      let fitsOnOneLine: Bool
    }

    private static var capacity: Int { 16 }
    private var words = ""
    private var font: NSFont?
    /// The size the label's text takes at each width it was offered, so one width is laid out once.
    private var measured: [(offeredWidth: CGFloat, size: CGSize, fitsOnOneLine: Bool)] = []
    /// What autosize chose for each space this text was measured in. The size is the one the
    /// constraint it was measured under gave — as Compose chooses it — so layout reuses it rather
    /// than searching again inside the box it produced, where "strictly shorter" would pick a
    /// smaller one.
    var autosizedTexts: [Space: Autosized] = [:]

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
