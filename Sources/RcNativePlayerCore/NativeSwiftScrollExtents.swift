import Foundation

/// What a host's layout measured of a scroll along its axis, in document units.
public struct NativeSwiftScrollMeasurement: Sendable, Equatable {
  /// The scroll's length within its padding.
  public let viewport: Float
  /// The length of what it scrolls.
  public let content: Float
  /// Where the last child starts when a touch expression drags the scroll, else nil (no cap).
  public let travelLimit: Float?

  public init(viewport: Float, content: Float, travelLimit: Float?) {
    self.viewport = viewport
    self.content = content
    self.travelLimit = travelLimit
  }

  /// Whether the viewport and content are finite and not negative, and any travel limit finite;
  /// the session ignores any other measurement.
  public var isValid: Bool {
    [viewport, content].allSatisfy { $0.isFinite && $0 >= 0 } && travelLimit?.isFinite != false
  }

  /// How far the scroll may travel: the overflow, capped at a positive ``travelLimit`` (AndroidX
  /// caps only when its maximum scroll position is above zero).
  public var maximumOffset: Float {
    let overflow = max(0, content - viewport)
    guard let travelLimit, travelLimit > 0 else { return overflow }
    return min(travelLimit, overflow)
  }
}

/// The scrolls whose layout fills variables (AndroidX's `max` and `notchMax`), and what a layout
/// loads into them.
enum NativeSwiftScrollExtents {
  /// The variables `scroll`'s layout fills: its maximum offset and its content length.
  static func variableIDs(of scroll: ParsedNode) -> Set<Int> {
    Set([scroll.scrollMaximumID, scroll.scrollContentLengthID].compactMap { $0 })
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
      load(scroll.scrollMaximumID, measured.maximumOffset)
      load(scroll.scrollContentLengthID, measured.content)
    }
    return changedValues
  }
}
