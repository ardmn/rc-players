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

/// Animates the size and position changes of one document session's views as their containers
/// place them. Main-actor isolated, like the views.
@MainActor
final class NativeLayoutAnimations {
  private var animator = NativeSwiftBoundsAnimator()
  private var motionClock = NativeLayoutMotionClock()
  /// The root size and density the host last laid the document out in.
  private var hostLayout: (rootSize: CGSize, densityScale: CGFloat)?

  /// Reads the Reduce Motion setting; injectable for tests.
  private let reducesMotion: @MainActor () -> Bool
  /// Reads monotonic system time, which keeps moving when the document clock stops; injectable.
  private let systemSeconds: @MainActor () -> TimeInterval

  init(
    reducesMotion: @escaping @MainActor () -> Bool = NativeLayoutAnimations.systemReducesMotion,
    systemSeconds: @escaping @MainActor () -> TimeInterval = CACurrentMediaTime
  ) {
    self.reducesMotion = reducesMotion
    self.systemSeconds = systemSeconds
  }

  /// Called with `needsNextFrame` each time it changes; set by `start`.
  private(set) var onFrameDemandChange: @MainActor (Bool) -> Void = { _ in }

  /// Whether a layout change may start or retarget an animation; off under Reduce Motion.
  var animationsEnabled: Bool {
    get { animator.animationsEnabled }
    set { animator.animationsEnabled = newValue }
  }

  /// Whether a later frame would show something else with nothing new written.
  var needsNextFrame: Bool { animator.needsNextFrame }

  /// Begins a frame at `timeSeconds` under the current Reduce Motion setting and reports frame
  /// demand to `onFrameDemandChange`; a host calls it for each frame it installs.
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

  /// Starts the next frame at document time `timeSeconds`. Without `framesFollow` the layout lands
  /// at once, since no later frame would finish an animation.
  func beginFrame(at timeSeconds: TimeInterval, framesFollow: Bool = true) {
    let motionSeconds = motionClock.motionSeconds(
      documentSeconds: timeSeconds, systemSeconds: systemSeconds())
    updatingDemand { $0.beginFrame(at: motionSeconds) }
    if !framesFollow || motionClock.rebased { hostChangedLayout() }
  }

  /// Records the root size and density; a change lands every component at once. With
  /// `heightFollowsDocument` (a host sized it to its measured height) only the width counts.
  func hostLaidOutRoot(size: CGSize, densityScale: CGFloat, heightFollowsDocument: Bool = false) {
    defer { hostLayout = (size, densityScale) }
    guard let hostLayout else { return }

    let widthChanged = hostLayout.rootSize.width != size.width
    let pinnedHeightChanged = !heightFollowsDocument && hostLayout.rootSize.height != size.height
    if widthChanged || pinnedHeightChanged || hostLayout.densityScale != densityScale {
      hostChangedLayout()
    }
  }

  /// Lands this frame's layout without animating: the host itself changed it (text size, say).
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
      animator.recordLayoutPass()
      // A collapsible row or an empty FitBox hid itself: it shows again at once.
      if arrangement.containerIsHidden == true {
        animator.hideInCurrentFrame(componentID: containerNode.componentID)
      }
      let containerShownAtOnce = animator.isShownAtOnce(componentID: containerNode.componentID)
      for placement in arrangement.placements {
        Self.recordLaidOutFrame(of: placement)
        let shown = Self.layOut(
          placement, inContainerShownAtOnce: containerShownAtOnce,
          containerRunsLayoutComputes: containerRunsLayoutComputes, animator: &animator,
          engine: engine)
        placement.item.frame = shown
        placement.item.shownFrame = shown
      }
      NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
        // Even unplaced, so a reused view never keeps a closed session's animations.
        if item.layoutAnimations !== self { item.layoutAnimations = self }
        // A gone item is not placed but must still show again at once.
        if item.isHiddenFromLayout {
          animator.hideUnplaced(componentID: item.layoutNode.componentID)
        }
      }
    }
  }

  /// Remembers where layout put `placement`'s item: its children are arranged in that size.
  private static func recordLaidOutFrame<Item: NativeAnimatedLayoutItem>(
    of placement: NativeLayoutArrangement<Item>.Placement
  ) {
    let item = placement.item
    let textWidthChanged: Bool
    if let textWidth = placement.textMeasurementWidth, item.layoutCache.placedTextWidth != textWidth
    {
      item.layoutCache.placedTextWidth = textWidth
      textWidthChanged = true
    } else {
      textWidthChanged = false
    }
    if textWidthChanged || item.laidOutFrame.map({ $0.size != placement.frame.size }) == true {
      // The shown frame may be unchanged, so new target geometry still needs layout.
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
    // AndroidX applies offsets when painting, so only the placement animates.
    let offset = engine.placementOffset(of: node)
    let laidOut = NativeSwiftComponentBounds(
      placement.frame.offsetBy(dx: -offset.dx, dy: -offset.dy))
    let shown = animator.layOut(
      NativeSwiftLaidOutComponent(
        componentID: node.componentID, bounds: laidOut, isHidden: placement.item.isHiddenFromLayout,
        animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
        allowsAnimation: node.allowsBoundsAnimation(
          inContainerRunningLayoutComputes: containerRunsLayoutComputes)),
      placedBy: ObjectIdentifier(placement.item), inContainerShownAtOnce: inContainerShownAtOnce)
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

#if canImport(UIKit)
  extension NativeLayoutAnimations {
    /// Lands this frame at once when a trait change moves the layout.
    func traitsChanged(from previous: UITraitCollection?, to current: UITraitCollection) {
      if Self.changesLayout(from: previous, to: current) { hostChangedLayout() }
    }

    /// Whether a trait change moves the layout (text size, display scale, direction), unlike one
    /// that only repaints, such as Dark Mode.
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
