#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeAppKitSizeAnimationTests {
    /// When the AppKit host gets no more frames (no window, an inactive app, Reduce Motion) a size
    /// change lands at once instead of waiting; otherwise the frame driver runs until it lands.
    @MainActor @Suite struct Landing {
      /// With no window the frame driver is idle, so a write shows at once instead of waiting for
      /// frames that never come (the UIKit player does the same).
      @Test func aWriteToAViewWithoutAWindowShowsAtOnce() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(), inWindow: false)

        try host.showBoxWidth(writtenWidth, atFrame: 1)

        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// An inactive app's frame driver is idle too, so a write shows at once there as well.
      @Test func aWriteWhileTheAppIsInactiveShowsAtOnce() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(),
          hostConditions: .switchable(appIsInactive: NativeTestSwitch(isOn: true)))
        defer { host.close() }

        try host.showBoxWidth(writtenWidth, atFrame: 1)

        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// Under Reduce Motion a write shows on its own frame without animating, as AndroidX with
      /// animations off (Component.java:777).
      @Test func underReduceMotionAWriteShowsOnItsOwnFrame() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(),
          hostConditions: .switchable(reducesMotion: NativeTestSwitch(isOn: true)))
        defer { host.close() }

        try host.showBoxWidth(writtenWidth, atFrame: 1)

        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// The AppKit document clock pauses under Reduce Motion, which could never finish a running
      /// animation, so turning Reduce Motion on lands it on the next frame.
      @Test func turningReduceMotionOnMidAnimationLandsIt() throws {
        let reduceMotion = NativeTestSwitch()
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(),
          hostConditions: .switchable(reducesMotion: reduceMotion))
        defer { host.close() }
        let midAnimationWidth = try host.boxWidthMidAnimation()

        reduceMotion.isOn = true
        host.postAccessibilityDisplayOptionsChanged()

        #expect(midAnimationWidth != CGFloat(writtenWidth), "the animation was running")
        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// An inactive app stops the frames a running animation needs; AndroidX's system clock would
      /// have ended it meanwhile (RemoteComposeView.java:1351, RemoteComposePlayer.kt:232), so it
      /// lands at once.
      @Test func theAppGoingInactiveMidAnimationLandsIt() throws {
        let appIsInactive = NativeTestSwitch()
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(),
          hostConditions: .switchable(appIsInactive: appIsInactive))
        defer { host.close() }
        let midAnimationWidth = try host.boxWidthMidAnimation()

        appIsInactive.isOn = true
        host.postAppResignedActive()

        #expect(midAnimationWidth != CGFloat(writtenWidth), "the animation was running")
        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// A box moving inside a container whose size holds still lands too, though nothing makes
      /// that container lay its children out again but the landing itself.
      @Test func theAppGoingInactiveLandsABoxInAFixedContainer() throws {
        let appIsInactive = NativeTestSwitch()
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxInAFixedBoxBesideACanvas(
            initialWidth: Documents.initialMeasuredBoxWidth),
          hostConditions: .switchable(appIsInactive: appIsInactive))
        defer { host.close() }
        #expect(host.session.setFloat(writtenWidth, for: sizeAnimationHostValueName))
        try host.showFrame(1)
        try host.showFrame(2)
        let midAnimationWidth = try host.boxBounds().width

        appIsInactive.isOn = true
        host.postAppResignedActive()

        #expect(midAnimationWidth != CGFloat(writtenWidth), "the animation was running")
        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// Each host event that lands a box moving in a container whose size holds shows the box and
      /// a canvas reading its width at the landed width at once, without another frame.
      @Test(arguments: LandingEvent.allCases)
      func aLandingShowsTheBoxAndTheCanvasReadingItAtOnce(event: LandingEvent) throws {
        let reduceMotion = NativeTestSwitch()
        let appIsInactive = NativeTestSwitch()
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxInAFixedBoxBesideACanvas(
            initialWidth: Documents.initialMeasuredBoxWidth),
          hostConditions: .switchable(reducesMotion: reduceMotion, appIsInactive: appIsInactive))
        defer { host.close() }
        #expect(host.session.setFloat(writtenWidth, for: sizeAnimationHostValueName))
        try host.showFrame(1)
        try host.showFrame(2)
        let midAnimationWidth = try host.boxBounds().width
        let midAnimationInk = try host.drawnRectWidth()

        switch event {
        case .appResignsActive:
          appIsInactive.isOn = true
          host.postAppResignedActive()
        case .reduceMotionTurnsOn:
          reduceMotion.isOn = true
          host.postAccessibilityDisplayOptionsChanged()
        case .viewLeavesTheWindow:
          host.leaveTheWindow()
        case .windowResizes:
          host.resizeWindow(to: sizeAnimationResizedViewport)
        }
        let landedWidth = try host.boxBounds().width
        let landedInk = try host.drawnRectWidth()

        #expect(midAnimationWidth != CGFloat(writtenWidth), "the animation was running")
        #expect(midAnimationInk == midAnimationWidth)
        #expect(landedWidth == CGFloat(writtenWidth))
        #expect(landedInk == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// A host event that stops a running size animation by landing it.
      enum LandingEvent: CaseIterable {
        case appResignsActive, reduceMotionTurnsOn, viewLeavesTheWindow, windowResizes
      }

      /// Leaving the window stops its frames as well, so a running animation lands at once.
      @Test func leavingTheWindowMidAnimationLandsIt() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndVisibility())
        defer { host.close() }
        let midAnimationWidth = try host.boxWidthMidAnimation()

        host.view.removeFromSuperview()

        #expect(midAnimationWidth != CGFloat(writtenWidth), "the animation was running")
        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
      }

      /// A host that resolves every frame at one document time does not hold a motion: it ends on
      /// the system clock, as AndroidX times motions (RemoteComposeView.java:1351,
      /// RemoteComposePlayer.kt:232).
      @Test func aHostRenderingAtOneTimeStillEndsAMotion() throws {
        let systemClock = NativeTestSystemClock()
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility(),
          hostConditions: .switchable(systemClock: systemClock))
        defer { host.close() }
        let writeFrame = 1
        try host.showBoxWidth(writtenWidth, atFrame: writeFrame)

        systemClock.seconds += SizeAnimationFrameClock.defaultMotionSeconds
        try host.showFrame(writeFrame)

        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      /// A write's frame drives the display link until the animation lands; the frame it lands on
      /// idles the driver, so no display-link frame resolves after it.
      @Test func theFrameDriverRunsTheDisplayLinkUntilTheChangeLands() async throws {
        let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndVisibility())
        defer { host.close() }
        // An hour in, which the view's own clock, read by its display-link frames, does not reach
        // during a test: such a frame goes back in time and cannot land a motion.
        let writeSeconds: TimeInterval = 3_600

        host.writeBoxWidth(writtenWidth)
        try host.showFrame(atSeconds: writeSeconds)
        await drainMainQueue()
        let modeWhileAnimating = host.view.frameDriverMode
        try host.showFrame(
          atSeconds: writeSeconds
            + SizeAnimationFrameClock.seconds(ofFrame: SizeAnimationFrameClock.settledFrame)
        )

        #expect(modeWhileAnimating == .displayLink)
        #expect(
          host.view.frameDriverMode == .idle, "the frame the change lands on asks for no other")
      }

      /// The app resigning active lands only the view whose host it concerns: another test's view
      /// in the same process keeps animating.
      @Test func theAppGoingInactiveLeavesAnotherHostsAnimationRunning() throws {
        let resigning = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility())
        defer { resigning.close() }
        let other = try AppKitSizeAnimationHost(
          document: Documents.boxWithAHostWidthAndVisibility())
        defer { other.close() }
        _ = try resigning.boxWidthMidAnimation()
        _ = try other.boxWidthMidAnimation()

        resigning.postAppResignedActive()

        #expect(!resigning.requestsFrames, "the resigning host's animation landed")
        #expect(other.requestsFrames, "the other host's animation is still running")
      }

      typealias Documents = NativeSizeAnimationTestDocuments

      private let writtenWidth = AppKitSizeAnimationHost.writtenBoxWidth
    }
  }
#endif
