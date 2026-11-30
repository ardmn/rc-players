import Foundation

/// A scroll's dimensions along its axis, in document units, as AndroidX `ScrollModifierOperation`'s
/// `setVerticalScrollDimension`/`setHorizontalScrollDimension` store them (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperation.java#434>).
public struct NativeSwiftScrollMeasurement: Sendable, Equatable {
  /// The scroll's length within its padding (AndroidX `mHostDimension`).
  public let hostDimension: Float
  /// The length of what it scrolls (AndroidX `mContentDimension`).
  public let contentDimension: Float
  /// The cap AndroidX takes from `getMaxScrollPosition` (where the last child starts) when a touch
  /// expression drags the scroll; nil where nothing caps (no touch expression, a GONE last child).
  public let maxScrollPosition: Float?

  public init(hostDimension: Float, contentDimension: Float, maxScrollPosition: Float?) {
    self.hostDimension = hostDimension
    self.contentDimension = contentDimension
    self.maxScrollPosition = maxScrollPosition
  }

  /// Whether the host and content dimensions are finite and not negative, and any
  /// ``maxScrollPosition`` finite; the session ignores any other measurement.
  public var hasFiniteNonNegativeLengths: Bool {
    let lengthsAreFiniteAndNotNegative = [hostDimension, contentDimension].allSatisfy {
      $0.isFinite && $0 >= 0
    }
    let capIsFinite = maxScrollPosition.map(\.isFinite) ?? true
    return lengthsAreFiniteAndNotNegative && capIsFinite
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

/// The loads of AndroidX `ScrollModifierOperation.layout` (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperation.java#268>), batched per document:
/// which scrolls fill their `max` and `notchMax` variables, and with what.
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

  /// The `scrolls` whose extents something reads; measuring a scroll costs its host a second
  /// resolve each frame. `scanReaders` walks the document once, asking its argument about every id
  /// read until it answers true, which it does once each extent has a reader: O(document).
  static func measured(
    _ scrolls: [ParsedNode], scanReaders: (_ isTarget: (Int) -> Bool) -> Bool
  ) -> [ParsedNode] {
    let extentIDs = Set(scrolls.flatMap(variableIDs(of:)))
    guard !extentIDs.isEmpty else { return [] }
    var readExtentIDs: Set<Int> = []
    _ = scanReaders { readID in
      if extentIDs.contains(readID) { readExtentIDs.insert(readID) }
      return readExtentIDs.count == extentIDs.count
    }
    return scrolls.filter { !variableIDs(of: $0).isDisjoint(with: readExtentIDs) }
  }

  /// The variables a layout's measurements change, skipping `overriddenIDs` (the ones a host or
  /// action wrote); a later scroll wins a shared one. O(s) in the scrolls, no allocation when the
  /// layout is settled.
  static func writes(
    of scrolls: [ParsedNode], measurement: (_ componentID: Int) -> NativeSwiftScrollMeasurement?,
    currentFloats: [Int: Float], overriddenIDs: Set<Int>
  ) -> [Int: Float] {
    var changedValues: [Int: Float] = [:]
    func load(_ variableID: Int?, _ layoutValue: Float) {
      guard let variableID, !overriddenIDs.contains(variableID) else { return }
      changedValues[variableID] = currentFloats[variableID] == layoutValue ? nil : layoutValue
    }
    for scroll in scrolls {
      guard let measured = measurement(scroll.componentID), measured.hasFiniteNonNegativeLengths
      else {
        continue
      }
      load(scroll.scrollMaxID, measured.maximumOffset)
      load(scroll.scrollNotchMaxID, measured.contentDimension)
    }
    return changedValues
  }
}
