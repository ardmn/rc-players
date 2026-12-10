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
  /// This session's number, unique in the process: `claim` reads it, not the view's weak
  /// reference, to tell a view from a closed session.
  let sessionNumber = NativeLayoutAnimations.takeSessionNumber()
  /// The last number `takeSessionNumber()` gave out.
  private static var lastSessionNumber: UInt64 = 0
  /// The views whose motion asks for frames.
  private var movingViews = NativeMovingLayoutViews()
  /// Views that left the tree in the current update; see `noteDeparted(_:)`.
  private var departedViews: [AnyObject] = []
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
  var needsNextFrame: Bool {
    !movingViews.isEmpty
  }

  /// Calls `body` on every view whose motion asks for frames.
  func forEachMovingView(_ body: (any NativeAnimatedLayoutItem) -> Void) {
    movingViews.forEach(body)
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

  private static func takeSessionNumber() -> UInt64 {
    lastSessionNumber += 1
    return lastSessionNumber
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
      movingViews.dropViewsNotAsking(on: clock)
    }
    if !framesFollow || motionClock.rebased { hostChangedLayout() }
  }

  /// Records the root size and density; a change lands every component at once. With
  /// `heightFollowsDocument` (a host sized it to its measured height) only the width counts.
  ///
  /// - Returns: Whether the change lands this frame's layout.
  @discardableResult
  func hostLaidOutRoot(
    size: CGSize, densityScale: CGFloat, heightFollowsDocument: Bool = false
  ) -> Bool {
    defer { hostLayout = (size, densityScale) }
    guard let hostLayout else { return false }

    let widthChanged = hostLayout.rootSize.width != size.width
    let pinnedHeightChanged = !heightFollowsDocument && hostLayout.rootSize.height != size.height
    let rootChanged =
      widthChanged || pinnedHeightChanged || hostLayout.densityScale != densityScale
    if rootChanged { hostChangedLayout() }
    return rootChanged
  }

  /// Lands this frame's layout without animating: the host itself changed it (text size, say).
  func hostChangedLayout() {
    clock.landUntilNextFrame()
  }

  /// Writes `arrangement`'s placements as the animations show them and attaches these animations
  /// to every item `container` covers, in O(covered items).
  func place<Item: NativeAnimatedLayoutItem>(
    _ arrangement: NativeLayoutArrangement<Item>, in container: Item
  ) {
    let containerNode = container.layoutNode
    let containerRunsLayoutComputes = NativeLayoutEngine.runsLayoutComputes(containerNode)
    updatingDemand {
      claim(container)
      let frame = clock.frameForLayout(placesComponents: !arrangement.placements.isEmpty)
      // A collapsible row or an empty FitBox hid itself: it shows again at once.
      if arrangement.containerIsHidden == true { hide(container, in: frame) }
      // Every placed item is covered: claimed here, before its state is read below. Even an
      // unplaced one is claimed, so a reused view never keeps a closed session's animations.
      let placesEveryChild = Self.placesEveryChild(of: container, in: arrangement)
      if !placesEveryChild {
        NativeLayoutEngine.forEachCoveredLayoutItem(of: container) { item in
          claim(item)
          // A gone item is not placed but must still show again at once.
          if item.isHiddenFromLayout { hide(item, in: frame) }
        }
      }
      let containerShownAtOnce = container.boundsState.isShownAtOnce(in: frame)
      for placement in arrangement.placements {
        if placesEveryChild { claim(placement.item) }
        Self.recordLaidOutFrame(of: placement)
        let shown =
          frame.landsAtOnce
          ? land(placement, in: frame)
          : layOut(
            placement, in: frame, containerShownAtOnce: containerShownAtOnce,
            containerRunsLayoutComputes: containerRunsLayoutComputes)
        placement.item.frame = shown
        placement.item.shownFrame = shown
      }
    }
  }

  /// Whether `arrangement` places each child of `container` in order, so the placed items are all
  /// it covers: the engine places no gone or covered-through child. O(children).
  private static func placesEveryChild<Item: NativeAnimatedLayoutItem>(
    of container: Item, in arrangement: NativeLayoutArrangement<Item>
  ) -> Bool {
    let children = container.layoutChildren
    let placements = arrangement.placements
    let placesEveryChild =
      children.count == placements.count
      && children.indices.allSatisfy { children[$0] === placements[$0].item }
    // Checked only in debug builds: every layout pass runs this.
    assert(
      !placesEveryChild || !coversChildrenOfAChild(of: container),
      "the engine placed a child whose children its container covers")
    return placesEveryChild
  }

  /// Whether `container`'s layout covers the children of any of its children.
  private static func coversChildrenOfAChild<Item: NativeAnimatedLayoutItem>(
    of container: Item
  ) -> Bool {
    let inFitBox = NativeLayoutEngine.isFitBox(container.layoutNode)
    return container.layoutChildren.contains {
      NativeLayoutEngine.coversChildren(of: $0.layoutNode, inFitBox: inFitBox)
    }
  }

  /// Shows `placement` where it is laid out, in a frame that lands every layout at once: its state
  /// settles there without reading its animation, which only a moving layout needs.
  private func land<Item: NativeAnimatedLayoutItem>(
    _ placement: NativeLayoutArrangement<Item>.Placement, in frame: NativeSwiftLayoutFrame
  ) -> CGRect {
    let item = placement.item
    let component = NativeSwiftLaidOutComponent(
      componentID: placement.componentID, bounds: Self.laidOutBounds(of: placement),
      isHidden: item.isHiddenFromLayout, animationSpecID: nil, animationSpec: nil,
      allowsAnimation: false)
    _ = item.boundsState.layOut(component, in: frame)
    movingViews.track(item, asksForFrames: false)
    return placement.frame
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
    containerShownAtOnce: Bool, containerRunsLayoutComputes: Bool
  ) -> CGRect {
    let item = placement.item
    let node = item.layoutNode
    let offset = placement.offset
    let laidOut = Self.laidOutBounds(of: placement)
    let component = NativeSwiftLaidOutComponent(
      componentID: placement.componentID, bounds: laidOut, isHidden: item.isHiddenFromLayout,
      animationSpecID: node.animationSpecID, animationSpec: node.animationSpec,
      allowsAnimation: node.allowsBoundsAnimation(
        inContainerRunningLayoutComputes: containerRunsLayoutComputes))
    let (shown, isMoving) = Self.layOut(
      component, in: frame, containerShownAtOnce: containerShownAtOnce, state: &item.boundsState)
    // Laid out on this frame, it asks for frames exactly while it moves.
    movingViews.track(item, asksForFrames: isMoving)
    // A settled frame keeps the CGFloat layout values instead of the Float round trip.
    return shown == laidOut
      ? placement.frame : CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy)
  }

  /// Where layout put `placement`'s item before its offset: AndroidX applies offsets when
  /// painting, so only the placement animates.
  private static func laidOutBounds<Item>(
    of placement: NativeLayoutArrangement<Item>.Placement
  ) -> NativeSwiftComponentBounds {
    NativeSwiftComponentBounds(placement.frameBeforeOffset)
  }

  /// Remembers that `view` left the tree in the current update, so `takeDepartedViews()` can hand
  /// its animation to the view that replaces it.
  func noteDeparted(_ view: some NativeAnimatedLayoutItem) {
    departedViews.append(view)
  }

  /// The views noted as departed since the last call, of `Item`'s type.
  func takeDepartedViews<Item: NativeAnimatedLayoutItem>(of _: Item.Type) -> [Item] {
    defer { departedViews = [] }
    return departedViews.compactMap { $0 as? Item }
  }

  /// Lays `component` out through `state` in one access to it, which a view's state copied out and
  /// back per read would cost several times over; returns the bounds to show and whether it moves.
  private static func layOut(
    _ component: NativeSwiftLaidOutComponent, in frame: NativeSwiftLayoutFrame,
    containerShownAtOnce: Bool, state: inout NativeSwiftComponentBoundsState
  ) -> (shown: NativeSwiftComponentBounds, isMoving: Bool) {
    let shown = state.layOut(component, in: frame, containerShownAtOnce: containerShownAtOnce)
    return (shown, state.isMoving)
  }

  /// Moves `previous`'s animation to `rebuilt`, a new view of the same component.
  func handOver<Item: NativeAnimatedLayoutItem>(from previous: Item, to rebuilt: Item) {
    rebuilt.layoutAnimations = self
    rebuilt.layoutSessionNumber = sessionNumber
    rebuilt.boundsState = previous.boundsState
    rebuilt.laidOutFrame = previous.laidOutFrame
    rebuilt.shownFrame = previous.shownFrame
    // A new view starts at a zero frame; show it where the old one was until its next placement.
    if let shown = previous.shownFrame { rebuilt.frame = shown }
    previous.boundsState = NativeSwiftComponentBoundsState()
    movingViews.track(previous, asksForFrames: false)
    movingViews.track(rebuilt, asksForFrames: rebuilt.boundsState.asksForFrames(on: clock))
  }

  /// Hides `item` in `frame`: it stops moving and shows its next layout at once.
  private func hide(_ item: some NativeAnimatedLayoutItem, in frame: NativeSwiftLayoutFrame) {
    item.boundsState.hide(in: frame)
    movingViews.track(item, asksForFrames: false)
  }

  /// Attaches `item` to these animations; a view reused from a closed session starts afresh.
  private func claim(_ item: some NativeAnimatedLayoutItem) {
    guard item.layoutSessionNumber != sessionNumber else { return }

    item.layoutAnimations = self
    item.layoutSessionNumber = sessionNumber
    item.boundsState = NativeSwiftComponentBoundsState()
  }

  /// Applies `change` and reports frame demand when it differs from the last report.
  private func updatingDemand(_ change: () -> Void) {
    change()
    let demand = needsNextFrame
    if demand != reportedDemand {
      reportedDemand = demand
      onFrameDemandChange(demand)
    }
  }
}

/// The views whose motion asks for frames, so frame demand is whether any is left. Held strongly,
/// since a weak reference slows every retain of its view.
@MainActor
struct NativeMovingLayoutViews {
  private var views: [ObjectIdentifier: any NativeAnimatedLayoutItem] = [:]

  /// Whether no view asks for frames.
  var isEmpty: Bool { views.isEmpty }

  /// Keeps `view` while `asksForFrames`, as its bounds state answers it, and drops it otherwise.
  mutating func track(_ view: some NativeAnimatedLayoutItem, asksForFrames: Bool) {
    if asksForFrames {
      views[ObjectIdentifier(view)] = view
    } else if !views.isEmpty {
      // Most views are settled: skip the hash lookup while nothing moves.
      views[ObjectIdentifier(view)] = nil
    }
  }

  /// Calls `body` on every view kept.
  func forEach(_ body: (any NativeAnimatedLayoutItem) -> Void) {
    for view in views.values { body(view) }
  }

  /// Drops the views that stopped asking for frames as `clock` began a frame: those no layout
  /// reached in the last one, as AndroidX stops at a component no container lays out.
  mutating func dropViewsNotAsking(on clock: NativeSwiftLayoutFrameClock) {
    // Copies the map only on a frame that drops a view, unlike a filter on every frame of a motion.
    for (key, view) in views where !view.boundsState.asksForFrames(on: clock) {
      views[key] = nil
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
