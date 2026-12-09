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
  /// Where its container last placed it, before animation: AndroidX lays children out in the
  /// target size, not the animated one.
  var laidOutFrame: CGRect? { get set }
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
  /// The bounds this container arranges its children in.
  var arrangedBounds: CGRect { CGRect(origin: .zero, size: laidOutFrame?.size ?? bounds.size) }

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
  func place(_ arrangement: NativeLayoutArrangement<Self>, engine: NativeLayoutEngine) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      return
    }

    layoutAnimations.place(arrangement, in: self, engine: engine)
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
