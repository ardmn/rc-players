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
  /// Its size and position animation; nil before its first layout in the current session.
  var boundsState: NativeSwiftComponentBoundsState? { get set }
  /// The animations its container placed it through; nil for a host without them.
  var layoutAnimations: NativeLayoutAnimations? { get set }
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

  /// The views of this subtree whose motion runs, by component id in document order: a host
  /// collects them before it updates or rebuilds the tree, then `adoptLayoutAnimations(_:)`.
  func movingLayoutViews() -> [Int: ArraySlice<Self>] {
    var moving: [Int: ArraySlice<Self>] = [:]
    forEachInSubtree { view in
      guard view.layoutAnimations != nil, view.boundsState?.isMoving == true else { return }

      moving[view.layoutNode.componentID, default: []].append(view)
    }
    return moving
  }

  /// Hands each of `moving`'s motions whose view left this subtree to the new view here that shows
  /// the same component, so a motion survives the host rebuilding or moving its views: AndroidX
  /// components are not rebuilt with their views. Views of a repeated id pair up in document
  /// order. O(views in this subtree); a host calls it only while something moves.
  func adoptLayoutAnimations(_ moving: [Int: ArraySlice<Self>]) {
    guard !moving.isEmpty else { return }

    var viewsHere = Set<ObjectIdentifier>()
    forEachInSubtree { viewsHere.insert(ObjectIdentifier($0)) }
    var departed = moving.mapValues { views in
      ArraySlice(views.filter { !viewsHere.contains(ObjectIdentifier($0)) })
    }
    forEachInSubtree { view in
      guard view.boundsState == nil,
        let old = departed[view.layoutNode.componentID]?.popFirst()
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
  func place(_ arrangement: NativeLayoutArrangement<Self>, engine: NativeLayoutEngine) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      return
    }

    layoutAnimations.place(arrangement, in: self, engine: engine)
  }
}

/// Layout consumes the target size. A canvas can read the current bounds once its source's
/// animation was placed. Keep the two samples together when walking the host's tree.
struct NativeAnimationMeasurements<Owner> {
  let boundIDs: Set<Int>
  let paintIDs: Set<Int>
  var targets: [Int: NativeSwiftMeasuredSize] = [:]
  var shown: [Int: NativeSwiftMeasuredSize] = [:]
  var paintOwners: [Int: Owner] = [:]

  mutating func record(
    _ componentID: Int, owner: Owner, target: CGSize?, current: CGSize?,
    scroll: NativeSwiftScrollMeasurement?
  ) {
    if paintIDs.contains(componentID) { paintOwners[componentID] = owner }
    guard boundIDs.contains(componentID), let target else { return }
    targets[componentID] = NativeSwiftMeasuredSize(
      width: Float(target.width), height: Float(target.height), scroll: scroll)
    if !paintIDs.isEmpty, let current, current != target {
      shown[componentID] = NativeSwiftMeasuredSize(
        width: Float(current.width), height: Float(current.height))
    }
  }

  /// Coordinate changes can keep the frame's existing work accounting. A change in any canvas's
  /// command, path, or text cost requires re-accounting the frame with the replacement commands.
  func paintRequiresNewAccounting(
    _ commands: [Int: [NativeSwiftDrawCommandSnapshot]], budget: NativeFrameBudget,
    limits: RemoteComposeNativeExecutionLimits,
    matchesOriginalCost: (Owner, [NativeSwiftDrawCommandSnapshot]) -> Bool
  ) throws -> Bool {
    var changedCost = false
    for (componentID, replacement) in commands {
      if let owner = paintOwners[componentID], !matchesOriginalCost(owner, replacement) {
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
