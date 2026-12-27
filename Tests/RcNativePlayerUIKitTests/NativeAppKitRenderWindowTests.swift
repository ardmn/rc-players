#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A host that renders many documents without a run loop, such as `rc-swift-render --worker`, must
  /// not collect WindowServer windows: their release at its exit stalls the whole Mac.
  /// Each test is synchronous on the main actor, so no other test opens a window meanwhile.
  @MainActor @Suite struct NativeAppKitRenderWindowTests {
    enum Render: CaseIterable {
      case pixelBox, documentSize, resizedFrame, evidence
    }

    /// Few enough that a failing run does no harm.
    private static let renderCount = 40
    private static let side = 50

    @Test(arguments: Render.allCases)
    func windowsInTheWindowServerDoNotGrowWithRenders(render: Render) throws {
      let document = Self.boxDocument()
      // The first render of a process opens AppKit's own text input window, which then stays.
      try autoreleasepool { try Self.run(render, document) }
      let windowsBefore = try Self.windowServerWindowNumbers()

      for _ in 0..<Self.renderCount { try autoreleasepool { try Self.run(render, document) } }

      #expect(try Self.windowServerWindowNumbers().subtracting(windowsBefore).isEmpty)
    }

    /// Without this, a session whose windows the list does not show passes the test above for free.
    @Test func theListShowsAWindowThatIsNotDeferred() throws {
      let windowsBefore = try Self.windowServerWindowNumbers()

      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: Self.side, height: Self.side),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }

      #expect(try !Self.windowServerWindowNumbers().subtracting(windowsBefore).isEmpty)
    }

    private static func run(_ render: Render, _ document: Data) throws {
      switch render {
      case .pixelBox:
        _ = try NativeAppKitWindowController.renderPNG(
          data: document, pixelWidth: side, pixelHeight: side, density: 1)
      case .documentSize:
        _ = try NativeAppKitWindowController.renderPNG(data: document)
      case .resizedFrame:
        _ = try NativeAppKitWindowController.renderFrame(
          data: document, executionLimits: .init(), steps: resizingSteps())
      case .evidence:
        _ = try NativeAppKitWindowController.measureEvidence(
          data: document, fixture: "box", iterations: 1, frames: 1, executionLimits: .init())
      }
    }

    /// Two taps, the second in a window twice as wide.
    private static func resizingSteps() throws -> [NativeMacInputStep] {
      let taps = [side, 2 * side].map { width in
        ["kind": "click", "width": width, "height": side] as [String: Any]
      }
      return try JSONDecoder().decode(
        [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: taps))
    }

    private static func boxDocument() -> Data {
      let wire = NativeTestWire()
      wire.header(width: side, height: side)
      wire.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
      wire.box(id: 10, size: Float(side))
      wire.u8(NativeSwiftWireOpcode.containerEnd)
      return wire.data
    }

    private static func windowServerWindowNumbers() throws -> Set<Int> {
      let windows = try #require(
        CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]])
      let processID = ProcessInfo.processInfo.processIdentifier
      return Set(
        windows.filter { $0[kCGWindowOwnerPID] as? Int32 == processID }
          .compactMap { $0[kCGWindowNumber] as? Int })
    }
  }
#endif
