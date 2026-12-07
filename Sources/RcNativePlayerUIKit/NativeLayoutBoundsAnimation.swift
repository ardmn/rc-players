import CoreGraphics
import Foundation

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

#if canImport(RcNativePlayerCore)
  @_spi(LayoutAnimation) import RcNativePlayerCore
#endif

/// Animates the size and position changes of one document session's views as their containers
/// place them; a host makes one per document, as AndroidX's components are new per document.
@MainActor
final class NativeLayoutAnimations {
  private var animator = NativeSwiftBoundsAnimator()
  /// Marks for layout each container that placed a moving item; the next frame calls them.
  private var containersPlacingMotions: [ObjectIdentifier: @MainActor () -> Void] = [:]

  /// Reads the Reduce Motion setting; injectable for tests.
  private let reducesMotion: @MainActor () -> Bool

  init(
    reducesMotion: @escaping @MainActor () -> Bool = NativeLayoutAnimations.systemReducesMotion
  ) {
    self.reducesMotion = reducesMotion
  }

  /// Called with `needsNextFrame` each time it changes; set by `start`.
  private(set) var onFrameDemandChange: @MainActor (Bool) -> Void = { _ in }

  /// Whether the host lets a layout change start or retarget an animation; Reduce Motion also
  /// turns them off.
  var animationsEnabled = true {
    didSet { followReduceMotion() }
  }

  /// Whether a later frame would show something else with nothing new written.
  var needsNextFrame: Bool { animator.needsNextFrame }

  /// Starts the first frame at `timeSeconds` and reports frame demand to `onFrameDemandChange`.
  func start(
    at timeSeconds: TimeInterval, framesFollow: Bool,
    onFrameDemandChange: @escaping @MainActor (Bool) -> Void
  ) {
    self.onFrameDemandChange = onFrameDemandChange
    followReduceMotion()
    beginFrame(at: timeSeconds, framesFollow: framesFollow)
  }

  /// Turns animations off while Reduce Motion is on, or the host turned them off.
  func followReduceMotion() {
    animator.animationsEnabled = animationsEnabled && !reducesMotion()
  }

  /// Whether the system's Reduce Motion is on.
  static func systemReducesMotion() -> Bool {
    #if canImport(UIKit)
      UIAccessibility.isReduceMotionEnabled
    #elseif canImport(AppKit)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #endif
  }

  /// Starts the next frame at document time `timeSeconds`, which times the motions as AndroidX's
  /// player clock does. Without `framesFollow` the layout lands at once, since no later frame
  /// would finish an animation.
  func beginFrame(at timeSeconds: TimeInterval, framesFollow: Bool = true) {
    updatingDemand { $0.beginFrame(at: timeSeconds) }
    // A host lays out only dirty views; AndroidX re-applies every motion per paint.
    for setNeedsLayout in containersPlacingMotions.values { setNeedsLayout() }
    containersPlacingMotions.removeAll(keepingCapacity: true)
    if !framesFollow { hostChangedLayout() }
  }

  /// Lands the next layout pass's frame without animating: for an Android configuration change
  /// (density, text size, rotation), which recreates AndroidX's view; a plain resize animates.
  func hostChangedLayout() {
    animator.landUntilNextFrame()
  }

  /// Writes `arrangement`'s placements as the animations show them and attaches these animations
  /// to every item `container` covers, in O(covered items).
  func place<Item: NativeAnimatedLayoutItem>(
    _ arrangement: NativeLayoutArrangement<Item>, in container: Item, engine: NativeLayoutEngine
  ) {
    let containerNode = container.layoutNode
    let containerRunsLayoutComputes = NativeLayoutEngine.runsLayoutComputes(containerNode)
    updatingDemand { animator in
      // A collapsible row or an empty FitBox hid itself: it shows again at once.
      if arrangement.containerIsHidden == true {
        animator.hide(componentID: containerNode.componentID)
      }
      let containerShownAtOnce = animator.isShownAtOnce(componentID: containerNode.componentID)
      var placesAMotion = false
      for placement in arrangement.placements {
        Self.recordLaidOutFrame(of: placement)
        placement.item.frame = Self.layOut(
          placement, inHiddenContainer: container.isHidden,
          inContainerShownAtOnce: containerShownAtOnce,
          containerRunsLayoutComputes: containerRunsLayoutComputes, animator: &animator,
          engine: engine)
        placesAMotion =
          placesAMotion || animator.isMoving(componentID: placement.item.layoutNode.componentID)
      }
      if placesAMotion {
        containersPlacingMotions[ObjectIdentifier(container)] = { [weak container] in
          container?.setNeedsLayout()
        }
      }
      NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
        // Even unplaced, so a reused view never keeps a closed session's animations.
        if item.layoutAnimations !== self { item.layoutAnimations = self }
        // A gone item is not placed but must still show again at once.
        if item.isHidden { animator.hide(componentID: item.layoutNode.componentID) }
      }
    }
  }

  /// Remembers where layout put `placement`'s item: its children are arranged in that size.
  private static func recordLaidOutFrame<Item: NativeAnimatedLayoutItem>(
    of placement: NativeLayoutArrangement<Item>.Placement
  ) {
    let item = placement.item
    if let previous = item.laidOutFrame, previous.size != placement.frame.size {
      // The shown frame may not change yet, so the new size must ask for a layout itself.
      item.setNeedsLayout()
    }
    item.laidOutFrame = placement.frame
  }

  /// Lays `placement` out through `animator` and returns the frame to show for it.
  private static func layOut<Item: NativeAnimatedLayoutItem>(
    _ placement: NativeLayoutArrangement<Item>.Placement, inHiddenContainer: Bool,
    inContainerShownAtOnce: Bool,
    containerRunsLayoutComputes: Bool, animator: inout NativeSwiftBoundsAnimator,
    engine: NativeLayoutEngine
  ) -> CGRect {
    let node = placement.item.layoutNode
    // AndroidX applies offsets when painting, so only the placement animates.
    let offset = engine.placementOffset(of: node)
    let laidOut = NativeSwiftComponentBounds(
      placement.frame.offsetBy(dx: -offset.dx, dy: -offset.dy))
    let shown = animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: node.componentID, bounds: laidOut,
        // A gone container's children enter with it at once (Component.java:1387-1405).
        isHidden: placement.item.isHidden || inHiddenContainer,
        animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
        allowsAnimation: !node.isLayoutContent
          && node.allowsBoundsAnimation(
            inContainerRunningLayoutComputes: containerRunsLayoutComputes)
      ),
      inContainerShownAtOnce: inContainerShownAtOnce)
    // A settled frame keeps the CGFloat layout values instead of the animator's Float round trip.
    return shown == laidOut
      ? placement.frame : CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy)
  }

  /// Applies `change` and reports a change of frame demand.
  private func updatingDemand(_ change: (inout NativeSwiftBoundsAnimator) -> Void) {
    let neededNextFrame = animator.needsNextFrame
    change(&animator)
    if animator.needsNextFrame != neededNextFrame { onFrameDemandChange(animator.needsNextFrame) }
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
