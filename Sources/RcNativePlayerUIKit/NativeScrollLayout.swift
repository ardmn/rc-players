import CoreGraphics
import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

/// A scroll's layout: what the engine measures of it, and how a document view hands that to the
/// live session, which refines frames on a copy and so never sees the view's layout.
extension NativeLayoutEngine {
  /// The dimensions `BaseModernMeasurePolicy` hands the scroll (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/policies/BaseModernMeasurePolicy.java#247>)
  /// and the `getMaxScrollPosition` cap (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperation.java#251>);
  /// a GONE last child sits past the overflow, uncapped.
  func scrollMeasurement<Item: NativeLayoutItem>(
    of placements: [NativeLayoutArrangement<Item>.Placement], in bounds: CGRect,
    direction: NativeSwiftScrollDirection, container: NativeLayoutNode, lastChildIsGone: Bool
  ) -> NativeSwiftScrollMeasurement {
    let content = contentRect(of: container, in: bounds)
    let horizontal = direction == .horizontal
    let contentStart = horizontal ? content.minX : content.minY
    let frames = placements.map { removingOffset($0.item.layoutNode, from: $0.frame) }
    let childStart = frames.map { horizontal ? $0.minX : $0.minY }.min() ?? contentStart
    let childEnd = frames.map { horizontal ? $0.maxX : $0.maxY }.max() ?? contentStart
    // Right to left, a row's children run leftward from its end, so its last child starts at its
    // own right edge.
    let startsAtRight = horizontal && context.layoutDirection == .rightToLeft
    let lastChildOffset = frames.last.map { last in
      let lastStart = horizontal ? last.minX : last.minY
      return startsAtRight ? childEnd - last.maxX : lastStart - contentStart
    }
    let capsTravel = container.scrollHasTouchExpression && !lastChildIsGone
    let maxScrollPosition = capsTravel ? lastChildOffset.map { Float($0) } : nil
    // The children's span, as AndroidX's wrap size: an aligned child may start before the content
    // box or end inside it.
    return NativeSwiftScrollMeasurement(
      hostDimension: Float(horizontal ? content.width : content.height),
      contentDimension: Float(max(childEnd - childStart, 0)),
      maxScrollPosition: maxScrollPosition)
  }

  /// The last component `item` lays out in document order, GONE or not, looking through the
  /// structural wrappers ``flattenedLayoutItems(of:)`` flattens.
  static func lastLayoutChild<Item: NativeLayoutItem>(of item: Item) -> Item? {
    guard let last = item.layoutChildren.last else { return nil }
    let looksThrough =
      last.layoutNode.visibility != NativeSwiftVisibility.gone && isStructural(last.layoutNode)
    return looksThrough ? lastLayoutChild(of: last) ?? last : last
  }

  /// Where `placement(of:at:textMeasurementWidth:)` placed `frame` from, before the offset.
  private func removingOffset(_ node: NativeLayoutNode, from frame: CGRect) -> CGRect {
    frame.offsetBy(
      dx: -node.offset.x * context.documentScale,
      dy: -node.offset.y * context.documentScale)
  }
}

/// Hands a document view's settled scroll layout to the live session once.
@MainActor final class NativeScrollLayoutHandOver {
  /// Returns whether the player took the layout; a refused one is offered again on the next pass.
  private let deliver: (NativeScrollLayoutHandOff) -> Bool
  /// What `deliver` last took, so a settled layout is sent once.
  private var sentLayout: [Int: NativeSwiftScrollMeasurement] = [:]
  private var sentComponentSizes: [Int: NativeSwiftMeasuredSize]?
  /// Whether the next layout handed over asks for a frame even if the view shows it.
  private var asksForAFrame = false

  init(deliver: @escaping (NativeScrollLayoutHandOff) -> Bool) {
    self.deliver = deliver
  }

  /// Hands over the scroll extents of `measured` unless the session already holds them.
  /// `isShown`: whether the view shows a frame resolved from them.
  func offer(
    _ measured: [Int: NativeSwiftMeasuredSize], isShown: Bool,
    sharesComponentSizes: Bool = false
  ) {
    let layout = measured.compactMapValues(\.scroll)
    let componentSizes = sharesComponentSizes ? measured : nil
    if layout != sentLayout || componentSizes != sentComponentSizes,
      deliver(
        NativeScrollLayoutHandOff(
          measurements: layout, isShown: isShown && !asksForAFrame, componentSizes: componentSizes))
    {
      sentLayout = layout
      sentComponentSizes = componentSizes
      asksForAFrame = false
    }
  }

  /// Forgets what was sent, for a new session or one whose queued layout may have been dropped.
  /// `askingForAFrame`: the layout is handed over again as unshown, since the frame that showed
  /// it may have been dropped too.
  func forget(askingForAFrame: Bool = false) {
    sentLayout = [:]
    sentComponentSizes = nil
    asksForAFrame = askingForAFrame
  }
}
