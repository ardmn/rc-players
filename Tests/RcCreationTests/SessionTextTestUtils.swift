@_spi(RemoteComposeController) import RcNativePlayerCore
import RcNativePlayerTestDocuments
import Testing

extension NativeSwiftDocumentSession {
  /// The texts of every node in the snapshot, parents before children, nodes that are gone
  /// (not shown) included.
  func allNodeTexts() throws -> [String] {
    return try flatten(snapshot().root).compactMap(\.text?.value)
  }

  /// The texts the player shows at the host's `timeSeconds` and `wallClock`: those not under a gone
  /// node.
  func shownTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root.shownTexts(skipping: .gone)
  }

  /// The texts a person can see: those not under a gone or an invisible node.
  func seenTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root
      .shownTexts(skipping: .goneOrInvisible)
  }

  /// The texts the player shows, recording an issue when some of them sit under an invisible
  /// node: a condition reader must hide with gone and show with visible, never invisible.
  func readerTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    let root = try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root
    let shown = root.shownTexts(skipping: .gone)
    let seen = root.shownTexts(skipping: .goneOrInvisible)
    #expect(shown == seen, "texts under an invisible node: \(shown.filter { !seen.contains($0) })")
    return shown
  }
}

/// The node and all its descendants, depth first.
func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  [node] + node.children.flatMap(flatten)
}

/// The nodes a view lays out: the children of `node`, looking through the content nodes that
/// only group them.
func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
}
