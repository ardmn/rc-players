import CoreGraphics
import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A whole-tree layout pass with the session's size and position animations applied.
struct NativeAnimatedFrameTree<Item: NativeLayoutItem> {
  /// The frames to show, in pre-order.
  let tree: NativeLayoutFrameTree
  /// The items `tree` lays out, in the same order.
  let items: [Item]
  /// See `NativeSwiftAnimatedLayout`.
  let hasPendingChange: Bool
  let hasRunningAnimation: Bool
  var needsNextFrame: Bool { hasPendingChange || hasRunningAnimation }
}

/// A host view that shows the frames of the animated pass rather than its container's layout.
protocol NativeAnimatedLayoutItem: NativeLayoutItem {
  /// Where the session's bounds animations show this component in its parent, as of the document
  /// view's last animated pass; the parent's layout writes this instead of the laid-out frame.
  var animatedFrame: CGRect? { get set }
  /// Moves the view to `frame` now, whether or not its parent lays out again in this pass.
  func show(at frame: CGRect)
}

extension NativeAnimatedFrameTree where Item: NativeAnimatedLayoutItem {
  /// Puts every component under the root where this pass shows it. The root is the document
  /// view's to place.
  func show() {
    for (item, frame) in zip(items, tree.frames).dropFirst()
    where item.animatedFrame != frame.frame {
      item.animatedFrame = frame.frame
      item.show(at: frame.frame)
    }
  }
}

extension NativeLayoutEngine {
  /// `frameTree(root:size:)` with `session`'s bounds animations applied for frame `frameNumber`,
  /// whose snapshot was resolved at `timeSeconds`; see `NativeSwiftDocumentSession.animateLayout`.
  /// Offsets are not animated: the reference applies them in paint.
  func animatedFrameTree<Item: NativeLayoutItem>(
    root: Item, size: CGSize, session: NativeSwiftDocumentSession, timeSeconds: TimeInterval,
    frameNumber: UInt64
  ) -> NativeAnimatedFrameTree<Item> {
    let laidOut = frameTree(root: root, size: size)
    // `frameTree` lists frames in pre-order over the same items, so the two line up one to one.
    let items = Self.preorder(root)
    let offsets = items.map { placementOffset(of: $0.layoutNode) }
    let components = zip(items, zip(laidOut.frames, offsets)).map { item, placed in
      let (frame, offset) = placed
      return NativeSwiftLaidOutComponent(
        componentID: frame.componentID,
        bounds: NativeSwiftComponentBounds(frame.frame.offsetBy(dx: -offset.dx, dy: -offset.dy)),
        isHidden: frame.isHidden, animationSpecID: item.layoutNode.animationSpecID,
        animationSpec: item.layoutNode.animationSpec)
    }
    let animated = session.animateLayout(
      components, timeSeconds: timeSeconds, frameNumber: frameNumber)
    let frames = laidOut.frames.indices.map { index in
      let shown = animated.bounds[index]
      // Unmoved frames are kept as laid out, rather than rounded through the animator's floats.
      guard shown != components[index].bounds else { return laidOut.frames[index] }
      let offset = offsets[index]
      return laidOut.frames[index].moved(to: CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy))
    }
    return NativeAnimatedFrameTree(
      tree: NativeLayoutFrameTree(frames: frames), items: items,
      hasPendingChange: animated.hasPendingChange,
      hasRunningAnimation: animated.hasRunningAnimation)
  }

  /// The animated pass over a core snapshot tree, measuring through `measurer`.
  func animatedFrameTree(
    root: NativeSwiftNodeSnapshot, size: CGSize, measurer: any NativeLayoutContentMeasuring,
    session: NativeSwiftDocumentSession, timeSeconds: TimeInterval, frameNumber: UInt64
  ) -> NativeAnimatedFrameTree<NativeLayoutSnapshotItem> {
    animatedFrameTree(
      root: NativeLayoutSnapshotItem(snapshot: root, measurer: measurer), size: size,
      session: session, timeSeconds: timeSeconds, frameNumber: frameNumber)
  }

  /// `root` and every item under it, parents before children.
  private static func preorder<Item: NativeLayoutItem>(_ root: Item) -> [Item] {
    var items: [Item] = []
    var pending = [root]
    while let item = pending.popLast() {
      items.append(item)
      pending.append(contentsOf: item.layoutChildren.reversed())
    }
    return items
  }
}

extension NativeLayoutFrame {
  /// This frame at `bounds`, its content frame resized with it: padding does not animate.
  fileprivate func moved(to bounds: CGRect) -> NativeLayoutFrame {
    NativeLayoutFrame(
      componentID: componentID, depth: depth, frame: bounds,
      contentFrame: CGRect(
        origin: contentFrame.origin,
        size: CGSize(
          width: contentFrame.width + bounds.width - frame.width,
          height: contentFrame.height + bounds.height - frame.height)),
      isHidden: isHidden, scrollExtent: scrollExtent)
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
