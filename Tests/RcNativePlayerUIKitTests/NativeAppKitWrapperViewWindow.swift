#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// A window of its own for each running case, deferred and never shown, so WindowServer holds none.
  /// Ended cases wait for the main actor to remove their players. In one window the layout engine
  /// kept a table over all of them, and it grew to gigabytes.
  @MainActor enum WrapperWindow {
    /// Holds the players of the running case.
    @TaskLocal static var containerOfRunningCase: NSView?

    static func make() -> (window: NSWindow, container: NSView) {
      let frame = NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side)
      let window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      let container = FlippedContainer(frame: frame)
      window.contentView?.addSubview(container)
      return (window, container)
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
      let (window, container) = await WrapperWindow.make()
      try await WrapperWindow.$containerOfRunningCase.withValue(container) {
        try await perform(
          function,
          thenCleanUp: {
            container.removeFromSuperview()
            window.close()
          })
      }
    }
  }

  final class FlippedContainer: NSView {
    override var isFlipped: Bool { true }
  }
#endif
