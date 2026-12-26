@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

extension NativeSwiftDocumentSession {
  /// The texts the player shows at the host's `timeSeconds` and `wallClock`: those not under a gone
  /// node.
  func shownTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    texts(
      in: try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root,
      notUnder: [NativeSwiftVisibility.gone])
  }

  /// The texts a person can see: those not under a gone or an invisible node.
  func seenTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    texts(
      in: try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root,
      notUnder: [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
  }

  /// The texts the player shows, recording an issue when some of them sit under an invisible
  /// node: a condition reader must hide with gone and show with visible, never invisible.
  func readerTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    let root = try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root
    let shown = texts(in: root, notUnder: [NativeSwiftVisibility.gone])
    let seen = texts(
      in: root, notUnder: [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
    #expect(shown == seen, "texts under an invisible node: \(shown.filter { !seen.contains($0) })")
    return shown
  }

  /// The texts of every node in the snapshot, parents before children, nodes that are gone
  /// (not shown) included.
  func allNodeTexts() throws -> [String] {
    try flatten(snapshot().root).compactMap(\.text?.value)
  }

  private func texts(in root: NativeSwiftNodeSnapshot, notUnder hidden: [Int]) -> [String] {
    func walk(_ node: NativeSwiftNodeSnapshot) -> [String] {
      if hidden.contains(node.visibility) { return [] }
      return (node.text.map { [$0.value] } ?? []) + node.children.flatMap(walk)
    }
    return walk(root)
  }
}

/// The node and all its descendants, depth first.
func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  [node] + node.children.flatMap(flatten)
}
