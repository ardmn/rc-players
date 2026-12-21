@_spi(RemoteComposeController) import RcNativePlayerCore

extension NativeSwiftDocumentSession {
  /// The texts of every node in the snapshot, parents before children, nodes that are gone
  /// (not shown) included.
  func allNodeTexts() throws -> [String] {
    func flatten(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      [node] + node.children.flatMap(flatten)
    }
    return try flatten(snapshot().root).compactMap(\.text?.value)
  }

  /// The texts the player shows at the host's `timeSeconds` and `wallClock`: those not under a gone
  /// node.
  func shownTexts(timeSeconds: Double = 0, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    func walk(_ node: NativeSwiftNodeSnapshot) -> [String] {
      if node.visibility == NativeSwiftVisibility.gone { return [] }
      return (node.text.map { [$0.value] } ?? []) + node.children.flatMap(walk)
    }
    return walk(try snapshot(timeSeconds: timeSeconds, wallClock: wallClock).root)
  }
}

/// The nodes a view lays out: the children of `node`, looking through the content nodes that
/// only group them.
func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
}
