import Foundation

/// What a host's layout measured of a scroll along its axis, in document units: the dimensions
/// AndroidX `ScrollModifierOperation.setVerticalScrollDimension`/`setHorizontalScrollDimension`
/// store, at androidx-main 66ea9cc404a4
/// (https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperation.java#446).
public struct NativeSwiftScrollMeasurement: Sendable, Equatable {
  /// The scroll's length within its padding (AndroidX `mHostDimension`).
  public let hostDimension: Float
  /// The length of what it scrolls (AndroidX `mContentDimension`).
  public let contentDimension: Float
  /// Where the last child starts when a touch expression drags the scroll, else nil (no cap): what
  /// AndroidX `getMaxScrollPosition` returns.
  public let maxScrollPosition: Float?

  public init(hostDimension: Float, contentDimension: Float, maxScrollPosition: Float?) {
    self.hostDimension = hostDimension
    self.contentDimension = contentDimension
    self.maxScrollPosition = maxScrollPosition
  }

  /// Whether the host and content dimensions are finite and not negative, and any
  /// ``maxScrollPosition`` finite; the session ignores any other measurement.
  public var isValid: Bool {
    [hostDimension, contentDimension].allSatisfy { $0.isFinite && $0 >= 0 }
      && maxScrollPosition?.isFinite != false
  }

  /// How far the scroll may travel: the `max` AndroidX `layout` loads. That is the overflow
  /// (`mMaxScrollY`/`mMaxScrollX`), capped at a positive ``maxScrollPosition``; AndroidX caps only
  /// when the maximum scroll position is above zero.
  public var maximumOffset: Float {
    let overflow = max(0, contentDimension - hostDimension)
    guard let maxScrollPosition, maxScrollPosition > 0 else { return overflow }
    return min(maxScrollPosition, overflow)
  }
}

/// The scrolls whose layout fills variables (AndroidX's `max` and `notchMax`), and what a layout
/// loads into them: the loads of AndroidX `ScrollModifierOperation.layout`, at androidx-main
/// 66ea9cc404a4 (https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperation.java#268).
/// AndroidX loads in each modifier's `layout`; the session loads every measured scroll in one pass.
enum NativeSwiftScrollExtents {
  /// The variables `scroll`'s layout fills: its maximum offset and its content length.
  static func variableIDs(of scroll: ParsedNode) -> Set<Int> {
    Set([scroll.scrollMaxID, scroll.scrollNotchMaxID].compactMap { $0 })
  }

  /// Every scroll in `root`'s subtree that fills a variable, in document order. Once per decode,
  /// O(n) in the nodes, and iterative like the decoder's other walks, so depth costs no stack.
  static func scrolls(in root: ParsedNode) -> [ParsedNode] {
    var found: [ParsedNode] = []
    var pending = [root]
    while let node = pending.popLast() {
      if !variableIDs(of: node).isEmpty { found.append(node) }
      pending.append(contentsOf: node.children.reversed())
    }
    return found
  }

  /// The `scrolls` whose extents `isRead` finds a reader of. Measuring a scroll costs its host a
  /// second resolve each frame, so only those are measured: one scan when none is read, else one
  /// per scroll.
  static func measured(_ scrolls: [ParsedNode], isRead: (Set<Int>) -> Bool) -> [ParsedNode] {
    guard isRead(Set(scrolls.flatMap(variableIDs(of:)))) else { return [] }
    return scrolls.filter { isRead(variableIDs(of: $0)) }
  }

  /// The variables a layout's measurements change, skipping host overrides; a later scroll wins a
  /// shared one. O(s) in the scrolls, no allocation when the layout is settled.
  static func writes(
    of scrolls: [ParsedNode], measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?,
    currentFloats: [Int: Float], overrides: [Int: Float]
  ) -> [Int: Float] {
    var changedValues: [Int: Float] = [:]
    func load(_ variableID: Int?, _ layoutValue: Float) {
      guard let variableID, overrides[variableID] == nil else { return }
      changedValues[variableID] = currentFloats[variableID] == layoutValue ? nil : layoutValue
    }
    for scroll in scrolls {
      guard let measured = measurement(scroll.componentID), measured.isValid else { continue }
      load(scroll.scrollMaxID, measured.maximumOffset)
      load(scroll.scrollNotchMaxID, measured.contentDimension)
    }
    return changedValues
  }
}
