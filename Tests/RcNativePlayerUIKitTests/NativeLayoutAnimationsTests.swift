import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a host's containers place children through the size animations, beyond the oracles' single
/// box, and the clock that times motions.
@MainActor @Suite struct NativeLayoutAnimationsTests {
  nonisolated private static let narrowWidth: CGFloat = 50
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
    tree.setContainerGone(true)
    tree.layOut(at: 0)

    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.setContainerGone(false)
    tree.layOut(at: laterSeconds)

    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.hostAsksForFrames)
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
    #expect(!tree.hostAsksForFrames)
  }

  /// A box hidden by one layout pass and shown wider by the next pass of the same frame animates
  /// from where the frame started, its filling child with it: each pass starts from the frame's
  /// start, so a target passed through on the way does not land the change.
  @Test func aBoxHiddenOnlyInAnEarlierPassOfTheFrameAnimates() {
    let tree = FillingChildTree()
    tree.layOut(at: 0)

    tree.layOutTwoPassesInOneFrame(at: 0) { pass in
      let hidden = pass == .first
      tree.setContainerGone(hidden)
      if !hidden { tree.container.layoutNode.widthValue = Self.wideWidth }
    }

    #expect(tree.container.frame.width == Self.narrowWidth)
    #expect(tree.child.frame.width == Self.narrowWidth)
    #expect(tree.hostAsksForFrames)
  }

  /// AndroidX stops at a component no container lays out. A frame cannot tell a removed view from
  /// one its layout has not reached yet, so the frame after the removal may still ask for one more;
  /// that one begins asking for none. The clock stands still, so only the removal stops the frames.
  @Test func removingTheOnlyMovingChildStopsFrameDemandByTheSecondFrame() {
    let tree = FillingChildTree()
    tree.startMotion(to: Self.wideWidth)
    let askedForAFrame = tree.hostAsksForFrames

    tree.root.layoutChildren = []
    tree.layOut(at: 0)
    tree.beginFrame(at: 0)

    #expect(askedForAFrame)
    #expect(!tree.hostAsksForFrames)
  }

  /// A view removed mid-motion is freed once frame demand stops, by the second frame after the
  /// removal, as AndroidX drops a component no container lays out.
  @Test func removingTheOnlyMovingViewFreesItByTheSecondFrame() throws {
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
    layoutAnimations.beginFrame(at: 0)

    #expect(askedForAFrame)
    #expect(!layoutAnimations.needsNextFrame)
    #expect(removedView == nil)
  }

  /// A moving child made gone stops asking for frames in the frame that hides it.
  @Test func hidingTheOnlyMovingChildStopsFrameDemandAtOnce() {
    let tree = FillingChildTree()
    tree.startMotion(to: Self.wideWidth)
    let askedForAFrame = tree.hostAsksForFrames

    tree.setContainerGone(true)
    tree.layOut(at: 0)

    #expect(askedForAFrame)
    #expect(!tree.hostAsksForFrames)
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
  /// shows where it is laid out, as a new document's first layout does on AndroidX.
  @Test func aViewTakenIntoAnotherSessionShowsItsFirstLayoutThereAtOnce() throws {
    let tree = FillingChildTree()
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.startMotion(to: Self.wideWidth)
    let nextSession = NativeLayoutAnimations(systemSeconds: { laterSeconds })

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
  /// components are not rebuilt with their views: it shows `width-step100`'s width for that time.
  @Test func aViewRebuiltMidMotionKeepsToTheMotionsPath() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = FillingChildTree(containerWidth: move.origin)
    tree.startMotion(to: move.target)
    tree.layOut(at: move.seconds(ofStep: 1))
    let rebuilt = tree.rebuiltContainer()

    rebuilt.adoptLayoutAnimations(from: [tree.container])
    tree.root.layoutChildren = [rebuilt]
    tree.layOut(at: move.seconds(ofStep: 2))

    #expect(abs(rebuilt.frame.width - move.widths[2]) <= sizeAnimationBoundsTolerance)
  }

  /// The motion moves to the rebuilt view rather than being copied: the old view, laid out again
  /// as a host keeping it for a cross-fade does, shows its own layout at once.
  @Test func aViewThatHandedItsMotionOverShowsItsLayoutAtOnceWhenLaidOutAgain() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = FillingChildTree(containerWidth: move.origin)
    tree.startMotion(to: move.target)
    tree.layOut(at: move.seconds(ofStep: 1))
    let oldView = tree.container
    let rebuilt = tree.rebuiltContainer()

    rebuilt.adoptLayoutAnimations(from: [oldView])
    tree.root.layoutChildren = [rebuilt, oldView]
    tree.layOut(at: move.seconds(ofStep: 2))

    #expect(oldView.frame.width == move.target)
  }

  /// A view that takes a motion over shows the old view's shown frame at once, before its first
  /// layout: a new view starts at a zero frame.
  @Test func aViewRebuiltMidMotionShowsTheOldViewsFrameBeforeItsFirstLayout() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = FillingChildTree(containerWidth: move.origin)
    tree.startMotion(to: move.target)
    tree.layOut(at: move.seconds(ofStep: 1))
    let rebuilt = tree.rebuiltContainer()

    rebuilt.adoptLayoutAnimations(from: [tree.container])

    #expect(rebuilt.frame == tree.container.frame)
  }

  /// An ancestor shown again after GONE shows its whole subtree at once: a nested child whose size
  /// changed meanwhile lands (Component.java:1387-1405@2aaa8d5aa2cf).
  @Test func aChildOfAnAncestorShownAgainAfterGoneLandsAtOnce() throws {
    let tree = FillingChildTree(containerWidth: Self.wideWidth, nestedChildWidth: Self.narrowWidth)
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    tree.layOut(at: 0)
    tree.setContainerGone(true)
    tree.layOut(at: 0)

    tree.child.layoutNode.widthValue = Self.wideWidth
    tree.setContainerGone(false)
    tree.layOut(at: laterSeconds)

    #expect(tree.child.frame.width == Self.wideWidth)
    #expect(!tree.hostAsksForFrames)
  }

  /// A filling child of a scaled or zero-width animating box shows the box's own bounds on every
  /// frame: AndroidX lays children out in the target size (Component.java:776-829).
  @Test(arguments: [1, graphicsLayerScale], [narrowWidth, 0])
  func aChildFillingAnAnimatingBoxShowsItsBoundsOnEveryFrame(
    scale: CGFloat, fromWidth: CGFloat
  ) throws {
    let tree = FillingChildTree(containerWidth: fromWidth, containerScale: scale)

    let frames = try Self.containerBoundsAndChildSizesWhileWidening(tree)

    let laidOutInBounds = CGSize(width: Self.wideWidth / scale, height: Self.boxHeight / scale)
    #expect(
      frames.allSatisfy { Self.sizesMatch($0.containerBounds, $0.child) },
      "\(frames)")
    #expect(
      frames.contains {
        $0.child.width > fromWidth / scale && $0.child.width < laidOutInBounds.width
      })
    #expect(frames.last?.child == laidOutInBounds)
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

  /// The host hears frame demand only when it changes, and a running motion keeps it: one rise as
  /// the motion starts, one fall on the frame it lands (`onFrameDemandChange`).
  @Test func aMotionRaisesFrameDemandOnceAndDropsItOnceWhenItLands() throws {
    let tree = FillingChildTree()

    _ = try Self.containerAndChildWidthsWhileWidening(tree)

    #expect(tree.frameDemandChanges == [true, false])
  }

  /// Pins current behaviour, not the spec: a root width change lands every component at once even
  /// when the root height follows the document. AndroidX animates a root resize
  /// (RemoteComposeView.java:1288@449a15fdeb68 boosts frames for it); a known limitation to change
  /// when root resize animation lands.
  @Test func aRootWidthChangeLandsAtOnceWhenTheRootHeightFollowsTheDocument() throws {
    let tree = FillingChildTree(containerFillsTheRoot: true)
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    let widerRoot = CGSize(
      width: sizeAnimationResizedViewport.width, height: sizeAnimationDocumentSize.height)
    tree.showFrame(at: 0)
    tree.showFrame(at: laterSeconds)

    tree.resizeRootInThisFrame(to: widerRoot)

    #expect(tree.container.frame.size == widerRoot)
    #expect(!tree.hostAsksForFrames)
  }

  /// A box a root height change retargets lays its children out in the new target before it moves:
  /// its filling child shows its bounds on every frame (Component.java:776-829@eea249910d72).
  @Test func aChildFillsABoxThatARootHeightChangeRetargetsOnEveryFrame() throws {
    let tree = FillingChildTree(containerFillsTheRoot: true)
    let clockSeconds = try Self.oracleClockSeconds()
    let tallerRoot = CGSize(
      width: sizeAnimationDocumentSize.width, height: sizeAnimationResizedViewport.height)
    tree.showFrame(at: 0)
    // Every pass of the first frame shows at once, so the resize comes on the next one.
    tree.showFrame(at: 0)

    tree.resizeRootInThisFrame(to: tallerRoot)
    let frames = clockSeconds.dropFirst().map { seconds in
      tree.showFrame(at: seconds)
      return (containerBounds: tree.container.bounds.size, child: tree.child.frame.size)
    }

    #expect(frames.allSatisfy { Self.sizesMatch($0.containerBounds, $0.child) }, "\(frames)")
    #expect(
      frames.contains {
        $0.child.height > sizeAnimationDocumentSize.height && $0.child.height < tallerRoot.height
      })
    #expect(frames.last?.child == tallerRoot)
  }

  /// A view left in the tree keeps its state when its repeated-id twin departs: only a new view
  /// takes a motion over (Component.java:776-821@eea249910d72 keeps it on the component).
  @Test func aViewLeftInTheTreeKeepsItsStateWhenItsRepeatedIDTwinDeparts() throws {
    let layoutAnimations = NativeLayoutAnimations(systemSeconds: { 0 })
    let laterSeconds = try #require(Self.oracleClockSeconds().dropFirst().first)
    let viewLeftInTheTree = Self.box(width: Self.narrowWidth)
    let departing = Self.box(width: Self.narrowWidth)
    let root = Self.box(width: nil, children: [viewLeftInTheTree, departing])
    Self.layOut(root, with: layoutAnimations, at: 0)
    departing.layoutNode.widthValue = Self.wideWidth
    Self.layOut(root, with: layoutAnimations, at: 0)

    root.layoutChildren = [viewLeftInTheTree]
    root.adoptLayoutAnimations(from: [departing])
    Self.layOut(root, with: layoutAnimations, at: laterSeconds)

    #expect(viewLeftInTheTree.frame.width == Self.narrowWidth)
  }

  /// A departed view no layout reached has no motion to hand over: the rebuilt view of a repeated
  /// id takes the moving one's and keeps to `width-step100`'s path.
  @Test func aRebuiltViewTakesTheMotionOverFromItsMovingTwinNotANeverLaidOutOne() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = FillingChildTree(containerWidth: move.origin)
    tree.startMotion(to: move.target)
    tree.layOut(at: move.seconds(ofStep: 1))
    let neverLaidOut = NativeSizeAnimationLayoutItem(node: tree.container.layoutNode)
    let rebuilt = tree.rebuiltContainer()

    rebuilt.adoptLayoutAnimations(from: [neverLaidOut, tree.container])
    tree.root.layoutChildren = [rebuilt]
    tree.layOut(at: move.seconds(ofStep: 2))

    #expect(abs(rebuilt.frame.width - move.widths[2]) <= sizeAnimationBoundsTolerance)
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
    #expect(!tree.hostAsksForFrames)
  }

  /// A graphics layer's scale; any value other than 1 tells frame and bounds apart.
  nonisolated private static let graphicsLayerScale: CGFloat = 0.5
  /// Motion frames pass through `Float` bounds, whose spacing at the boxes' 100 pt is 7.6e-6 pt:
  /// this allows about ten such roundings.
  private static let floatRoundingTolerance: CGFloat = 1e-4

  /// Whether `size` and `other` are equal up to `floatRoundingTolerance`.
  private static func sizesMatch(_ size: CGSize, _ other: CGSize) -> Bool {
    abs(size.width - other.width) <= floatRoundingTolerance
      && abs(size.height - other.height) <= floatRoundingTolerance
  }

  /// Lays `tree` out on the width oracle's clock, its box at its first width on the first frame
  /// and wide after; returns the box's bounds and its child's size per frame.
  private static func containerBoundsAndChildSizesWhileWidening(
    _ tree: FillingChildTree
  ) throws -> [(containerBounds: CGSize, child: CGSize)] {
    let clockSeconds = try oracleClockSeconds()
    return clockSeconds.indices.map { frame in
      if frame > 0 { tree.container.layoutNode.widthValue = wideWidth }
      tree.layOut(at: clockSeconds[frame])
      return (containerBounds: tree.container.bounds.size, child: tree.child.frame.size)
    }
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
    lazy var layoutAnimations = NativeLayoutAnimations(
      reducesMotion: { false }, systemSeconds: { [unowned self] in self.systemSeconds })
    /// Every frame demand `layoutAnimations` reported to this host, in order.
    private(set) var frameDemandChanges: [Bool] = []
    /// Whether the host was last told to ask for frames.
    var hostAsksForFrames: Bool { frameDemandChanges.last ?? false }
    /// The root's size in the passes of `showFrame(at:)` and `resizeRootInThisFrame(to:)`.
    private var rootSize = sizeAnimationDocumentSize
    let child: NativeSizeAnimationLayoutItem
    let container: NativeSizeAnimationLayoutItem
    let root: NativeSizeAnimationLayoutItem
    private let wrapper: NativeSizeAnimationLayoutItem?

    private static let rootID = 1
    private static let containerID = 2
    private static let childID = 3
    private static let wrapperID = 4

    /// A container `containerWidth` wide, drawn at `containerScale`; its child fills it, or is
    /// `nestedChildWidth` wide when given.
    init(
      underStructuralWrapper: Bool = false,
      containerWidth: CGFloat = NativeLayoutAnimationsTests.narrowWidth,
      containerScale: CGFloat = 1, nestedChildWidth: CGFloat? = nil,
      containerFillsTheRoot: Bool = false
    ) {
      var childNode = NativeLayoutNode(kind: .box, componentID: Self.childID)
      childNode.widthType = NativeSwiftDimensionType.fill
      childNode.widthValue = 1
      childNode.heightType = NativeSwiftDimensionType.fill
      childNode.heightValue = 1
      if let nestedChildWidth {
        childNode.widthType = NativeSwiftDimensionType.exact
        childNode.widthValue = nestedChildWidth
      }
      var containerNode = NativeLayoutNode(kind: .box, componentID: Self.containerID)
      containerNode.widthType = NativeSwiftDimensionType.exact
      containerNode.widthValue = containerWidth
      containerNode.heightType = NativeSwiftDimensionType.exact
      containerNode.heightValue = NativeLayoutAnimationsTests.boxHeight
      if containerFillsTheRoot {
        containerNode.widthType = NativeSwiftDimensionType.fill
        containerNode.widthValue = 1
        containerNode.heightType = NativeSwiftDimensionType.fill
        containerNode.heightValue = 1
      }
      child = NativeSizeAnimationLayoutItem(node: childNode)
      container = NativeSizeAnimationLayoutItem(node: containerNode, children: [child])
      container.transformScale = containerScale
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

    /// Starts a frame at `timeSeconds` as a host does, recording its frame demand.
    func beginFrame(at timeSeconds: TimeInterval) {
      layoutAnimations.start(at: timeSeconds, framesFollow: true) { [unowned self] demand in
        self.frameDemandChanges.append(demand)
      }
    }

    /// Makes the container GONE or visible again, as a host's view update applies a node's
    /// visibility to its view (`NativeSizeAnimationLayoutItem.update`).
    func setContainerGone(_ isGone: Bool) {
      container.layoutNode.visibility =
        isGone ? NativeSwiftVisibility.gone : NativeSwiftVisibility.visible
      container.isHidden = isGone
    }

    /// Starts a frame at `timeSeconds` and lays the tree out in the oracle documents' size.
    func layOut(at timeSeconds: TimeInterval) {
      beginFrame(at: timeSeconds)
      root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
      root.layoutAnimations = layoutAnimations
      for item in [root, wrapper, container, child].compactMap({ $0 }) {
        item.layoutCache.removeAll()
      }
      root.layOutTree(engine: NativeLayoutEngine())
    }

    /// Starts a frame at `timeSeconds` as a host whose root height follows the document does: its
    /// update marks every view, and its pass lays out the views UIKit would.
    func showFrame(at timeSeconds: TimeInterval) {
      beginFrame(at: timeSeconds)
      for item in [root, wrapper, container, child].compactMap({ $0 }) {
        item.layoutCache.removeAll()
      }
      root.setSubtreeNeedsLayout()
      layOutRootFollowingTheDocumentHeight()
    }

    /// Resizes the root to `size` in a pass of the current frame with no update, as a host sizing
    /// itself to its measured height after a frame does.
    func resizeRootInThisFrame(to size: CGSize) {
      rootSize = size
      layOutRootFollowingTheDocumentHeight()
    }

    private func layOutRootFollowingTheDocumentHeight() {
      root.frame = CGRect(origin: .zero, size: rootSize)
      root.layoutAnimations = layoutAnimations
      layoutAnimations.hostLaidOutRoot(
        size: rootSize, densityScale: 1, heightFollowsDocument: true)
      root.layOutViewsUIKitWould(engine: NativeLayoutEngine())
    }

    /// Lays the tree out at time 0, then widens the container to `width` at the same time: the
    /// motion starts there, showing the first width.
    func startMotion(to width: CGFloat) {
      layOut(at: 0)
      container.layoutNode.widthValue = width
      layOut(at: 0)
    }

    /// A new view of the container's component holding its children, as a host rebuilds it.
    func rebuiltContainer() -> NativeSizeAnimationLayoutItem {
      NativeSizeAnimationLayoutItem(node: container.layoutNode, children: container.layoutChildren)
    }

    /// The layout pass of a frame that `layOutTwoPassesInOneFrame` runs.
    enum Pass { case first, second }

    /// Begins one frame at `timeSeconds` and lays the tree out twice in it, after `change` sets
    /// up each pass, as a host re-laying out with refined measurements does.
    func layOutTwoPassesInOneFrame(at timeSeconds: TimeInterval, change: (Pass) -> Void) {
      beginFrame(at: timeSeconds)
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
