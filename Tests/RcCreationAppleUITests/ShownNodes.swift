@_spi(RemoteComposeController) import RcNativePlayerCore

extension NativeSwiftNodeSnapshot {
  /// This node and its descendants the player shows, depth first: none under a gone node, as a
  /// switch's other states are.
  var shownNodes: [NativeSwiftNodeSnapshot] {
    visibility == NativeSwiftVisibility.gone ? [] : [self] + children.flatMap(\.shownNodes)
  }

  /// The text runs among ``shownNodes``, in the same order.
  var shownTexts: [String] { shownNodes.compactMap(\.text?.value) }
}
