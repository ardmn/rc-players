#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// A document that binds a component's measured size is resolved twice on AppKit: once before
  /// layout, then refined against the laid-out geometry. The refinement has to resolve the frame it
  /// is refining, at that frame's instant and wall clock, not whatever the process clock says.
  @MainActor @Suite struct NativeAppKitBoundGeometryTests {
    /// Animated, and binds its canvas's `componentWidth` / `componentHeight`.
    private static let animatedBoundDocument = "IndeterminateCircularProgress-400x400.rc"

    /// A clock that never reaches a capture's frame deadline, so the passes stop only once the
    /// geometry settles and the capture does not depend on machine load.
    private static let stoppedClock: @MainActor () -> TimeInterval = { 0 }

    /// The indicator animates off `CONTINUOUS_SEC`, which a supplied wall clock owns, so a frozen
    /// `.capture` clock draws every instant alike. Each frame's wall clock is the capture instant
    /// advanced by the frame's own time, as a live host's would be.
    private func render(_ name: String, at timeSeconds: TimeInterval) throws -> Data {
      let wallClock = NativeSwiftWallClock(
        epochMillis: NativeSwiftWallClock.capture.epochMillis + Int64(timeSeconds * 1000))
      return try NativeAppKitWindowController.renderFrame(
        data: NativeTestFixtures.data(name), timeSeconds: timeSeconds, wallClock: wallClock,
        executionLimits: .init(),
        displayFrames: NativeMacViewDisplayFrames(clock: Self.stoppedClock)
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

    private let oversizedClipFixture = "RoundedClipOversized-80x44.rc"
    private let normalViewport = CGSize(width: 80, height: 44)
    private let shortViewportHeight: CGFloat = 20

    @Test func oversizedRoundedClipMatchesThePillSilhouette() throws {
      let png = try NativeAppKitWindowController.renderPNG(
        data: NativeTestFixtures.data(oversizedClipFixture),
        pixelWidth: Int(normalViewport.width), pixelHeight: Int(normalViewport.height), density: 1)
      let image = try #require(NSBitmapImageRep(data: png))
      let redThreshold: CGFloat = 0.75
      let otherChannelLimit: CGFloat = 0.37
      var redPixels = 0
      for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
          let color = try #require(image.colorAt(x: x, y: y))
          if color.redComponent > redThreshold && color.greenComponent < otherChannelLimit
            && color.blueComponent < otherChannelLimit && color.alphaComponent > 0.5
          {
            redPixels += 1
          }
        }
      }
      // SwiftUI's circular rectangle and AndroidX both paint about 3,100 red pixels.
      #expect((3_075...3_135).contains(redPixels))
    }

    @Test func roundedClipTracksTheSameViewThroughViewportResizes() throws {
      let view = try NativeAppKitWindowController.makeView(
        data: NativeTestFixtures.data(oversizedClipFixture))
      view.frame.size = normalViewport
      view.layoutSubtreeIfNeeded()
      let clipped = try #require(roundedClipView(in: view))
      let layer = try #require(clipped.layer)
      #expect(layer.cornerRadius == normalViewport.height / 2)

      view.frame.size.height = shortViewportHeight
      view.layoutSubtreeIfNeeded()
      #expect(roundedClipView(in: view) === clipped)
      #expect(layer.cornerRadius == shortViewportHeight / 2)

      view.frame.size = normalViewport
      view.layoutSubtreeIfNeeded()
      #expect(layer.cornerRadius == normalViewport.height / 2)
    }

    private func roundedClipView(in view: NSView) -> NSView? {
      if view.layer?.masksToBounds == true { return view }
      for child in view.subviews {
        if let clipped = roundedClipView(in: child) { return clipped }
      }
      return nil
    }
  }
#endif
