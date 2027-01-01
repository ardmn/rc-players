#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// The one window of these suites: deferred and never shown, so WindowServer holds none.
  @MainActor enum WrapperWindow {
    /// Holds the players of the running case.
    @TaskLocal static var containerOfRunningCase: NSView?

    static let window: NSWindow = {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side),
        styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      return window
    }()

    static func addContainer() -> NSView {
      let side = WrapperDocument.side
      let container = FlippedContainer(frame: NSRect(x: 0, y: 0, width: side, height: side))
      window.contentView?.addSubview(container)
      return container
    }
  }

  /// Removes each case's players from the window when the case ends; `WrapperPlayer` needs it.
  struct RemovesWrapperPlayers: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> Self? {
      testCase == nil ? nil : self
    }

    func provideScope(
      for test: Test, testCase: Test.Case?,
      performing function: @Sendable () async throws -> Void
    ) async throws {
      let container = await WrapperWindow.addContainer()
      try await WrapperWindow.$containerOfRunningCase.withValue(container) {
        try await perform(function, thenCleanUp: { container.removeFromSuperview() })
      }
    }
  }

  private final class FlippedContainer: NSView {
    override var isFlipped: Bool { true }
  }
#endif
