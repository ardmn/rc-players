#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// A document-level click area as VoiceOver reads and presses it.
  final class NativeMacClickAreaElement: NSAccessibilityElement {
    /// The document view; nil once it is gone or while the host hides it.
    private let shownOwner: @MainActor () -> NSView?
    private let area: NativeSwiftClickAreaSnapshot
    private let activate: @MainActor () -> Void

    init(
      area: NativeSwiftClickAreaSnapshot, shownOwner: @escaping @MainActor () -> NSView?,
      activate: @escaping @MainActor () -> Void
    ) {
      self.shownOwner = shownOwner
      self.area = area
      self.activate = activate
      super.init()
      setAccessibilityRole(.button)
    }

    override func isAccessibilityElement() -> Bool {
      MainActor.assumeIsolated { [shownOwner] in shownOwner() != nil }
    }

    override func accessibilityLabel() -> String? {
      isAccessibilityElement() ? area.contentDescription ?? area.metadata ?? "Action" : nil
    }

    override func accessibilityFrame() -> NSRect {
      MainActor.assumeIsolated { [shownOwner, area] in
        guard let owner = shownOwner(), let window = owner.window else { return .zero }
        let frame = NSRect(
          x: CGFloat(area.left), y: CGFloat(area.top),
          width: CGFloat(area.right - area.left), height: CGFloat(area.bottom - area.top))
        return window.convertToScreen(owner.convert(frame, to: nil))
      }
    }

    override func accessibilityPerformPress() -> Bool {
      guard isAccessibilityElement() else { return false }
      MainActor.assumeIsolated { [activate] in activate() }
      return true
    }
  }
#endif
