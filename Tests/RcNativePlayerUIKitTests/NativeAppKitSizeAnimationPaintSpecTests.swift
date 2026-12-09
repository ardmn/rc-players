#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// In a real AppKit window, a canvas drawing a box's measured width inks the width the box
  /// shows on every frame (AndroidX Component.java:842-846, CoreDocument.java:2433-2487
  /// @eea249910d72), and the final width as soon as a host event lands the motion.
  @MainActor @Suite struct NativeAppKitSizeAnimationPaintSpecTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// The canvas rasterizes a fractional width to whole pixels: one column either way.
    static let pixelTolerance: CGFloat = 1
    static let writtenWidth = AppKitSizeAnimationHost.writtenBoxWidth

    /// A box at `Documents.initialMeasuredBoxWidth` and a canvas inking its measured width.
    static func boxAndCanvas(
      hostConditions: NativeMacHostConditions = .activeAppWithMotion
    ) throws -> AppKitSizeAnimationHost {
      try AppKitSizeAnimationHost(
        document: Documents.boxInAFixedBoxBesideACanvas(
          initialWidth: Documents.initialMeasuredBoxWidth),
        hostConditions: hostConditions)
    }

    /// Writes `writtenWidth` on frame 1 and shows frame 2, inside the default 300 ms motion
    /// (AnimationSpec.java:43); returns the width the box shows there.
    static func startMotion(_ host: AppKitSizeAnimationHost) throws -> CGFloat {
      #expect(host.session.setFloat(writtenWidth, for: sizeAnimationHostValueName))
      try host.showFrame(1)
      try host.showFrame(2)
      return try host.boxBounds().width
    }

    /// Whether `shown` is strictly between the motion's ends, so the motion is running.
    static func isMidMotion(_ shown: CGFloat) -> Bool {
      let ends = [CGFloat(writtenWidth), CGFloat(Documents.initialMeasuredBoxWidth)]
      return shown > ends.min() ?? 0 && shown < ends.max() ?? 0
    }

    /// Whether the canvas inks `width` columns from its left edge.
    static func inks(_ ink: CGRect?, width: CGFloat) -> Bool {
      guard let ink else { return false }
      return abs(ink.width - width) <= pixelTolerance
    }

    @Test func midMotionTheCanvasInksTheWidthTheBoxShows() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }

      let shown = try Self.startMotion(host)

      try #require(Self.isMidMotion(shown), "the box shows \(shown)")
      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: shown), "inked \(String(describing: ink)), box \(shown)")
    }

    /// Host events that land a running motion: the documented contract
    /// (docs/design/RC_CONFORMANCE.md:183-186) is that it lands when its clock stops.
    enum LandingEvent: CaseIterable, CustomTestStringConvertible {
      case appResignsActive, reduceMotionTurnsOn

      var testDescription: String { "\(self)" }
    }

    @Test(arguments: LandingEvent.allCases)
    func aLandedMotionInksTheFinalWidthRightAfterTheEvent(_ event: LandingEvent) throws {
      let (reduceMotion, appIsInactive) = (NativeTestSwitch(), NativeTestSwitch())
      let host = try Self.boxAndCanvas(
        hostConditions: .switchable(reducesMotion: reduceMotion, appIsInactive: appIsInactive))
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      switch event {
      case .appResignsActive:
        appIsInactive.isOn = true
        host.postAppResignedActive()
      case .reduceMotionTurnsOn:
        reduceMotion.isOn = true
        host.postAccessibilityDisplayOptionsChanged()
      }

      let ink = try host.view.drawnInk()
      #expect(try host.boxBounds().width == CGFloat(Self.writtenWidth))
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    @Test func leavingTheWindowMidMotionInksTheFinalWidth() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      host.leaveTheWindow()

      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    /// A window resize re-measures the root and keeps the box's motion (CoreDocument.java:2327-2333,
    /// Component.java:816-818); the canvas still inks what the box shows.
    @Test func aWindowResizeMidMotionKeepsTheCanvasOnTheShownWidth() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      host.view.frame = NSRect(origin: .zero, size: sizeAnimationResizedViewport)
      host.layOut()

      let shown = try host.boxBounds().width
      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: shown), "inked \(String(describing: ink)), box \(shown)")
    }
  }

  extension NSView {
    /// The full-height box of the columns this view and its subviews ink, in its coordinates,
    /// after the layout pass a window runs before it displays.
    func drawnInk() throws -> CGRect? {
      layoutSubtreeIfNeeded()
      let image = try renderedImage()
      return try DrawnInk.columns(size: bounds.size) { context in
        context.draw(image, in: CGRect(origin: .zero, size: bounds.size))
      }
    }

    private func renderedImage() throws -> CGImage {
      let bitmap = try #require(bitmapImageRepForCachingDisplay(in: bounds))
      cacheDisplay(in: bounds, to: bitmap)
      return try #require(bitmap.cgImage)
    }
  }
#endif
