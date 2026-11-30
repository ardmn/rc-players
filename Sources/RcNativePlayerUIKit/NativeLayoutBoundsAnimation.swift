import CoreGraphics
import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A whole-tree layout pass with the session's size and position animations applied.
struct NativeAnimatedFrameTree {
  let tree: NativeLayoutFrameTree
  /// Whether the next frame would show something else even with nothing new written: an animation
  /// is running, or a layout change has yet to reach the screen.
  let needsNextFrame: Bool
}

extension NativeLayoutEngine {
  /// `frameTree(root:size:measurer:)` with `session`'s bounds animations applied at `timeSeconds`,
  /// the snapshot's document time. Offsets are not animated: the reference applies them in paint.
  func animatedFrameTree(
    root: NativeSwiftNodeSnapshot, size: CGSize, measurer: any NativeLayoutContentMeasuring,
    session: NativeSwiftDocumentSession, timeSeconds: TimeInterval
  ) -> NativeAnimatedFrameTree {
    let rootItem = NativeLayoutSnapshotItem(snapshot: root, measurer: measurer)
    let laidOut = frameTree(root: rootItem, size: size)
    // `frameTree` lists frames in pre-order over the same items, so the two line up one to one.
    let items = Self.preorder(rootItem)
    let offsets = items.map { placementOffset(of: $0.layoutNode) }
    let components = zip(items, zip(laidOut.frames, offsets)).map { item, placed in
      let (frame, offset) = placed
      return NativeSwiftLaidOutComponent(
        componentID: frame.componentID,
        bounds: NativeSwiftComponentBounds(frame.frame.offsetBy(dx: -offset.dx, dy: -offset.dy)),
        isHidden: frame.isHidden, animationSpecID: item.snapshot.animationSpecID,
        animationSpec: item.snapshot.animationSpec)
    }
    let animated = session.animateLayout(components, timeSeconds: timeSeconds)
    let frames = laidOut.frames.indices.map { index in
      let shown = animated.bounds[index]
      // Unmoved frames are kept as laid out, rather than rounded through the animator's floats.
      guard shown != components[index].bounds else { return laidOut.frames[index] }
      let offset = offsets[index]
      return laidOut.frames[index].moved(to: CGRect(shown).offsetBy(dx: offset.dx, dy: offset.dy))
    }
    return NativeAnimatedFrameTree(
      tree: NativeLayoutFrameTree(frames: frames), needsNextFrame: animated.needsNextFrame)
  }

  /// `root` and every item under it, parents before children.
  private static func preorder(_ root: NativeLayoutSnapshotItem) -> [NativeLayoutSnapshotItem] {
    var items: [NativeLayoutSnapshotItem] = []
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
