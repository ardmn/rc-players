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
  private var clock = NativeSwiftLayoutFrameClock()
  /// The state of each view whose animation may still be running, read through a weak reference:
  /// a view freed mid-animation stops asking for frames.
  private var movingStates: [ObjectIdentifier: @MainActor () -> NativeSwiftComponentBoundsState?] =
    [:]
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
  /// The demand last passed to `onFrameDemandChange`.
  private var reportedDemand = false

  /// Whether a layout change may start or retarget an animation; off under Reduce Motion.
  var animationsEnabled: Bool {
    get { clock.animationsEnabled }
    set { clock.animationsEnabled = newValue }
  }

  /// Whether a later frame would show something else with nothing new written.
  var needsNextFrame: Bool { movingStates.values.contains { isRunning($0()) } }

  /// Whether `state` belongs to a view whose motion a later frame would advance.
  private func isRunning(_ state: NativeSwiftComponentBoundsState?) -> Bool {
    guard let state else { return false }

    return state.isMoving && clock.isCurrent(laidOutIn: state.frameNumber)
  }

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
    updatingDemand {
      clock.beginFrame(at: motionSeconds)
      movingStates = movingStates.filter { isRunning($0.value()) }
    }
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
    clock.landUntilNextFrame()
  }

  /// Writes `arrangement`'s placements as the animations show them and attaches these animations
  /// to every item `container` covers, in O(covered items).
  func place<Item: NativeAnimatedLayoutItem>(
    _ arrangement: NativeLayoutArrangement<Item>, in container: Item, engine: NativeLayoutEngine
  ) {
    let containerNode = container.layoutNode
    let containerRunsLayoutComputes = NativeLayoutEngine.runsLayoutComputes(containerNode)
    updatingDemand {
      claim(container)
      let frame = clock.frameForLayout(placesComponents: !arrangement.placements.isEmpty)
      // A collapsible row or an empty FitBox hid itself: it shows again at once.
      if arrangement.containerIsHidden == true { hide(container, in: frame) }
      let containerShownAtOnce = container.boundsState?.isShownAtOnce(in: frame) ?? false
      for placement in arrangement.placements {
        claim(placement.item)
        Self.recordLaidOutFrame(of: placement)
        let shown = layOut(
          placement, in: frame, containerShownAtOnce: containerShownAtOnce,
          containerRunsLayoutComputes: containerRunsLayoutComputes, engine: engine)
        placement.item.frame = shown
        placement.item.shownFrame = shown
      }
      NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
        // Even unplaced, so a reused view never keeps a closed session's animations.
        claim(item)
        // A gone item is not placed but must still show again at once.
        if item.isHiddenFromLayout { hide(item, in: frame) }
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

  /// Lays `placement` out in `frame`, keeps its item's state and returns the frame to show for it.
  private func layOut<Item: NativeAnimatedLayoutItem>(
    _ placement: NativeLayoutArrangement<Item>.Placement, in frame: NativeSwiftLayoutFrame,
    containerShownAtOnce: Bool, containerRunsLayoutComputes: Bool, engine: NativeLayoutEngine
  ) -> CGRect {
    let item = placement.item
    let node = item.layoutNode
    // AndroidX applies offsets when painting, so only the placement animates.
    let offset = engine.placementOffset(of: node)
    let laidOut = NativeSwiftComponentBounds(
      placement.frame.offsetBy(dx: -offset.dx, dy: -offset.dy))
    let state = NativeSwiftComponentBoundsState.next(
      after: item.boundsState,
      laidOut: NativeSwiftLaidOutComponent(
        componentID: node.componentID, bounds: laidOut, isHidden: item.isHiddenFromLayout,
        animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
        allowsAnimation: node.allowsBoundsAnimation(
          inContainerRunningLayoutComputes: containerRunsLayoutComputes)),
      in: frame, containerShownAtOnce: containerShownAtOnce)
    item.boundsState = state
    track(item)
    let shown = state?.shownBounds ?? laidOut
    // A settled frame keeps the CGFloat layout values instead of the Float round trip.
    return shown == laidOut
      ? placement.frame : CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy)
  }

  /// Moves `previous`'s animation to `rebuilt`, a new view of the same component.
  func handOver<Item: NativeAnimatedLayoutItem>(from previous: Item, to rebuilt: Item) {
    rebuilt.layoutAnimations = self
    rebuilt.boundsState = previous.boundsState
    rebuilt.laidOutFrame = previous.laidOutFrame
    rebuilt.shownFrame = previous.shownFrame
    // A new view starts at a zero frame; show it where the old one was until its next placement.
    if let shown = previous.shownFrame { rebuilt.frame = shown }
    previous.boundsState = nil
    track(previous)
    track(rebuilt)
  }

  /// Hides `item` in `frame`: it stops moving and shows its next layout at once.
  private func hide(_ item: some NativeAnimatedLayoutItem, in frame: NativeSwiftLayoutFrame) {
    item.boundsState?.hide(in: frame)
    track(item)
  }

  /// Keeps `item` counted towards frame demand exactly while its motion runs, so a settled view
  /// costs the demand check nothing. A new entry replaces one whose view was freed, since a new
  /// view can reuse the freed one's identifier.
  private func track(_ item: some NativeAnimatedLayoutItem) {
    let key = ObjectIdentifier(item)
    guard item.boundsState?.isMoving == true else {
      movingStates[key] = nil
      return
    }

    if movingStates[key]?() == nil { movingStates[key] = { [weak item] in item?.boundsState } }
  }

  /// Attaches `item` to these animations; a view reused from a closed session starts afresh.
  private func claim(_ item: some NativeAnimatedLayoutItem) {
    guard item.layoutAnimations !== self else { return }

    item.layoutAnimations = self
    item.boundsState = nil
  }

  /// Applies `change` and reports frame demand when it differs from the last report, which also
  /// catches demand a freed view dropped between changes.
  private func updatingDemand(_ change: () -> Void) {
    change()
    let demand = needsNextFrame
    if demand != reportedDemand {
      reportedDemand = demand
      onFrameDemandChange(demand)
    }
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
