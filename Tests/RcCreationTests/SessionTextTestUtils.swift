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
}
