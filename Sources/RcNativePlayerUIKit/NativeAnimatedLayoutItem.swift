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

/// A host view that its container places through the document's bounds animations.
@MainActor
protocol NativeAnimatedLayoutItem: NativeLayoutItem {
  var frame: CGRect { get set }
  var bounds: CGRect { get }
  var isHidden: Bool { get }
  /// Whether layout hid it or the document made it gone; a view hidden only to be drawn
  /// elsewhere (a visibility overlay) still counts as shown.
  var isHiddenFromLayout: Bool { get }
  /// Where its container last placed it, before animation: AndroidX lays children out in the
  /// target size, not the animated one.
  var laidOutFrame: CGRect? { get set }
  /// Where its container's animations last showed it; its frame reads differently under a
  /// rotation.
  var shownFrame: CGRect? { get set }
  /// Its size and position animation; empty before its first layout in the current session.
  var boundsState: NativeSwiftComponentBoundsState { get set }
  /// The animations its container placed it through; nil for a host without them. Held weakly:
  /// the animations hold their moving views, which would keep a closed session alive.
  var layoutAnimations: NativeLayoutAnimations? { get set }
  /// The `sessionNumber` of the animations that last claimed it; 0 before any.
  var layoutSessionNumber: UInt64 { get set }
  func setNeedsLayout()
}

extension NativeAnimatedLayoutItem {
  var isHiddenFromLayout: Bool { isHidden }

  /// The bounds this container arranges its children in: its laid-out size, in its own bounds
  /// units, which differ from its frame's under a transform such as a graphics layer's scale.
  var arrangedBounds: CGRect {
    // A settled view's bounds already are its laid-out size, under any transform.
    guard let laidOutFrame, let shownFrame, laidOutFrame.size != shownFrame.size else {
      return bounds
    }

    let boundsPerShownPoint = boundsPerFramePoint(shownFrame: shownFrame)
    return CGRect(
      origin: .zero,
      size: CGSize(
        width: laidOutFrame.width * boundsPerShownPoint.width,
        height: laidOutFrame.height * boundsPerShownPoint.height))
  }

  /// Bounds units per shown frame point on each axis. An axis with no extent (a size animating
  /// from zero) cannot tell its own scale, so it takes the other axis's, or 1.
  private func boundsPerFramePoint(shownFrame: CGRect) -> CGSize {
    let width = shownFrame.width > 0 ? bounds.width / shownFrame.width : nil
    let height = shownFrame.height > 0 ? bounds.height / shownFrame.height : nil
    return CGSize(width: width ?? height ?? 1, height: height ?? width ?? 1)
  }

  /// Marks this view and every component view below it for layout.
  func setSubtreeNeedsLayout() {
    setNeedsLayout()
    for child in layoutChildren { child.setSubtreeNeedsLayout() }
  }

  /// Hands the layout animations of `departed`, views that just left the tree, to the views here
  /// that show the same components and have none yet, in order for a repeated id: AndroidX does not
  /// rebuild components with their views. O(views in both); runs only when a view departed.
  func adoptLayoutAnimations(from departed: [Self]) {
    var departedViews: [Int: ArraySlice<Self>] = [:]  // lint-ok: filled through its subscript below
    for root in departed {
      root.forEachInSubtree { view in
        guard view.boundsState.hasLaidOut else { return }

        departedViews[view.layoutNode.componentID, default: []].append(view)
      }
    }
    guard !departedViews.isEmpty else { return }

    forEachInSubtree { view in
      guard !view.boundsState.hasLaidOut,
        let old = departedViews[view.layoutNode.componentID]?.popFirst()
      else { return }

      old.layoutAnimations?.handOver(from: old, to: view)
    }
  }

  /// Calls `body` on this view and every component view below it.
  private func forEachInSubtree(_ body: (Self) -> Void) {
    body(self)
    for child in layoutChildren { child.forEachInSubtree(body) }
  }

  /// Writes `arrangement`'s placements onto its items, through the animations when it has them.
  func place(_ arrangement: NativeLayoutArrangement<Self>) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      return
    }

    layoutAnimations.place(arrangement, in: self)
  }
}

/// What a layout pass measured of the bound components: their sizes, and the scrolls among them.
struct NativeMeasuredLayout: Equatable {
  var componentSizes: [Int: NativeSwiftMeasuredSize] = [:]
  var scrolls: [Int: NativeSwiftScrollMeasurement] = [:]

  /// Whether no component size was measured. Every scroll is also a sized component, so an
  /// empty layout has no scrolls either.
  var isEmpty: Bool { componentSizes.isEmpty }
}

/// Layout consumes the target size. A canvas can read the current bounds once its source's
/// animation was placed. Keep the two samples together when walking the host's tree.
struct NativeAnimationMeasurements<Owner> {
  let boundIDs: Set<Int>
  let paintIDs: Set<Int>
  var targets = NativeMeasuredLayout()
  var shown: [Int: NativeSwiftMeasuredSize] = [:]
  var paintOwners: [Int: Owner] = [:]

  mutating func record(
    _ componentID: Int, owner: Owner, target: CGSize?, current: CGSize?,
    scroll: NativeSwiftScrollMeasurement?
  ) {
    if paintIDs.contains(componentID) { paintOwners[componentID] = owner }
    guard boundIDs.contains(componentID), let target else { return }
    targets.componentSizes[componentID] = NativeSwiftMeasuredSize(
      width: Float(target.width), height: Float(target.height))
    targets.scrolls[componentID] = scroll
    if !paintIDs.isEmpty, let current, current != target {
      shown[componentID] = NativeSwiftMeasuredSize(
        width: Float(current.width), height: Float(current.height))
    }
  }

  /// Coordinate changes can keep the frame's existing work accounting. A change in any canvas's
  /// command, path, or text cost in `budget` requires re-accounting the frame with the replacement
  /// commands.
  func paintRequiresNewAccounting<Accounted: NativeAccountedDrawCommand>(
    _ commands: [Int: [NativeSwiftDrawCommandSnapshot]], budget: NativeFrameBudget,
    limits: RemoteComposeNativeExecutionLimits, accountedCommands: (Owner) -> [Accounted]
  ) throws -> Bool {
    var changedCost = false
    for (componentID, replacement) in commands {
      if let owner = paintOwners[componentID],
        !budget.chargesTheSame(accountedCommands(owner), as: replacement)
      {
        changedCost = true
      }
      try budget.validatePaintGeometry(replacement, componentID: componentID, limits: limits)
    }
    return changedCost
  }
}

extension NativeLayoutEngine {
  /// Calls `body` on every item a container's layout covers: its children, and through structural
  /// wrappers and FitBox content. Allocates nothing: it runs on every animated layout pass.
  static func forEachCoveredLayoutItem<Item: NativeLayoutItem>(
    of item: Item, _ body: (Item) -> Void
  ) {
    let inFitBox = isFitBox(item.layoutNode)
    for child in item.layoutChildren {
      body(child)
      if coversChildren(of: child.layoutNode, inFitBox: inFitBox) {
        forEachCoveredLayoutItem(of: child, body)
      }
    }
  }

  /// Whether a container's layout also covers the children of its child `node`: a structural
  /// wrapper, or a FitBox's content when the container is a FitBox (`inFitBox`).
  static func coversChildren(of node: NativeLayoutNode, inFitBox: Bool) -> Bool {
    isStructural(node) || (inFitBox && isFitBoxContent(node))
  }
}

extension NativeLayoutNode {
  /// False when the last LayoutCompute applied to this node turns animation off
  /// (LayoutComputeOperation.java:226-274: position ones win over measure ones).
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
