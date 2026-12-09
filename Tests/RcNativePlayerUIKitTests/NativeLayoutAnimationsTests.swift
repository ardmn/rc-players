import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a host's containers place children through the size animations, beyond the oracles' single
/// box, and the clock that times motions.
@MainActor @Suite struct NativeLayoutAnimationsTests {
  private static let narrowWidth: CGFloat = 50
  private static let wideWidth: CGFloat = 100
  private static let boxHeight: CGFloat = 10

  /// AndroidX measures children in the target size and paints the box at its animated bounds
  /// (Component.layout, RootLayoutComponent.layout), so a filling child moves with the box.
  @Test func aChildThatFillsAnAnimatingBoxAnimatesWithIt() throws {
    let tree = FillingChildTree()

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// The wrapper's parent places a structural wrapper's children; the box still animates its own.
  @Test func aChildThatFillsAnAnimatingBoxUnderAStructuralWrapperAnimatesWithIt() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)

    let widths = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A GONE child is not placed; shown again, it appears at that frame's bounds with its visibility.
  @Test func aChildShownAgainAtAnotherSizeLandsAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    tree.container.layoutNode.visibility = NativeSwiftVisibility.gone
    tree.container.isHidden = true
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.container.layoutNode.visibility = NativeSwiftVisibility.visible
    tree.container.isHidden = false
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A box its container places on a frame while its view is hidden from layout shows its next
  /// layout at once.
  @Test func aBoxPlacedWhileHiddenShowsItsNextLayoutAtOnce() throws {
    let tree = FillingChildTree()
    let laterFrames = try Self.oracleClockSeconds().dropFirst()
    let hiddenSeconds = try #require(laterFrames.first)
    let shownSeconds = try #require(laterFrames.dropFirst().first)
    tree.layOut(at: 0)
    tree.container.isHidden = true
    tree.layOut(at: hiddenSeconds)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.container.isHidden = false
    tree.layOut(at: shownSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A box hidden by one layout pass and shown wider by the next pass of the same frame animates
  /// from where the frame started, its filling child with it: each pass starts from the frame's
  /// start, so a target passed through on the way does not land the change.
  @Test func aBoxHiddenOnlyInAnEarlierPassOfTheFrameAnimates() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)

    tree.layOutTwoPassesInOneFrame(at: 0) { pass in
      let hidden = pass == .first
      tree.container.layoutNode.visibility =
        hidden ? NativeSwiftVisibility.gone : NativeSwiftVisibility.visible
      tree.container.isHidden = hidden
      if !hidden { tree.container.layoutNode.widthValue = Self.wideWidth }
    }

    #expect(tree.container.frame.width == Self.narrowWidth)
    #expect(tree.child.frame.width == Self.narrowWidth)
    #expect(tree.layoutAnimations.needsNextFrame)
  }

  @Test func removingTheOnlyMovingChildStopsFrameDemand() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    #expect(tree.layoutAnimations.needsNextFrame)

    tree.root.layoutChildren = []
    tree.layOut(at: 0)
    tree.layOut(at: 0)

    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A view removed mid-motion stops asking for frames after the next frame lays the tree out
  /// without it, as AndroidX stops at a component no container lays out, and is then freed.
  @Test func removingTheOnlyMovingViewStopsFrameDemandAndFreesIt() throws {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    var container: NativeSizeAnimationLayoutItem? = Self.box(width: Self.narrowWidth)
    weak let removedView = container
    let root = Self.box(width: nil, children: [try #require(container)])
    Self.layOut(root, with: layoutAnimations, at: 0)
    container?.layoutNode.widthValue = Self.wideWidth
    Self.layOut(root, with: layoutAnimations, at: 0)
    let askedForAFrame = layoutAnimations.needsNextFrame

    root.layoutChildren = []
    container = nil
    Self.layOut(root, with: layoutAnimations, at: 0)
    Self.layOut(root, with: layoutAnimations, at: 0)

    #expect(askedForAFrame)
    #expect(!layoutAnimations.needsNextFrame)
    #expect(removedView == nil)
  }

  /// A moving child made gone stops asking for frames in the frame that hides it.
  @Test func hidingTheOnlyMovingChildStopsFrameDemandAtOnce() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    let askedForAFrame = tree.layoutAnimations.needsNextFrame

    tree.container.layoutNode.visibility = NativeSwiftVisibility.gone
    tree.container.isHidden = true
    tree.layOut(at: 0)

    #expect(askedForAFrame)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A session closed mid-motion frees its animations and its views: a moving view does not keep
  /// them alive.
  @Test func aSessionClosedMidMotionFreesItsAnimationsAndViews() throws {
    var layoutAnimations: NativeLayoutAnimations? = NativeLayoutAnimations(systemSeconds: { 0 })
    var root: NativeSizeAnimationLayoutItem? = Self.box(
      width: nil, children: [Self.box(width: Self.narrowWidth)])
    weak let closedAnimations = layoutAnimations
    weak let movingView = root?.layoutChildren.first
    Self.layOut(try #require(root), with: try #require(layoutAnimations), at: 0)
    root?.layoutChildren.first?.layoutNode.widthValue = Self.wideWidth
    Self.layOut(try #require(root), with: try #require(layoutAnimations), at: 0)
    let askedForAFrame = layoutAnimations?.needsNextFrame == true

    layoutAnimations = nil
    root = nil

    #expect(askedForAFrame)
    #expect(closedAnimations == nil)
    #expect(movingView == nil)
  }

  /// A view rebuilt mid-motion hands its motion over and is freed at once.
  @Test func aViewRebuiltMidMotionFreesTheOldView() throws {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    var container: NativeSizeAnimationLayoutItem? = Self.box(width: Self.narrowWidth)
    weak let oldView = container
    let root = Self.box(width: nil, children: [try #require(container)])
    Self.layOut(root, with: layoutAnimations, at: 0)
    container?.layoutNode.widthValue = Self.wideWidth
    Self.layOut(root, with: layoutAnimations, at: 0)
    let rebuilt = NativeSizeAnimationLayoutItem(node: try #require(container).layoutNode)

    rebuilt.adoptLayoutAnimations(from: [try #require(container)])
    root.layoutChildren = [rebuilt]
    container = nil

    #expect(oldView == nil)
    #expect(layoutAnimations.needsNextFrame)
  }

  /// A view taken into another session forgets the closed session's motion: its first layout there
  /// shows where it is laid out.
  @Test func aViewTakenIntoAnotherSessionShowsItsFirstLayoutThereAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    let nextSession = NativeLayoutAnimations(systemSeconds: { laterSeconds })
    // The next session's frame numbers move past the closed one's, as any later frame's do.
    Self.layOut(Self.box(width: nil), with: nextSession, at: laterSeconds)

    Self.layOut(tree.root, with: nextSession, at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!nextSession.needsNextFrame)
  }

  /// A settled view rebuilt in the update that changes its layout animates the change, as an
  /// AndroidX component, which is not rebuilt, does.
  @Test func aSettledViewRebuiltWithANewLayoutAnimatesIt() {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    let container = Self.box(width: Self.narrowWidth)
    let root = Self.box(width: nil, children: [container])
    Self.layOut(root, with: layoutAnimations, at: 0)
    var widerNode = container.layoutNode
    widerNode.widthValue = Self.wideWidth
    let rebuilt = NativeSizeAnimationLayoutItem(node: widerNode)

    rebuilt.adoptLayoutAnimations(from: [container])
    root.layoutChildren = [rebuilt]
    Self.layOut(root, with: layoutAnimations, at: 0)

    #expect(rebuilt.frame.width == Self.narrowWidth)
    #expect(layoutAnimations.needsNextFrame)
  }

  /// Rebuilt views of a repeated id take the departed views' animations over in document order.
  @Test func rebuiltViewsOfARepeatedIDTakeTheAnimationsOverInOrder() {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    let narrowBox = Self.box(width: Self.narrowWidth)
    let wideBox = Self.box(width: Self.wideWidth)
    let root = Self.box(width: nil, children: [narrowBox, wideBox])
    Self.layOut(root, with: layoutAnimations, at: 0)
    let rebuilt = [narrowBox, wideBox].map { NativeSizeAnimationLayoutItem(node: $0.layoutNode) }

    root.layoutChildren = rebuilt
    root.adoptLayoutAnimations(from: [narrowBox, wideBox])

    #expect(rebuilt.map { $0.frame.width } == [Self.narrowWidth, Self.wideWidth])
  }

  /// A view rebuilt mid-motion takes the old view's motion over and keeps to its path, as AndroidX
  /// components are not rebuilt with their views.
  @Test func aViewRebuiltMidMotionKeepsToTheMotionsPath() throws {
    let tree = FillingChildTree()
    let clockSeconds = try Self.oracleClockSeconds()
    let firstStep = try #require(clockSeconds.dropFirst().first)
    let secondStep = try #require(clockSeconds.dropFirst(2).first)
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: 0)
    tree.layOut(at: firstStep)
    let beforeRebuild = tree.container.frame.width
    let rebuilt = NativeSizeAnimationLayoutItem(
      node: tree.container.layoutNode, children: tree.container.layoutChildren)

    rebuilt.adoptLayoutAnimations(from: [tree.container])
    tree.root.layoutChildren = [rebuilt]
    tree.layOut(at: secondStep)

    #expect(beforeRebuild > Self.narrowWidth && beforeRebuild < Self.wideWidth)
    #expect(rebuilt.frame.width > beforeRebuild && rebuilt.frame.width < Self.wideWidth)
    #expect(!tree.container.boundsState.hasLaidOut)
  }

  /// A rebuilt view's motion asks for frames from the hand-over, before its first layout.
  @Test func aViewRebuiltMidMotionAsksForFramesAtOnce() {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    let container = Self.box(width: Self.narrowWidth)
    let root = Self.box(width: nil, children: [container])
    Self.layOut(root, with: layoutAnimations, at: 0)
    container.layoutNode.widthValue = Self.wideWidth
    Self.layOut(root, with: layoutAnimations, at: 0)
    let rebuilt = NativeSizeAnimationLayoutItem(node: container.layoutNode)

    rebuilt.adoptLayoutAnimations(from: [container])

    #expect(layoutAnimations.needsNextFrame)
  }

  /// A stopped host clock (frozen or not a number) does not hold a motion: the system clock times
  /// it, as in AndroidX (RemoteComposeView.java:1351).
  @Test(arguments: [0, TimeInterval.nan])
  func aMotionUnderAStoppedHostClockEndsOnTheSystemClock(stoppedSeconds: TimeInterval) {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: stoppedSeconds)

    tree.systemSeconds = SizeAnimationFrameClock.defaultMotionSeconds / 2
    tree.layOut(at: stoppedSeconds)
    let midMotionWidth = tree.container.frame.width
    tree.systemSeconds = SizeAnimationFrameClock.defaultMotionSeconds
    tree.layOut(at: stoppedSeconds)

    #expect(midMotionWidth > Self.narrowWidth && midMotionWidth < Self.wideWidth)
    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// A moving document clock alone times motions; system time between frames is not added.
  @Test func aMovingDocumentClockAloneTimesMotions() {
    var clock = NativeLayoutMotionClock()
    let documentStepSeconds = SizeAnimationFrameClock.defaultMotionSeconds / 2
    let systemStepSeconds = SizeAnimationFrameClock.defaultMotionSeconds

    let first = clock.motionSeconds(documentSeconds: 0, systemSeconds: 0)
    let second = clock.motionSeconds(
      documentSeconds: documentStepSeconds, systemSeconds: systemStepSeconds)

    #expect(first == 0)
    #expect(second == documentStepSeconds)
  }

  /// A scaled view (a graphics layer's scale) that is not animating arranges its children in its
  /// own bounds: its frame is not its size there.
  @Test func aScaledViewArrangesItsChildrenInItsOwnBounds() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.transformScale = Self.graphicsLayerScale
    item.frame = laidOut
    item.laidOutFrame = laidOut
    item.shownFrame = item.frame

    let arranged = item.arrangedBounds

    #expect(arranged == item.bounds)
  }

  /// Mid-animation a scaled view arranges its children in its laid-out size, in its own bounds'
  /// units: AndroidX lays children out in the target size.
  @Test func aScaledViewMidAnimationArrangesItsChildrenInItsLaidOutSize() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.transformScale = Self.graphicsLayerScale
    item.frame = CGRect(
      origin: .zero, size: CGSize(width: Self.narrowWidth, height: Self.boxHeight))
    item.laidOutFrame = laidOut
    item.shownFrame = item.frame

    let arranged = item.arrangedBounds

    let laidOutInBounds = CGSize(
      width: laidOut.width / Self.graphicsLayerScale,
      height: laidOut.height / Self.graphicsLayerScale)
    #expect(arranged == CGRect(origin: .zero, size: laidOutInBounds))
  }

  /// A settled rotated view arranges its children in its own bounds: its frame is the rotated
  /// box's bounding box, not its size.
  @Test func aRotatedViewArrangesItsChildrenInItsOwnBounds() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.laidOutFrame = laidOut
    item.shownFrame = laidOut
    item.isTurnedAQuarter = true
    item.frame = CGRect(origin: .zero, size: CGSize(width: laidOut.height, height: laidOut.width))

    let arranged = item.arrangedBounds

    #expect(arranged == CGRect(origin: .zero, size: laidOut.size))
  }

  /// A view growing from zero width arranges its children in its laid-out size, not in its empty
  /// frame: AndroidX lays children out in the target size.
  @Test func aViewGrowingFromZeroWidthArrangesItsChildrenInItsLaidOutSize() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.frame = CGRect(origin: .zero, size: CGSize(width: 0, height: Self.boxHeight))
    item.laidOutFrame = laidOut
    item.shownFrame = item.frame

    let arranged = item.arrangedBounds

    #expect(arranged == CGRect(origin: .zero, size: laidOut.size))
  }

  /// A scaled view growing from zero width takes its scale from the axis that has an extent.
  @Test func aScaledViewGrowingFromZeroWidthArrangesItsChildrenInItsLaidOutSize() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.transformScale = Self.graphicsLayerScale
    item.frame = CGRect(origin: .zero, size: CGSize(width: 0, height: Self.boxHeight))
    item.laidOutFrame = laidOut
    item.shownFrame = item.frame

    let arranged = item.arrangedBounds

    let laidOutInBounds = CGSize(
      width: laidOut.width / Self.graphicsLayerScale,
      height: laidOut.height / Self.graphicsLayerScale)
    #expect(arranged == CGRect(origin: .zero, size: laidOutInBounds))
  }

  /// A graphics layer's scale; any value other than 1 tells frame and bounds apart.
  private static let graphicsLayerScale: CGFloat = 0.5
  /// The id of the only box in its document.
  private static let scaledBoxID = 1

  /// A document clock frozen far from zero, where one Double ulp exceeds a display frame, still
  /// lets the system clock time motions.
  @Test func aFrozenDocumentClockFarFromZeroMovesOnTheSystemClock() {
    // At 1e17 s one Double ulp is 16 s, longer than a whole motion.
    let farFromZeroSeconds: TimeInterval = 1e17
    let systemStepSeconds = SizeAnimationFrameClock.defaultMotionSeconds / 2
    var clock = NativeLayoutMotionClock()

    let first = clock.motionSeconds(documentSeconds: farFromZeroSeconds, systemSeconds: 0)
    let second = clock.motionSeconds(
      documentSeconds: farFromZeroSeconds, systemSeconds: systemStepSeconds)

    #expect(second - first == systemStepSeconds)
  }

  /// A repeated document time (an input between display-link frames) moves on the system clock,
  /// and the next document step does not count that time again.
  @Test func aRepeatedDocumentTimeIsNotCountedTwice() {
    var clock = NativeLayoutMotionClock()
    let frameSeconds = SizeAnimationFrameClock.defaultMotionSeconds / 2
    let inputSeconds = frameSeconds / 2

    _ = clock.motionSeconds(documentSeconds: 0, systemSeconds: 0)
    _ = clock.motionSeconds(documentSeconds: 0, systemSeconds: inputSeconds)
    let nextFrame = clock.motionSeconds(documentSeconds: frameSeconds, systemSeconds: frameSeconds)

    #expect(nextFrame == frameSeconds)
  }

  /// A document clock that turns finite after not a number carries on from the motion time it
  /// handed out instead of jumping to the document's time.
  @Test func aClockThatTurnsFiniteAfterNotANumberCarriesOn() {
    // Any system step inside a motion, and a document time many motions past every one handed out.
    let systemStepsPerMotion: TimeInterval = 3
    let motionsBeforeTheFiniteDocumentTime: TimeInterval = 10
    // Rounding of sums of seconds in Doubles.
    let clockRounding: TimeInterval = 1e-9
    let systemStepSeconds = SizeAnimationFrameClock.defaultMotionSeconds / systemStepsPerMotion
    let firstFiniteSystemSeconds = 2 * systemStepSeconds
    let nextSystemSeconds = firstFiniteSystemSeconds + systemStepSeconds
    let firstFiniteDocumentSeconds =
      motionsBeforeTheFiniteDocumentTime * SizeAnimationFrameClock.defaultMotionSeconds
    var clock = NativeLayoutMotionClock()

    _ = clock.motionSeconds(documentSeconds: .nan, systemSeconds: 0)
    let notANumber = clock.motionSeconds(documentSeconds: .nan, systemSeconds: systemStepSeconds)
    let firstFinite = clock.motionSeconds(
      documentSeconds: firstFiniteDocumentSeconds, systemSeconds: firstFiniteSystemSeconds)
    let next = clock.motionSeconds(
      documentSeconds: firstFiniteDocumentSeconds + systemStepSeconds,
      systemSeconds: nextSystemSeconds)

    #expect(notANumber == systemStepSeconds)
    #expect(abs(firstFinite - firstFiniteSystemSeconds) < clockRounding)
    #expect(abs(next - nextSystemSeconds) < clockRounding)
  }

  /// The width oracle's clock: frames 100 ms apart over the default spec and past it.
  private static func oracleClockSeconds() throws -> [TimeInterval] {
    try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle).documentClockSeconds
  }

  /// Lays `tree` out on the width oracle's clock, its box narrow on the first frame and wide after;
  /// returns the box's and its child's width per frame.
  private static func containerAndChildWidthsWhileWidening(
    _ tree: FillingChildTree
  ) throws -> [(container: CGFloat, child: CGFloat)] {
    let clockSeconds = try oracleClockSeconds()
    return clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? narrowWidth : wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }
  }

  /// The component ids of the root and the box `box(width:children:)` builds.
  private static let rootBoxID = 1
  private static let leafBoxID = 2

  /// A box `width` wide, or as wide as its parent when nil; the root when it has children.
  private static func box(
    width: CGFloat?, children: [NativeSizeAnimationLayoutItem] = []
  ) -> NativeSizeAnimationLayoutItem {
    var node = NativeLayoutNode(
      kind: .box, componentID: children.isEmpty ? leafBoxID : rootBoxID)
    if let width {
      node.widthType = NativeSwiftDimensionType.exact
      node.widthValue = width
      node.heightType = NativeSwiftDimensionType.exact
      node.heightValue = boxHeight
    }
    return NativeSizeAnimationLayoutItem(node: node, children: children)
  }

  /// Starts a frame of `layoutAnimations` at `timeSeconds` and lays `root` out through it.
  private static func layOut(
    _ root: NativeSizeAnimationLayoutItem, with layoutAnimations: NativeLayoutAnimations,
    at timeSeconds: TimeInterval
  ) {
    layoutAnimations.beginFrame(at: timeSeconds)
    root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
    root.layoutAnimations = layoutAnimations
    for item in [root] + root.layoutChildren { item.layoutCache.removeAll() }
    root.layOutTree(engine: NativeLayoutEngine())
  }

  /// A root box holding a fixed-size box whose child fills it, directly or through a wrapper.
  @MainActor private final class FillingChildTree {
    /// The system clock's seconds, which tests move by hand.
    var systemSeconds: TimeInterval = 0
    lazy var layoutAnimations = NativeLayoutAnimations(systemSeconds: { [unowned self] in
      self.systemSeconds
    })
    let child: NativeSizeAnimationLayoutItem
    let container: NativeSizeAnimationLayoutItem
    let root: NativeSizeAnimationLayoutItem
    private let wrapper: NativeSizeAnimationLayoutItem?

    private static let rootID = 1
    private static let containerID = 2
    private static let childID = 3
    private static let wrapperID = 4

    init(underStructuralWrapper: Bool = false) {
      var childNode = NativeLayoutNode(kind: .box, componentID: Self.childID)
      childNode.widthType = NativeSwiftDimensionType.fill
      childNode.widthValue = 1
      childNode.heightType = NativeSwiftDimensionType.fill
      childNode.heightValue = 1
      var containerNode = NativeLayoutNode(kind: .box, componentID: Self.containerID)
      containerNode.widthType = NativeSwiftDimensionType.exact
      containerNode.widthValue = NativeLayoutAnimationsTests.narrowWidth
      containerNode.heightType = NativeSwiftDimensionType.exact
      containerNode.heightValue = NativeLayoutAnimationsTests.boxHeight
      child = NativeSizeAnimationLayoutItem(node: childNode)
      container = NativeSizeAnimationLayoutItem(node: containerNode, children: [child])
      wrapper =
        underStructuralWrapper
        ? NativeSizeAnimationLayoutItem(
          node: NativeLayoutNode(kind: .content, componentID: Self.wrapperID),
          children: [container])
        : nil
      root = NativeSizeAnimationLayoutItem(
        node: NativeLayoutNode(kind: .box, componentID: Self.rootID),
        children: [wrapper ?? container])
    }

    /// Starts a frame at `timeSeconds` and lays the tree out in the oracle documents' size.
    func layOut(at timeSeconds: TimeInterval) {
      layoutAnimations.beginFrame(at: timeSeconds)
      root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      root.layoutAnimations = layoutAnimations
      for item in [root, wrapper, container, child].compactMap({ $0 }) {
        item.layoutCache.removeAll()
      }
      root.layOutTree(engine: NativeLayoutEngine())
    }

    /// The layout pass of a frame that `layOutTwoPassesInOneFrame` runs.
    enum Pass { case first, second }

    /// Begins one frame at `timeSeconds` and lays the tree out twice in it, after `change` sets
    /// up each pass, as a host re-laying out with refined measurements does.
    func layOutTwoPassesInOneFrame(at timeSeconds: TimeInterval, change: (Pass) -> Void) {
      layoutAnimations.beginFrame(at: timeSeconds)
      root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      for pass in [Pass.first, .second] {
        change(pass)
        for item in [root, wrapper, container, child].compactMap({ $0 }) {
          item.layoutCache.removeAll()
        }
        root.layOutTree(engine: NativeLayoutEngine())
      }
    }
  }
}
