@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

/// The components under `node`, looking through the content wrappers layouts put around their
/// children.
func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
  node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
}

/// The visibility the player gives the one view inside the document's root stack.
func visibilityOfTheOnlyView(in session: NativeSwiftDocumentSession) throws -> Int? {
  let stack = try #require(components(try session.snapshot().root).first)
  return try #require(components(stack).first).visibility
}
