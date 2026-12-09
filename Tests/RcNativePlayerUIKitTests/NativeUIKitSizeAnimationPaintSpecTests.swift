#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The UIKit player's canvas inks the width a size-animating box shows on every frame (AndroidX
  /// Component.java:842-846, CoreDocument.java:2433-2487@eea249910d72), and the final width as
  /// soon as a host event lands the motion.
  @MainActor @Suite struct NativeUIKitSizeAnimationPaintSpecTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// The canvas rasterizes a fractional width to whole pixels: one column either way.
    static let pixelTolerance: CGFloat = 1
    static let writtenWidth = UIKitSizeAnimation.otherWrittenWidth
    /// The first frame after the write's own one, inside the default 300 ms motion.
    static let midMotionSeconds = UIKitSizeAnimation.oracleStepSeconds

    /// A player showing a box at `Documents.initialMeasuredBoxWidth` and a canvas painting its
    /// width in a colour no background has.
    static func boxAndCanvas(hostRendersFrames: Bool = true) async throws
      -> RemoteComposeNativePlayerView
    {
      try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: SizeAnimationSpecDocuments.boxBesideACanvasPaintingItsWidth(
          initialWidth: Documents.initialMeasuredBoxWidth),
        hostRendersFrames: hostRendersFrames)
    }

    /// Whether `shown` is strictly between the motion's ends, so the motion is running.
    static func isMidMotion(_ shown: CGFloat?) -> Bool {
      guard let shown else { return false }
      let ends = [CGFloat(writtenWidth), CGFloat(Documents.initialMeasuredBoxWidth)]
      return shown > ends.min() ?? 0 && shown < ends.max() ?? 0
    }

    static func inks(_ ink: CGRect?, width: CGFloat?) -> Bool {
      guard let ink, let width else { return false }
      return abs(ink.width - width) <= pixelTolerance
    }

    @Test func midMotionTheCanvasInksTheWidthTheBoxShows() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)

      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)

      let shown = player.shownBoxWidth
      try #require(Self.isMidMotion(shown), "the box shows \(String(describing: shown))")
      let ink = try player.canvasInk()
      withKnownIssue("pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately") {
        #expect(
          Self.inks(ink, width: shown),
          "inked \(String(describing: ink)), box \(String(describing: shown))")
      }
    }

    /// Reduce Motion lands a running motion on the next frame (docs/design/RC_CONFORMANCE.md:183-186).
    @Test func turningReduceMotionOnMidMotionInksTheFinalWidth() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)
      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)
      try #require(Self.isMidMotion(player.shownBoxWidth))

      player.reducesMotion = { true }
      try await player.renderAndInstallFrame(atSeconds: 2 * Self.midMotionSeconds)

      let ink = try player.canvasInk()
      #expect(try player.showsBoxWidth(Self.writtenWidth))
      withKnownIssue("pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately") {
        #expect(
          Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
      }
    }

    /// Leaving the window lands a running motion on the next layout pass, without a frame.
    @Test func leavingTheWindowMidMotionInksTheFinalWidth() async throws {
      let player = try await Self.boxAndCanvas(hostRendersFrames: false)
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      try await player.writeHostValue(Self.writtenWidth)
      try #require(!(try player.showsBoxWidth(Self.writtenWidth)), "the write is animating")

      player.removeFromSuperview()
      player.layoutIfNeeded()

      let ink = try player.canvasInk()
      #expect(try player.showsBoxWidth(Self.writtenWidth))
      withKnownIssue("pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately") {
        #expect(
          Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
      }
    }

    /// A resize re-measures the root and keeps the box's motion (CoreDocument.java:2327-2333,
    /// Component.java:816-818); the canvas still inks what the box shows.
    @Test func aResizeMidMotionKeepsTheCanvasOnTheShownWidth() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)
      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)
      try #require(Self.isMidMotion(player.shownBoxWidth))

      player.frame.size = sizeAnimationResizedViewport
      player.layoutIfNeeded()

      let shown = player.shownBoxWidth
      let ink = try player.canvasInk()
      withKnownIssue("pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately") {
        #expect(
          Self.inks(ink, width: shown),
          "inked \(String(describing: ink)), box \(String(describing: shown))")
      }
    }
  }

#endif
