#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  #if canImport(RcNativePlayerCore)
    import RcNativePlayerCore
  #endif

  /// A document-level click area as VoiceOver reads and presses it.
  final class NativeMacClickAreaElement: NSAccessibilityElement {
    private weak var owner: NSView?
    private let area: NativeSwiftClickAreaSnapshot
    private let activate: () -> Void

    init(owner: NSView, area: NativeSwiftClickAreaSnapshot, activate: @escaping () -> Void) {
      self.owner = owner
      self.area = area
      self.activate = activate
      super.init()
      setAccessibilityRole(.button)
      setAccessibilityLabel(area.contentDescription ?? area.metadata ?? "Action")
    }

    override func accessibilityFrame() -> NSRect {
      let owner = self.owner
      let area = self.area
      return MainActor.assumeIsolated {
        guard let owner, let window = owner.window else { return .zero }
        let frame = NSRect(
          x: CGFloat(area.left), y: CGFloat(area.top),
          width: CGFloat(area.right - area.left), height: CGFloat(area.bottom - area.top))
        return window.convertToScreen(owner.convert(frame, to: nil))
      }
    }

    override func accessibilityPerformPress() -> Bool {
      activate()
      return true
    }
  }
#endif
