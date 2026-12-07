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

/// A host view that its container places through the document's bounds animations.
@MainActor
protocol NativeAnimatedLayoutItem: NativeLayoutItem {
  var frame: CGRect { get set }
  var bounds: CGRect { get }
  var isHidden: Bool { get }
  /// Where its container last placed it, before animation: AndroidX lays children out in the
  /// target size, not the animated one.
  var laidOutFrame: CGRect? { get set }
  /// The animations its container placed it through; nil for a host without them.
  var layoutAnimations: NativeLayoutAnimations? { get set }
  func setNeedsLayout()
}

extension NativeAnimatedLayoutItem {
  /// The bounds this container arranges its children in.
  var arrangedBounds: CGRect { CGRect(origin: .zero, size: laidOutFrame?.size ?? bounds.size) }

  /// Writes `arrangement`'s placements onto its items, through the animations when it has them.
  func place(_ arrangement: NativeLayoutArrangement<Self>, engine: NativeLayoutEngine) {
    guard let layoutAnimations else {
      for placement in arrangement.placements { placement.item.frame = placement.frame }
      // Nothing an earlier session left on a reused view may outlive it, placed or gone.
      NativeLayoutEngine.forEachCoveredLayoutItem(of: self) { item in
        item.laidOutFrame = nil
        item.layoutAnimations = nil
      }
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
  /// A layout's content component, which AndroidX never animates (Component.java:1103 at
  /// androidx-main 2aaa8d5aa2cf).
  var isLayoutContent: Bool { kind == .content && !isCanvasContent }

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
