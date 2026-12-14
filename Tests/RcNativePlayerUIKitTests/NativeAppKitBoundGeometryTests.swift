#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// A document that binds a component's measured size is resolved twice on AppKit: once before
  /// layout, then refined against the laid-out geometry. The refinement has to resolve the frame it
  /// is refining, at that frame's instant and wall clock, not whatever the process clock says.
  @MainActor @Suite struct NativeAppKitBoundGeometryTests {
    /// Animated, and binds its canvas's `componentWidth` / `componentHeight`.
    private static let animatedBoundDocument = "IndeterminateCircularProgress-400x400.rc"

    /// The indicator animates off `CONTINUOUS_SEC`, which a supplied wall clock owns, so a frozen
    /// `.capture` clock draws every instant alike. Each frame's wall clock is the capture instant
    /// advanced by the frame's own time, as a live host's would be.
    private func render(_ name: String, at timeSeconds: TimeInterval) throws -> Data {
      let wallClock = NativeSwiftWallClock(
        epochMillis: NativeSwiftWallClock.capture.epochMillis + Int64(timeSeconds * 1000))
      return try NativeAppKitWindowController.renderFrame(
        data: NativeTestFixtures.data(name), timeSeconds: timeSeconds, wallClock: wallClock,
        executionLimits: .init()
      ).png
    }

    @Test func aRefinedFrameIsTheRequestedInstant() throws {
      let first = try render(Self.animatedBoundDocument, at: 0.35)
      let again = try render(Self.animatedBoundDocument, at: 0.35)
      let start = try render(Self.animatedBoundDocument, at: 0)
      // The same instant and capture clock render the same pixels however long the process has run.
      #expect(first == again)
      // And the refinement kept the requested instant rather than falling back to the process's
      // own elapsed time, which is close to zero for both captures.
      #expect(first != start)
    }

    @Test func aStaticBoundDocumentRendersDeterministically() throws {
      let first = try render("TitleCardRemote-640x480.rc", at: 0)
      let again = try render("TitleCardRemote-640x480.rc", at: 0)
      #expect(first == again)
    }

    /// A host write before a layout pass makes that pass's refinement a new frame, which shows the
    /// write and delivers its frame effect once; a request at the same instant delivers none.
    @Test func aRefinementAfterAHostWriteDeliversItsFrameEffectOnce() throws {
      var deliveredHaptics = 0
      let host = try AppKitSizeAnimationHost(
        document: NativeTestDocuments.withAFrameHaptic(
          NativeSizeAnimationTestDocuments.canvasDrawingAMeasuredSize()),
        laysOut: false, animatesLayout: false,
        onEvent: { event in if case .haptic = event { deliveredHaptics += 1 } })
      defer { host.close() }
      let openedFrameHaptics = deliveredHaptics

      host.writeBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth)
      host.layOut()
      try host.showFrame(atSeconds: 0)

      #expect(openedFrameHaptics == 1)
      #expect(deliveredHaptics == 2)
      #expect(try host.boxBounds().width == CGFloat(AppKitSizeAnimationHost.writtenBoxWidth))
    }

    @Test func thePublicViewDeliversItsOpeningFrameHapticToTheHandlerAndAsAnEvent() throws {
      var handledHapticTypes: [Int] = []
      var deliveredEvents: [RemoteComposeNativePlayerEvent] = []

      _ = try NativeAppKitWindowController.makeView(
        data: NativeTestDocuments.withAFrameHaptic(
          NativeSizeAnimationTestDocuments.canvasDrawingAMeasuredSize()),
        hapticHandler: { handledHapticTypes.append($0) },
        onEvent: { deliveredEvents.append($0) })

      #expect(handledHapticTypes.count == 1)
      #expect(deliveredEvents == handledHapticTypes.map { .haptic(type: $0) })
    }

    /// The public view reports its opening frame's diagnostics to the host once; a document in the
    /// supported profile has no issues.
    @Test func thePublicViewReportsItsOpeningDiagnosticsToTheHost() throws {
      var reportedDiagnostics: [RemoteComposeNativePlayerDiagnostics] = []

      _ = try NativeAppKitWindowController.makeView(
        data: NativeTestFixtures.data("TitleCardRemote-640x480.rc"),
        onDiagnostics: { reportedDiagnostics.append($0) })

      #expect(reportedDiagnostics.count == 1)
      #expect(reportedDiagnostics.first?.isPartial == false)
    }
  }
#endif
