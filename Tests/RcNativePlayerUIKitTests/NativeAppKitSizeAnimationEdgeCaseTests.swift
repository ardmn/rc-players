#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Edge cases of size animation on the AppKit views: growth from 0, graphics layers, non-finite
  /// writes, frozen, backward and huge clocks, hiding, relayout, Reduce Motion, leaving the window
  /// and stacked writes. Every motion must land exactly on its target and show nothing non-finite.
  @MainActor @Suite(.serialized) struct NativeAppKitSizeAnimationEdgeCaseTests {
    private typealias Documents = NativeSizeAnimationTestDocuments
    private typealias FrameClock = SizeAnimationFrameClock

    private static let writtenWidth = CGFloat(AppKitSizeAnimationHost.writtenBoxWidth)
    private static let initialWidth = CGFloat(Documents.initialMeasuredBoxWidth)
    private static let boxHeight = CGFloat(Documents.boxHeight)
    /// The frame a write lands on and the frames after it, up to one where any motion has ended.
    private static let firstWriteFrame = 1
    private static let framesThroughTheMotion = (firstWriteFrame + 1)...FrameClock.settledFrame
    /// A host clock far from 0, as one counting from an epoch: a Double still tells frames apart.
    private static let hugeClockSeconds: TimeInterval = 1e15

    // MARK: - Growth from 0 and graphics layers

    /// AndroidX lays a child out in its parent's target size and animates it as its own component
    /// (Component.java:776-829): a child filling a box growing from 0 is positive while it grows,
    /// as wide as the box on each frame, and lands with it.
    @Test func aChildFillingABoxGrowingFromZeroGrowsWithIt() throws {
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxWithAFillingChild(initialWidth: 0))
      defer { host.close() }

      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)
      let frames = try Self.framesThroughTheMotion.map { frame in
        try host.showFrame(frame)
        return try (box: host.boxBounds(), child: host.bounds(of: Documents.fillingChildID))
      }

      #expect(frames.allSatisfy { Self.isFiniteAndNotNegative($0.box) })
      #expect(frames.allSatisfy { Self.isFiniteAndNotNegative($0.child) })
      #expect(frames.contains { $0.child.width > 0 && $0.child.width < Self.writtenWidth })
      #expect(
        frames.allSatisfy { abs($0.child.width - $0.box.width) <= sizeAnimationBoundsTolerance },
        "\(frames.map { ($0.box.width, $0.child.width) })")
      #expect(frames.last?.child.size == CGSize(width: Self.writtenWidth, height: Self.boxHeight))
    }

    /// A graphics layer only paints (AndroidX GraphicsLayerModifierOperation draws through a layer
    /// after layout), so a rotated or scaled box animates its layout bounds as a plain one: its
    /// filling child matches it every frame and both land on the written size.
    @Test(arguments: Self.graphicsLayers)
    func aBoxDrawnThroughAGraphicsLayerAnimatesItsLayoutBounds(
      graphicsLayer: [NativeSizeAnimationTestDocuments.GraphicsLayerAttribute]
    ) throws {
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxWithAFillingChild(graphicsLayer: graphicsLayer))
      defer { host.close() }

      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)
      let frames = try Self.framesThroughTheMotion.map { frame in
        try host.showFrame(frame)
        return try (box: host.boxBounds(), child: host.bounds(of: Documents.fillingChildID))
      }

      let written = CGSize(width: Self.writtenWidth, height: Self.boxHeight)
      #expect(
        frames.contains { $0.box.width > Self.writtenWidth && $0.box.width < Self.initialWidth })
      #expect(
        frames.allSatisfy { Self.sizesMatch($0.box.size, $0.child.size) },
        "\(frames.map { ($0.box.size, $0.child.size) })")
      #expect(frames.last?.box.size == written)
      #expect(frames.last?.child.size == written)
    }

    /// A quarter and an eighth of a turn, and half the size on both axes.
    nonisolated static let graphicsLayers:
      [[NativeSizeAnimationTestDocuments.GraphicsLayerAttribute]] = [
        [(NativeSwiftGraphicsLayerAttribute.rotationZ, quarterTurnDegrees)],
        [(NativeSwiftGraphicsLayerAttribute.rotationZ, quarterTurnDegrees / 2)],
        [
          (NativeSwiftGraphicsLayerAttribute.scaleX, halfScale),
          (NativeSwiftGraphicsLayerAttribute.scaleY, halfScale),
        ],
      ]
    nonisolated private static let quarterTurnDegrees: Float = 90
    nonisolated private static let halfScale: Float = 0.5

    // MARK: - Non-finite writes

    /// A host may write NaN or an infinity: no frame shows a non-finite or negative size, and the
    /// next finite write lands and a later one animates again (the spec's "nothing NaN" rule).
    @Test(arguments: [Float.nan, .infinity, -.infinity])
    func aNonFiniteWriteShowsNoNonFiniteFrameAndLaterWritesAnimate(nonFiniteWidth: Float) throws {
      let secondWriteFrame = FrameClock.settledFrame + 1
      let midSecondMotionFrame = secondWriteFrame + 2
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }

      _ = host.session.setFloat(nonFiniteWidth, for: Documents.measuredBoxWidthName)
      let afterNonFinite = try [Self.firstWriteFrame, Self.firstWriteFrame + 1].map { frame in
        try host.showFrame(frame)
        return try [host.boxBounds(), host.bounds(of: Documents.followingBoxID)]
      }
      try host.showBoxWidth(
        AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame + 2)
      try host.showFrame(FrameClock.settledFrame)
      let landed = try host.boxBounds().width
      try host.showBoxWidth(Documents.initialMeasuredBoxWidth, atFrame: secondWriteFrame)
      try host.showFrame(midSecondMotionFrame)
      let midSecondMotion = try host.boxBounds().width

      #expect(afterNonFinite.joined().allSatisfy(Self.isFiniteAndNotNegative), "\(afterNonFinite)")
      #expect(landed == Self.writtenWidth)
      #expect(midSecondMotion > Self.writtenWidth && midSecondMotion < Self.initialWidth)
    }

    // MARK: - Host clocks

    /// A host that renders every frame at one document time still ends a motion: AndroidX times
    /// motions on the system clock (RemoteComposeView.java:1351), which moves on regardless.
    @Test func aFrozenDocumentClockStillAnimatesAndLandsOnSystemTime() throws {
      let systemClock = NativeTestSystemClock()
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxFollowingAMeasuredWidth(),
        hostConditions: .switchable(systemClock: systemClock))
      defer { host.close() }
      let frozenSeconds = FrameClock.seconds(ofFrame: Self.firstWriteFrame)

      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)
      let widths = try Self.framesThroughTheMotion.map { frame in
        systemClock.seconds = FrameClock.seconds(ofFrame: frame)
        try host.showFrame(atSeconds: frozenSeconds)
        return try host.boxBounds().width
      }

      #expect(widths.contains { $0 > Self.writtenWidth && $0 < Self.initialWidth }, "\(widths)")
      #expect(widths.last == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    /// A host clock that jumps back mid-motion holds the motion on its path until the clock is past
    /// its end again, then lands it: AndroidX reads a host's own clock too
    /// (RemoteComposeView.java:285-289, 1351) and times a motion from its start
    /// (AnimateMeasure.java:284).
    @Test func aDocumentClockGoingBackMidAnimationLandsOnceItCatchesUp() throws {
      let laterSeconds: TimeInterval = 10
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }
      host.writeBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth)
      try host.showFrame(atSeconds: laterSeconds)
      try host.showFrame(
        atSeconds: laterSeconds + FrameClock.seconds(ofFrame: Self.firstWriteFrame))

      let widthsWhileBehind = try (0...FrameClock.settledFrame).map { frame in
        try host.showFrame(frame)
        return try host.boxBounds().width
      }
      let widthsAfterCatchingUp = try (0...FrameClock.settledFrame).map { frame in
        try host.showFrame(atSeconds: laterSeconds + FrameClock.seconds(ofFrame: frame))
        return try host.boxBounds().width
      }

      let widths = widthsWhileBehind + widthsAfterCatchingUp
      #expect(widths.allSatisfy { $0 >= Self.writtenWidth && $0 <= Self.initialWidth }, "\(widths)")
      #expect(widthsAfterCatchingUp.last == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    /// A huge document clock animates as one near 0: AndroidX counts elapsed time from the start
    /// (AnimateMeasure.java:284-287), not the clock's magnitude.
    @Test func aHugeDocumentClockAnimatesAndLands() throws {
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }
      try host.showFrame(atSeconds: Self.hugeClockSeconds)

      host.writeBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth)
      let widths = try (Self.firstWriteFrame...FrameClock.settledFrame).map { frame in
        try host.showFrame(atSeconds: Self.hugeClockSeconds + FrameClock.seconds(ofFrame: frame))
        return try host.boxBounds().width
      }

      #expect(widths.allSatisfy { $0.isFinite }, "\(widths)")
      #expect(widths.contains { $0 > Self.writtenWidth && $0 < Self.initialWidth }, "\(widths)")
      #expect(widths.last == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    // MARK: - Hiding

    /// A box made gone mid-motion stops asking for frames once the motion's time is over, and
    /// shown again it shows its target: never stuck mid-way or animating out of sight.
    @Test func aBoxHiddenMidAnimationStopsAskingForFramesAndShowsItsTargetAgain() throws {
      let hideFrame = 3
      let showFrame = FrameClock.settledFrame
      let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndVisibility())
      defer { host.close() }
      _ = try host.boxWidthMidAnimation()

      try host.showBoxVisibility(NativeSwiftVisibility.gone, atFrame: hideFrame)
      try host.showFrame(showFrame - 1)
      let hiddenAsksForFrames = host.requestsFrames
      try host.showBoxVisibility(NativeSwiftVisibility.visible, atFrame: showFrame)
      try host.showFrame(showFrame + FrameClock.settledFrame)

      #expect(!hiddenAsksForFrames)
      #expect(try host.boxBounds().width == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    /// Hidden and shown again inside the motion, the box shows finite bounds on the motion's path
    /// and still lands on the written width.
    @Test func aBoxShownAgainMidAnimationLandsOnItsTarget() throws {
      let hideFrame = 3
      let showFrame = hideFrame + 2
      let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndVisibility())
      defer { host.close() }
      _ = try host.boxWidthMidAnimation()
      try host.showBoxVisibility(NativeSwiftVisibility.gone, atFrame: hideFrame)

      try host.showBoxVisibility(NativeSwiftVisibility.visible, atFrame: showFrame)
      let shownAgain = try host.boxBounds().width
      try host.showFrame(FrameClock.settledFrame)

      #expect(shownAgain >= Self.writtenWidth && shownAgain <= Self.initialWidth)
      #expect(try host.boxBounds().width == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    // MARK: - Relayout of the same views

    /// Laying every view out again after a motion landed changes nothing and starts nothing, and
    /// the same views animate the next write from where they landed.
    @Test func reusedViewsStayLandedAndAnimateTheNextWrite() throws {
      let secondWriteFrame = FrameClock.settledFrame + 1
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }
      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)
      try host.showFrame(FrameClock.settledFrame)

      host.layOutEveryViewAgain()
      let relaidOut = try host.boxBounds().width
      let relayoutAsksForFrames = host.requestsFrames
      try host.showBoxWidth(Documents.initialMeasuredBoxWidth, atFrame: secondWriteFrame)
      let writeFrame = try host.boxBounds().width
      try host.showFrame(secondWriteFrame + 2)
      let midMotion = try host.boxBounds().width

      #expect(relaidOut == Self.writtenWidth)
      #expect(!relayoutAsksForFrames)
      #expect(writeFrame == Self.writtenWidth, "the motion starts where the last one landed")
      #expect(midMotion > Self.writtenWidth && midMotion < Self.initialWidth)
    }

    // MARK: - Reduce Motion and the view's switch

    /// Under Reduce Motion a write shows on its own frame (AndroidX with animations off,
    /// Component.java:777); once it is off again, the next write animates.
    @Test func reduceMotionSnapsAndTurningItOffAnimatesAgain() throws {
      let secondWriteFrame = Self.firstWriteFrame + 1
      let reducesMotion = NativeTestSwitch(isOn: true)
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxFollowingAMeasuredWidth(),
        hostConditions: .switchable(reducesMotion: reducesMotion))
      defer { host.close() }

      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)
      let snapped = try host.boxBounds().width
      let snappedAsksForFrames = host.requestsFrames
      reducesMotion.isOn = false
      host.postAccessibilityDisplayOptionsChanged()
      try host.showBoxWidth(Documents.initialMeasuredBoxWidth, atFrame: secondWriteFrame)
      try host.showFrame(secondWriteFrame + 2)
      let animated = try host.boxBounds().width

      #expect(snapped == Self.writtenWidth)
      #expect(!snappedAsksForFrames)
      #expect(animated > Self.writtenWidth && animated < Self.initialWidth)
    }

    /// A view made with animations off shows every write on its own frame and asks for no more.
    @Test func aViewWithLayoutAnimationsOffShowsAWriteAtOnce() throws {
      let host = try AppKitSizeAnimationHost(
        document: Documents.boxFollowingAMeasuredWidth(), animatesLayout: false)
      defer { host.close() }

      try host.showBoxWidth(AppKitSizeAnimationHost.writtenBoxWidth, atFrame: Self.firstWriteFrame)

      #expect(try host.boxBounds().width == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    // MARK: - Leaving the window

    /// A view that leaves its window mid-motion and returns either landed or resumes from where it
    /// was, never back at the origin, lands on the written width, and animates a later write.
    @Test func aViewLeavingAndReturningToItsWindowMidAnimationLandsAndAnimatesAgain() throws {
      let returnFrame = 3
      let secondWriteFrame = FrameClock.settledFrame + 1
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }
      let midMotion = try host.boxWidthMidAnimation()

      host.leaveTheWindow()
      host.returnToTheWindow()
      try host.showFrame(returnFrame)
      let afterReturn = try host.boxBounds().width
      try host.showFrame(FrameClock.settledFrame)
      let landed = try host.boxBounds().width
      let landedAsksForFrames = host.requestsFrames
      try host.showBoxWidth(Documents.initialMeasuredBoxWidth, atFrame: secondWriteFrame)

      #expect(afterReturn >= Self.writtenWidth && afterReturn <= midMotion)
      #expect(landed == Self.writtenWidth)
      #expect(!landedAsksForFrames)
      #expect(host.requestsFrames, "a write after returning animates")
    }

    // MARK: - Stacked writes

    /// Writes inside one motion, two of them before the same frame, keep every frame finite and
    /// between the sizes written, and the motion lands on the last write (AnimateMeasure
    /// updateTarget, AnimateMeasure.java:610-640).
    @Test func stackedWritesLandOnTheLastWrite() throws {
      let writes: [(frame: Int, widths: [Float])] = [
        (Self.firstWriteFrame, [AppKitSizeAnimationHost.writtenBoxWidth]),
        (3, [Self.widerWrite]),
        (5, [Self.narrowerWrite, Self.lastWrite]),
      ]
      let everyWidth = writes.flatMap(\.widths).map(CGFloat.init) + [Self.initialWidth]
      let lowest = try #require(everyWidth.min())
      let highest = try #require(everyWidth.max())
      let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
      defer { host.close() }

      let widths = try (Self.firstWriteFrame...FrameClock.settledFrame).map { frame in
        for write in writes where write.frame == frame { write.widths.forEach(host.writeBoxWidth) }
        try host.showFrame(frame)
        return try host.boxBounds().width
      }

      #expect(widths.allSatisfy { $0 >= lowest && $0 <= highest }, "\(widths)")
      #expect(widths.last == CGFloat(Self.lastWrite))
      #expect(!host.requestsFrames)
    }

    /// Widths the stacked-writes test writes after `writtenBoxWidth`: any distinct ones.
    private static let widerWrite: Float = 60
    private static let narrowerWrite: Float = 20
    private static let lastWrite: Float = 50

    // MARK: - Offsets

    /// AndroidX applies an offset when painting (OffsetModifierOperation.paint translates,
    /// OffsetModifierOperation.java:109-117), not in layout: an offset write alone moves no layout
    /// bounds and starts no motion.
    @Test func anOffsetWriteAloneStartsNoMotion() throws {
      let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndOffset())
      defer { host.close() }
      let before = try host.boxBounds()

      #expect(host.session.setFloat(Self.writtenOffset, for: Documents.offsetXName))
      try host.showFrame(Self.firstWriteFrame)

      #expect(try host.boxBounds() == before)
      #expect(!host.requestsFrames)
    }

    /// An offset written mid-motion does not bend the size motion: the layout bounds go on from
    /// where they were and land on the written width.
    @Test func anOffsetWrittenMidAnimationLeavesTheSizeMotionAlone() throws {
      let offsetFrame = 3
      let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndOffset())
      defer { host.close() }
      let midMotion = try host.boxWidthMidAnimation()

      #expect(host.session.setFloat(Self.writtenOffset, for: Documents.offsetXName))
      try host.showFrame(offsetFrame)
      let afterOffset = try host.boxBounds().width
      try host.showFrame(FrameClock.settledFrame)

      #expect(afterOffset >= Self.writtenWidth && afterOffset <= midMotion)
      #expect(try host.boxBounds().width == Self.writtenWidth)
      #expect(!host.requestsFrames)
    }

    /// Any offset other than 0.
    private static let writtenOffset: Float = 15

    // MARK: - Helpers

    private static func isFiniteAndNotNegative(_ rect: CGRect) -> Bool {
      [rect.minX, rect.minY, rect.width, rect.height].allSatisfy { $0.isFinite }
        && rect.width >= 0 && rect.height >= 0
    }

    /// Whether two sizes agree within the oracles' rounding.
    private static func sizesMatch(_ first: CGSize, _ second: CGSize) -> Bool {
      abs(first.width - second.width) <= sizeAnimationBoundsTolerance
        && abs(first.height - second.height) <= sizeAnimationBoundsTolerance
    }
  }
#endif
