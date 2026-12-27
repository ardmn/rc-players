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
      case pixelBox, documentSize, frame, evidence
    }

    /// Enough to tell a leak from a constant, few enough that a failing run does no harm.
    private static let renderCount = 40
    /// AppKit keeps one text input window per process (`TUINSWindow`); a leak leaves `renderCount`.
    private static let appKitWindowAllowance = 3
    private static let side = 50

    @Test(arguments: Render.allCases)
    func windowsInTheWindowServerDoNotGrowWithRenders(render: Render) throws {
      let document = Self.boxDocument()
      let windowsBefore = try Self.windowServerWindowNumbers()

      for _ in 0..<Self.renderCount { try autoreleasepool { try Self.run(render, document) } }

      let windowsLeft = try Self.windowServerWindowNumbers().subtracting(windowsBefore)
      #expect(windowsLeft.count <= Self.appKitWindowAllowance)
    }

    /// Without this, a session whose windows the list does not show passes the test above for free.
    @Test func theListShowsAWindowThatIsNotDeferred() throws {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: Self.side, height: Self.side),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }

      #expect(try Self.windowServerWindowNumbers().contains(window.windowNumber))
    }

    private static func run(_ render: Render, _ document: Data) throws {
      switch render {
      case .pixelBox:
        _ = try NativeAppKitWindowController.renderPNG(
          data: document, pixelWidth: side, pixelHeight: side, density: 1)
      case .documentSize:
        _ = try NativeAppKitWindowController.renderPNG(data: document)
      case .frame:
        _ = try NativeAppKitWindowController.renderFrame(data: document, executionLimits: .init())
      case .evidence:
        _ = try NativeAppKitWindowController.measureEvidence(
          data: document, fixture: "box", iterations: 1, frames: 1, executionLimits: .init())
      }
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
