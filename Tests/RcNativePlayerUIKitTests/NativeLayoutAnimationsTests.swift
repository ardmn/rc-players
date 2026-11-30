import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a host's containers place their children through the size animations, beyond the AndroidX
/// oracles' single box: what a container arranges its children in, and what is never animated.
@MainActor @Suite struct NativeLayoutAnimationsTests {
  private static let narrowWidth: CGFloat = 50
  private static let wideWidth: CGFloat = 100
  private static let boxHeight: CGFloat = 10

  /// AndroidX measures a component's children in its target size and only moves and paints it at
  /// its animated bounds (Component.layout, RootLayoutComponent.layout), so a child that fills an
  /// animating box animates with it, frame for frame, instead of trailing it.
  @Test func aChildThatFillsAnAnimatingBoxAnimatesWithIt() throws {
    let tree = FillingChildTree()
    let clockSeconds = try Self.oracleClockSeconds()

    let widths = clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? Self.narrowWidth : Self.wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A structural wrapper's children are placed by the wrapper's parent, so a box under one still
  /// arranges its own children through the animations.
  @Test func aChildThatFillsAnAnimatingBoxUnderAStructuralWrapperAnimatesWithIt() throws {
    let tree = FillingChildTree(underStructuralWrapper: true)
    let clockSeconds = try Self.oracleClockSeconds()

    let widths = clockSeconds.indices.map { frame in
      tree.container.layoutNode.widthValue = frame == 0 ? Self.narrowWidth : Self.wideWidth
      tree.layOut(at: clockSeconds[frame])
      return (container: tree.container.frame.width, child: tree.child.frame.width)
    }

    #expect(widths.allSatisfy { $0.container == $0.child }, "\(widths)")
    #expect(widths.contains { $0.container > Self.narrowWidth && $0.container < Self.wideWidth })
  }

  /// A GONE child is not placed; shown again, it appears where it is laid out on that frame, as
  /// its visibility does.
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

  /// A host clock that stops (frozen, or not a number) does not hold a motion: it runs on the
  /// system clock meanwhile, as AndroidX times motions (RemoteComposeView.java:1351,
  /// RemoteComposePlayer.kt:232).
  @Test(arguments: [0, TimeInterval.nan])
  func aMotionUnderAStoppedHostClockEndsOnTheSystemClock(stoppedSeconds: TimeInterval) {
    let tree = FillingChildTree()
    tree.layOut(at: 0)
    tree.container.layoutNode.widthValue = Self.wideWidth
    tree.layOut(at: stoppedSeconds)

    tree.systemSeconds = Self.defaultMotionSeconds / 2
    tree.layOut(at: stoppedSeconds)
    let midMotionWidth = tree.container.frame.width
    tree.systemSeconds = Self.defaultMotionSeconds
    tree.layOut(at: stoppedSeconds)

    #expect(midMotionWidth > Self.narrowWidth && midMotionWidth < Self.wideWidth)
    #expect(tree.container.frame.width == Self.wideWidth)
    #expect(!tree.layoutAnimations.needsNextFrame)
  }

  /// While the document's clock moves, it alone times motions: the system time between frames is
  /// not counted twice.
  @Test func aMovingDocumentClockAloneTimesMotions() {
    var clock = NativeLayoutMotionClock()
    let documentStepSeconds = Self.defaultMotionSeconds / 2
    let systemStepSeconds = Self.defaultMotionSeconds

    let first = clock.motionSeconds(documentSeconds: 0, systemSeconds: 0)
    let second = clock.motionSeconds(
      documentSeconds: documentStepSeconds, systemSeconds: systemStepSeconds)

    #expect(first == 0)
    #expect(second == documentStepSeconds)
  }

  /// A view under a transform (a graphics layer's scale) arranges its children in its own
  /// bounds, as before size animations: its frame is not its size there.
  @Test func aScaledViewArrangesItsChildrenInItsOwnBounds() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.transformScale = Self.graphicsLayerScale
    item.frame = laidOut
    item.laidOutFrame = laidOut

    let arranged = item.arrangedBounds

    #expect(arranged == item.bounds)
  }

  /// Mid-animation a scaled view still arranges its children in its laid-out size, in its own
  /// bounds' units, not the size it animates through, as the reference lays out in the target.
  @Test func aScaledViewMidAnimationArrangesItsChildrenInItsLaidOutSize() {
    let laidOut = CGRect(origin: .zero, size: CGSize(width: Self.wideWidth, height: Self.boxHeight))
    let item = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.scaledBoxID))
    item.transformScale = Self.graphicsLayerScale
    item.frame = CGRect(
      origin: .zero, size: CGSize(width: Self.wideWidth / 2, height: Self.boxHeight))
    item.laidOutFrame = laidOut

    let arranged = item.arrangedBounds

    let laidOutInBounds = CGSize(
      width: laidOut.width / Self.graphicsLayerScale,
      height: laidOut.height / Self.graphicsLayerScale)
    #expect(arranged == CGRect(origin: .zero, size: laidOutInBounds))
  }

  /// A scale a graphics layer applies in the tests.
  private static let graphicsLayerScale: CGFloat = 0.5
  /// The id of a box with nothing else in its document.
  private static let scaledBoxID = 1

  /// A frame that repeats the document time (an input between two display-link frames) moves
  /// motions on the system clock, and the next document step does not count that time again.
  @Test func aRepeatedDocumentTimeIsNotCountedTwice() {
    var clock = NativeLayoutMotionClock()
    let frameSeconds = Self.defaultMotionSeconds / 2
    let inputSeconds = frameSeconds / 2

    _ = clock.motionSeconds(documentSeconds: 0, systemSeconds: 0)
    _ = clock.motionSeconds(documentSeconds: 0, systemSeconds: inputSeconds)
    let nextFrame = clock.motionSeconds(documentSeconds: frameSeconds, systemSeconds: frameSeconds)

    #expect(nextFrame == frameSeconds)
  }

  /// A document clock that starts as not a number and then turns finite carries on from the
  /// motion time it handed out, rather than jumping to the document's time.
  @Test func aClockThatTurnsFiniteAfterNotANumberCarriesOn() {
    var clock = NativeLayoutMotionClock()
    let systemStepSeconds = Self.defaultMotionSeconds / 3
    let laterDocumentSeconds = 10 * Self.defaultMotionSeconds

    _ = clock.motionSeconds(documentSeconds: .nan, systemSeconds: 0)
    let notANumber = clock.motionSeconds(documentSeconds: .nan, systemSeconds: systemStepSeconds)
    let firstFinite = clock.motionSeconds(
      documentSeconds: laterDocumentSeconds, systemSeconds: 2 * systemStepSeconds)
    let next = clock.motionSeconds(
      documentSeconds: laterDocumentSeconds + systemStepSeconds,
      systemSeconds: 3 * systemStepSeconds)

    #expect(notANumber == systemStepSeconds)
    #expect(abs(firstFinite - 2 * systemStepSeconds) < Self.clockRounding)
    #expect(abs(next - 3 * systemStepSeconds) < Self.clockRounding)
  }

  /// Rounding of sums of seconds in Doubles.
  private static let clockRounding: TimeInterval = 1e-9

  /// The default spec's motion duration (`AnimationSpec.java`), in seconds.
  private static let defaultMotionSeconds =
    TimeInterval(NativeSwiftAnimationSpec.default.motionDuration) / millisecondsPerSecond
  private static let millisecondsPerSecond: TimeInterval = 1_000

  /// The width oracle's clock: frames 100 ms apart over the default spec and past it.
  private static func oracleClockSeconds() throws -> [TimeInterval] {
    try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle).documentClockSeconds
  }

  /// A root (a box here) holding a fixed-height box whose child fills it, directly or through a
  /// structural content wrapper.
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
  }
}
