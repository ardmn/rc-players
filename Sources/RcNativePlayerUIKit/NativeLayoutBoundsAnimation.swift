import CoreGraphics
import Foundation
import QuartzCore

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

#if canImport(RcNativePlayerCore)
  @_spi(LayoutAnimation) import RcNativePlayerCore
#endif

/// The size and position animations of one document session, as its host's containers place their
/// children; main-actor isolated, as those views are. Captures attach none and show each layout.
@MainActor
final class NativeLayoutAnimations {
  private var animator = NativeSwiftBoundsAnimator()
  private var motionClock = NativeLayoutMotionClock()
  /// The host size and density the root was last laid out in.
  private var hostLayout: (rootSize: CGSize, densityScale: CGFloat)?

  /// Reads Reduce Motion: the system setting unless a test supplies another.
  private let reducesMotion: @MainActor () -> Bool
  /// Monotonic seconds that always move, unlike a host or test clock: the system's unless a test
  /// supplies another.
  private let systemSeconds: @MainActor () -> TimeInterval

  init(
    reducesMotion: @escaping @MainActor () -> Bool = NativeLayoutAnimations.systemReducesMotion,
    systemSeconds: @escaping @MainActor () -> TimeInterval = CACurrentMediaTime
  ) {
    self.reducesMotion = reducesMotion
    self.systemSeconds = systemSeconds
  }

  /// Told whether a later frame is needed, each time that changes; set by `start`.
  private(set) var onFrameDemandChange: @MainActor (Bool) -> Void = { _ in }

  /// Whether a layout change may start or retarget an animation; a running one plays to its end.
  /// Off under Reduce Motion.
  var animationsEnabled: Bool {
    get { animator.animationsEnabled }
    set { animator.animationsEnabled = newValue }
  }

  /// Whether a later frame would show something else with nothing new written.
  var needsNextFrame: Bool { animator.needsNextFrame }

  /// Starts a frame at `timeSeconds` for a host that installs a frame and then lays it out,
  /// telling `onFrameDemandChange` when it needs frames; animations are off under Reduce Motion.
  func start(
    at timeSeconds: TimeInterval, framesFollow: Bool,
    onFrameDemandChange: @escaping @MainActor (Bool) -> Void
  ) {
    self.onFrameDemandChange = onFrameDemandChange
    followReduceMotion()
    beginFrame(at: timeSeconds, framesFollow: framesFollow)
  }

  /// Turns animations off while Reduce Motion is on.
  func followReduceMotion() {
    animationsEnabled = !reducesMotion()
  }

  /// Whether the system's Reduce Motion is on.
  static func systemReducesMotion() -> Bool {
    #if canImport(UIKit)
      UIAccessibility.isReduceMotionEnabled
    #elseif canImport(AppKit)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #endif
  }

  /// Starts the next resolved frame, at document time `timeSeconds`; a refinement of the same
  /// frame does not start another. Unless `framesFollow`, the frame shows its layout at once: no
  /// later frame would finish an animation.
  func beginFrame(at timeSeconds: TimeInterval, framesFollow: Bool = true) {
    let motionSeconds = motionClock.motionSeconds(
      documentSeconds: timeSeconds, systemSeconds: systemSeconds())
    updatingDemand { $0.beginFrame(at: motionSeconds) }
    if !framesFollow { hostChangedLayout() }
  }

  /// Records the size and density the host lays the root out in; a change lands every component
  /// at once instead of animating it, as does `hostChangedLayout()`. When the root's height
  /// follows the document (a wrapping player), only its width is the host's.
  func hostLaidOutRoot(size: CGSize, densityScale: CGFloat, heightFollowsDocument: Bool = false) {
    let hostGivenSize = heightFollowsDocument ? CGSize(width: size.width, height: 0) : size
    defer { hostLayout = (hostGivenSize, densityScale) }
    guard let hostLayout,
      hostLayout.rootSize != hostGivenSize || hostLayout.densityScale != densityScale
    else { return }
    hostChangedLayout()
  }

  /// The host changed the layout itself (text size, say): this frame shows it without animating.
  func hostChangedLayout() {
    animator.landUntilNextFrame()
  }

  /// Writes `arrangement`'s placements where the bounds animations show them, once `container`
  /// applied its visibility changes, and hands these animations to every item it covers, in
  /// O(covered items). A hidden item that is not placed keeps its frame.
  func place<Item: NativeAnimatedLayoutItem>(
    _ arrangement: NativeLayoutArrangement<Item>, in container: Item, engine: NativeLayoutEngine
  ) {
    let containerNode = container.layoutNode
    let containerRunsLayoutComputes = NativeLayoutEngine.runsLayoutComputes(containerNode)
    updatingDemand { animator in
      // A collapsible row or a FitBox with nothing that fits hid itself in its own layout: it
      // shows again at its laid-out bounds at once.
      if arrangement.containerIsHidden == true {
        animator.hideInCurrentFrame(componentID: containerNode.componentID)
      }
      let containerShownAtOnce = animator.isShownAtOnce(componentID: containerNode.componentID)
      for placement in arrangement.placements {
        Self.recordLaidOutFrame(of: placement)
        placement.item.frame = Self.layOut(
          placement, inContainerShownAtOnce: containerShownAtOnce,
          containerRunsLayoutComputes: containerRunsLayoutComputes, animator: &animator,
          engine: engine)
      }
      NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
        // Placed or not, so a reused view never keeps a closed session's animations.
        if item.layoutAnimations !== self { item.layoutAnimations = self }
        // A gone item is not placed; it still has to show again at once.
        if item.isHidden { animator.hideUnplaced(componentID: item.layoutNode.componentID) }
      }
    }
  }

  /// Keeps where layout put `placement`'s item, which its own children are arranged in.
  private static func recordLaidOutFrame<Item: NativeAnimatedLayoutItem>(
    of placement: NativeLayoutArrangement<Item>.Placement
  ) {
    let item = placement.item
    if let previous = item.laidOutFrame, previous.size != placement.frame.size {
      // Its children are arranged in this size, which its shown frame may not change yet.
      item.setNeedsLayout()
    }
    item.laidOutFrame = placement.frame
  }

  /// Lays `placement` out through `animator` and returns the frame to show for it.
  private static func layOut<Item: NativeAnimatedLayoutItem>(
    _ placement: NativeLayoutArrangement<Item>.Placement, inContainerShownAtOnce: Bool,
    containerRunsLayoutComputes: Bool, animator: inout NativeSwiftBoundsAnimator,
    engine: NativeLayoutEngine
  ) -> CGRect {
    let node = placement.item.layoutNode
    // The reference applies an offset when painting, so only the placement itself animates.
    let offset = engine.placementOffset(of: node)
    let laidOut = NativeSwiftComponentBounds(
      placement.frame.offsetBy(dx: -offset.dx, dy: -offset.dy))
    let shown = animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: node.componentID, bounds: laidOut, isHidden: placement.item.isHidden,
        animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
        allowsAnimation: node.allowsBoundsAnimation(
          inContainerRunningLayoutComputes: containerRunsLayoutComputes)),
      placedBy: ObjectIdentifier(placement.item), inContainerShownAtOnce: inContainerShownAtOnce)
    // A settled frame is written as laid out, not rounded through the animator's floats.
    return shown == laidOut
      ? placement.frame : CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy)
  }

  private func updatingDemand(_ change: (inout NativeSwiftBoundsAnimator) -> Void) {
    let neededNextFrame = animator.needsNextFrame
    change(&animator)
    if animator.needsNextFrame != neededNextFrame { onFrameDemandChange(animator.needsNextFrame) }
  }
}

#if canImport(UIKit)
  extension NativeLayoutAnimations {
    /// Lands this frame at once when the host's traits changed in a way that moves the layout.
    func traitsChanged(from previous: UITraitCollection?, to current: UITraitCollection) {
      if Self.changesLayout(from: previous, to: current) { hostChangedLayout() }
    }

    /// Whether a trait change moves the layout (text size, display scale, direction), as opposed
    /// to one that only repaints, such as Dark Mode.
    static func changesLayout(from previous: UITraitCollection?, to current: UITraitCollection)
      -> Bool
    {
      guard let previous else { return true }

      return previous.preferredContentSizeCategory != current.preferredContentSizeCategory
        || previous.displayScale != current.displayScale
        || previous.layoutDirection != current.layoutDirection
        || previous.legibilityWeight != current.legibilityWeight
    }
  }
#endif

/// The time size animations run on: the document's, plus the system time that passed while the
/// document's clock stood still (frozen, or not a number). AndroidX times them on the system clock
/// (RemoteComposeView.java:1351), so a host clock that stops never holds a motion forever.
struct NativeLayoutMotionClock {
  private var lastDocumentSeconds: TimeInterval?
  private var lastSystemSeconds: TimeInterval?
  /// System seconds counted while the document's clock stood still.
  private var stillSeconds: TimeInterval = 0

  /// The motion time of a frame at `documentSeconds`, read at `systemSeconds`.
  mutating func motionSeconds(documentSeconds: TimeInterval, systemSeconds: TimeInterval)
    -> TimeInterval
  {
    let documentClockMoved =
      documentSeconds.isFinite && documentSeconds != lastDocumentSeconds
    if !documentClockMoved, let lastSystemSeconds {
      stillSeconds += max(systemSeconds - lastSystemSeconds, 0)
    }
    if documentSeconds.isFinite { lastDocumentSeconds = documentSeconds }
    lastSystemSeconds = systemSeconds
    guard let lastDocumentSeconds else {
      // No finite document time yet: only the system time that passed can start a motion.
      return stillSeconds > 0 ? stillSeconds : documentSeconds
    }
    return lastDocumentSeconds + stillSeconds
  }
}

/// A host view that its container places through the document's bounds animations.
@MainActor
protocol NativeAnimatedLayoutItem: NativeLayoutItem {
  var frame: CGRect { get set }
  var bounds: CGRect { get }
  var isHidden: Bool { get }
  /// Where its container's layout last placed it, before the bounds animations: the reference lays
  /// a component's children out in its target size, not the size it is animating through.
  var laidOutFrame: CGRect? { get set }
  /// The animations its container placed it through; nil until then, and for a host with none.
  var layoutAnimations: NativeLayoutAnimations? { get set }
  func setNeedsLayout()
}

extension NativeAnimatedLayoutItem {
  /// The bounds this container arranges its children in.
  var arrangedBounds: CGRect { CGRect(origin: .zero, size: laidOutFrame?.size ?? bounds.size) }

  /// Writes `arrangement`'s placements onto its items: through the bounds animations when this
  /// view has them, as laid out otherwise.
  func place(_ arrangement: NativeLayoutArrangement<Self>, engine: NativeLayoutEngine) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      return
    }
    layoutAnimations.place(arrangement, in: self, engine: engine)
  }
}

extension NativeLayoutEngine {
  /// Every item a container's layout covers, placed or not: its children, and the children of the
  /// structural wrappers and FitBox content it looks through, with those wrappers themselves.
  /// Calls `body` on each, without allocating: it runs on every layout pass of an animation.
  static func forEachCoveredLayoutItem<Item: NativeLayoutItem>(
    of item: Item, _ body: (Item) -> Void
  ) {
    let looksThroughFitBoxContent = isFitBox(item.layoutNode)
    for child in item.layoutChildren {
      body(child)
      let looksThrough =
        isStructural(child.layoutNode)
        || (looksThroughFitBoxContent && isFitBoxContent(child.layoutNode))
      if looksThrough { forEachCoveredLayoutItem(of: child, body) }
    }
  }
}

extension NativeLayoutNode {
  /// False when the last LayoutCompute a container that runs them applies (measure ones, then
  /// position ones, each with its bounds array: LayoutComputeOperation.java:226-274) does not
  /// animate its changes.
  func allowsBoundsAnimation(inContainerRunningLayoutComputes containerRunsLayoutComputes: Bool)
    -> Bool
  {
    guard containerRunsLayoutComputes, !layoutComputes.isEmpty else { return true }

    func lastApplied(_ type: Int) -> NativeSwiftLayoutComputeSnapshot? {
      layoutComputes.last { $0.type == type && $0.hasBoundsArray }
    }
    let applied =
      lastApplied(NativeSwiftLayoutComputeType.position)
      ?? lastApplied(NativeSwiftLayoutComputeType.measure)
    return applied?.animateChanges ?? true
  }
}

extension NativeSwiftComponentBounds {
  fileprivate init(_ rect: CGRect) {
    self.init(
      x: Float(rect.minX), y: Float(rect.minY), width: Float(rect.width),
      height: Float(rect.height))
  }
}

extension CGRect {
  fileprivate init(_ bounds: NativeSwiftComponentBounds) {
    self.init(
      x: CGFloat(bounds.x), y: CGFloat(bounds.y), width: CGFloat(bounds.width),
      height: CGFloat(bounds.height))
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  /// What a caller that owns the session drives on an AppKit document view.
  @MainActor
  protocol NativeMacDocumentFrames: NSView {
    /// Resolves the frame at `timeSeconds` and lays it out.
    func refresh(timeSeconds: TimeInterval, wallClock: NativeSwiftWallClock) throws
    /// The laid-out component tree, as the conformance `tree` probe reads it.
    func layoutTree() -> [[String: Any]]
    /// Whether the size and position animations need a later frame.
    var requestsLayoutAnimationFrames: Bool { get }
    /// How the frame driver drives the next frames.
    var frameDriverMode: NativeMacFrameDriverMode { get }
  }
#endif
